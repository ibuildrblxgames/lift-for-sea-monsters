--!nonstrict
-- LIFT THE OCEAN! / Store: durable player profiles (server only).
--
-- DataStore "OceanProfiles_v1", key "u_<UserId>". One document per player:
--   { version, rev, lock = { job, at } | nil, savedAt, data = <the profile table>,
--     backup = { version, at, data } | nil, backups = { ["v<version>"] = { version, at, data } } | nil }
-- `backup` is written once, by the first save after a migration: the untouched save of the older
-- schema version exactly as it was loaded (phase 7: the version 1 profile with its numeric coins;
-- a profile first saved by phase 7: its version 2 save before the gym).
-- It is never read or changed again by the game: it is the way back if a migration must be undone.
-- A LATER migration of a document that already has a `backup` of an older version keeps its own
-- untouched pre-migration save under `backups["v<its version>"]`, written once in the same way
-- (phase 8: the version 2 save of a profile that phase 7 had migrated from version 1).
--
-- The LIVE profile is the table this module hands out from load(): the game mutates it in memory
-- and this module writes it to the data store. Three kinds of write, all serialised per player by
-- a small mutex (never two writes of one player in flight):
--   * save(userId)     autosave / heartbeat: writes a copy of the live profile. Gameplay goes on
--                      while it is in flight; nothing is copied back, so nothing can be lost.
--   * atomic(userId, transform)   the transaction of the Lucky Shop kit (Server.md):
--                      transform runs on an ISOLATED DRAFT (a deep copy of the live profile, made
--                      when the write starts); the draft is written with UpdateAsync; only when the
--                      store confirms it is the saved profile copied back into the live table (in
--                      place) and a copy returned. transform returning nil aborts. transform may
--                      be called several times and must be deterministic and must not yield.
--                      WHILE AN ATOMIC WRITE IS IN FLIGHT THE PLAYER'S GAMEPLAY IS HELD: the game
--                      routes every remote handler and timer of that player through
--                      whenIdle(userId, fn), which queues fn until the write has finished, so no
--                      mutation can land between the draft and the copy-back and none is lost.
--   * release(userId)  final save on leave / shutdown; gives the session lock back.
--
-- Session lock: `lock = { job = game.JobId, at = os.time() }`, refreshed by every write (autosave
-- about every 60 s). Another server may only take a profile whose lock is older than STALE_SECONDS.
-- Every write checks that this server still owns the lock; if not, saving stops for that player.
--
-- Lost acknowledgements: every write bumps `rev`. If a write errors, the store is asked whether it
-- landed (uncached read). If that is unknown, the next write notices `rev` moved and folds the
-- stored paid state into the draft with the game's `reconcile(base, stored)` before going on, so
-- a grant or a spent charge that did land is never rolled back or granted twice.
--
-- No data store (Studio without API access, unpublished place, load failed after retries): the
-- profile is SESSION ONLY (`mode = "session"`): same interface, nothing is written. atomic() then
-- only succeeds in Studio (so paid flows can be tested there); on a live server it returns nil, so
-- a receipt for a profile that could not be loaded stays NotProcessedYet.

local Store = {}

Store.NAME = "OceanProfiles_v1"
Store.VERSION = 6 -- schema version of `data`; see opts.migrations. 1 = before phase 7 (numeric coins),
-- 2 = big cash (digit strings), Cosmic ranks, sizes and mutations: Profile.migrations[1] converts,
-- 3 = the manual gym (`gym = { schema, barId, level, xp }`): Profile.migrations[2] converts,
-- 4 = the Bait Shop bag (`bait = { stock, equipped, feast, .. }`), `aurora`: Profile.migrations[3] converts,
-- 5 = one earnings roll per fish (phase 12, the Ocean-Economy kit): every tank slot and a pending catch
--     carry `yieldPct` (an older record gets 100, no roll) and `catchMeters` (nil for an older record):
--     Profile.migrations[4] converts. The untouched version 4 save is kept (`backup` / `backups.v4`).
-- 6 = permanent bait and independent fish rarity (phase 17, the Bait-and-Fish kit): the bag becomes
--     `bait = { version = 2, owned, equipped, feast, .. }` by the kit's BaitService.Migrate (every bait
--     ever bought is owned for good; no refund, no debit) and every existing copy gets the rarity its
--     species had as its label and keeps its historical rate (Income.migrate; never rerolled):
--     Profile.migrations[5] converts, once, in the load transaction. The untouched version 5 save
--     is kept (`backup` / `backups.v5`).
Store.STALE_SECONDS = 180 -- a lock older than this may be taken over
Store.AUTOSAVE_SECONDS = 60
Store.LOAD_ATTEMPTS = 8
Store.SIZE_WARN_BYTES = 1000000 -- the hard limit of a key is 4 MB

local function deepCopy(value)
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in pairs(value) do
		out[k] = deepCopy(v)
	end
	return out
end
Store.copy = deepCopy

-- replace everything in `live` by a copy of `saved`, in place (other systems keep their reference)
local function adoptInto(live, saved)
	for k in pairs(live) do
		live[k] = nil
	end
	for k, v in pairs(saved) do
		live[k] = deepCopy(v)
	end
end

function Store.key(userId)
	return "u_" .. tostring(userId)
end

-- The real backend, or nil and the error text when DataStoreService cannot be used at all.
function Store.dataStoreBackend(name)
	local ok, ds = pcall(function()
		return game:GetService("DataStoreService"):GetDataStore(name or Store.NAME)
	end)
	if not ok or not ds then
		return nil, tostring(ds)
	end
	local getOptions = nil
	pcall(function()
		getOptions = Instance.new("DataStoreGetOptions")
		getOptions.UseCache = false
	end)
	local backend = {}
	function backend:UpdateAsync(key, fn)
		local userId = tonumber(string.match(key, "^u_(%d+)$"))
		return (ds:UpdateAsync(key, function(old)
			local new = fn(old)
			if new == nil then
				return nil
			end
			if userId then
				return new, { userId }
			end
			return new
		end))
	end
	function backend:GetAsync(key)
		if getOptions then
			return (ds:GetAsync(key, getOptions))
		end
		return (ds:GetAsync(key))
	end
	return backend
end

-- An in-memory backend with the same two calls (tests; never used by the live game).
-- codec = { encode = function(value) -> string, decode = function(string) -> value } mimics the
-- JSON round trip of the real store. backend.fail = "before" | "after" | nil, backend.failRead,
-- backend.hook(key) (may yield: an in-flight write), backend.docs[key].
function Store.memoryBackend(codec)
	local function roundTrip(value)
		if codec then
			return codec.decode(codec.encode(value))
		end
		return deepCopy(value)
	end
	local backend = { docs = {}, calls = 0, fail = nil, failRead = false, hook = nil }
	function backend:UpdateAsync(key, fn)
		self.calls += 1
		if self.fail == "before" then
			error("store unavailable", 0)
		end
		if self.hook then
			self.hook(key)
		end
		local old = self.docs[key]
		if old ~= nil then
			old = roundTrip(old)
		end
		fn(deepCopy(old)) -- a discarded attempt, as UpdateAsync may retry
		local new = fn(old)
		if new == nil then
			return nil
		end
		self.docs[key] = roundTrip(new)
		if self.fail == "after" then
			error("save acknowledged late", 0)
		end
		return roundTrip(new)
	end
	function backend:GetAsync(key)
		if self.failRead then
			error("read unavailable", 0)
		end
		local doc = self.docs[key]
		if doc == nil then
			return nil
		end
		return roundTrip(doc)
	end
	return backend
end

-- The way back from a migration (a tool for the owner, never called by the game): the document
-- as it was before, rebuilt from its `backup`, or nil when the document has none. The result is
-- what a server of the older build expects under the same key (no lock; `rev` moves on).
-- `toVersion` (optional): the schema version to go back to; default: the one of `backup`.
function Store.rollbackDoc(doc, toVersion)
	if type(doc) ~= "table" then
		return nil
	end
	local backup = doc.backup
	if toVersion ~= nil and not (type(backup) == "table" and (tonumber(backup.version) or 1) == toVersion) then
		backup = type(doc.backups) == "table" and doc.backups["v" .. tostring(toVersion)] or nil
	end
	if type(backup) ~= "table" or type(backup.data) ~= "table" then
		return nil
	end
	return {
		version = tonumber(backup.version) or 1,
		rev = (tonumber(doc.rev) or 0) + 1,
		savedAt = doc.savedAt,
		data = deepCopy(backup.data),
	}
end

----------------------------------------------------------------------------------------
-- Store.new(opts) -> an independent store. The game uses one (Store.start); tests make their own.
-- opts:
--   backend            { UpdateAsync(self, key, fn), GetAsync(self, key) } | nil (nil = session only)
--   jobId, isStudio    this server's id for the lock; whether paid writes are allowed in session mode
--   create(userId)     -> a new profile            restore(data, userId) -> a valid profile (sanitise)
--   reconcile(base, stored) -> base                 prepare(data)  bring the live profile up to date
--   migrations         { [fromVersion] = function(data) -> data }     version (default Store.VERSION)
--   measure(doc) -> bytes      onWarning(userId, reason)      onReconciled(userId)
--   time() -> seconds, wait(seconds), loadAttempts, lockRetrySeconds, staleSeconds, warn(text)
----------------------------------------------------------------------------------------
function Store.new(opts)
	opts = opts or {}
	local self = {}
	local say = opts.warn or warn -- where this store's warnings go (tests collect them)
	local backend = opts.backend
	local jobId = opts.jobId or "studio"
	local isStudio = opts.isStudio == true
	local clock = opts.time or os.time
	local pause = opts.wait or task.wait
	local create = opts.create or function()
		return {}
	end
	local restore = opts.restore
	local reconcile = opts.reconcile
	local prepare = opts.prepare
	local measure = opts.measure
	local migrations = opts.migrations or {}
	local version = opts.version or Store.VERSION
	local stale = opts.staleSeconds or Store.STALE_SECONDS
	local entries = {} -- [userId] = entry
	local sessionOnly = backend == nil
	local sessionReason = "NoDataStore"
	local warnedSession = false

	local function note(userId, reason)
		if opts.onWarning then
			pcall(opts.onWarning, userId, reason)
		end
	end

	local function newEntry(userId, data, mode)
		return {
			userId = userId,
			data = data, -- THE live profile
			mode = mode, -- "datastore" | "session"
			reason = nil, -- why it is session only
			rev = 0, -- rev of the last write known to have landed
			busy = false, -- a write of this player is in flight (mutex)
			blocking = false, -- that write is an atomic one: gameplay is held
			waiters = {}, -- threads waiting for the mutex
			actions = {}, -- gameplay held by whenIdle
			suspect = false, -- a write failed and nobody knows whether it landed
			failures = 0, -- consecutive failed writes
			lastSave = clock(),
			bytes = nil,
			releasing = false,
			released = false,
			backup = nil, -- { version, at, data }: the pre-migration save, until the first write has stored it
		}
	end

	local function lock(entry)
		if entry.busy then
			table.insert(entry.waiters, coroutine.running())
			coroutine.yield() -- resumed by unlock, which hands the mutex over
		else
			entry.busy = true
		end
	end

	local function unlock(entry)
		entry.busy = false
		-- held gameplay first, in arrival order (one of them may start a new write: then stop)
		while not entry.blocking and not entry.busy and #entry.actions > 0 do
			task.spawn(table.remove(entry.actions, 1))
		end
		if not entry.busy and #entry.waiters > 0 then
			entry.busy = true
			task.spawn(table.remove(entry.waiters, 1))
		end
	end

	local function ownsLock(doc)
		return type(doc) == "table" and type(doc.lock) == "table" and doc.lock.job == jobId
	end

	local function writeDoc(old, data, entry)
		local backup = old.backup -- kept exactly as it is, for ever
		local backups = old.backups -- pre-migration saves of later migrations, each kept for ever
		if entry and entry.backup ~= nil then
			if backup == nil then
				backup = deepCopy(entry.backup) -- the first save after a migration: the old save goes along
			elseif type(backup) == "table" and (tonumber(backup.version) or 1) ~= entry.backup.version then
				-- a later migration of a document that already carries an older backup
				local key = "v" .. tostring(entry.backup.version)
				if type(backups) ~= "table" or backups[key] == nil then
					backups = type(backups) == "table" and deepCopy(backups) or {}
					backups[key] = deepCopy(entry.backup)
				end
			end
		end
		return {
			version = version,
			rev = (tonumber(old.rev) or 0) + 1,
			lock = { job = jobId, at = clock() },
			savedAt = clock(),
			data = data,
			backup = backup,
			backups = backups,
		}
	end

	local function loseLock(entry)
		if entry.mode == "datastore" then
			entry.mode = "session"
			entry.reason = "LockLost"
			say("[Store] another server took over a profile; saving stopped for that player")
			note(entry.userId, "LockLost")
		end
	end

	local function watchSize(entry, doc)
		if not measure then
			return
		end
		local ok, bytes = pcall(measure, doc)
		if ok and type(bytes) == "number" then
			entry.bytes = bytes
			if bytes > Store.SIZE_WARN_BYTES and not entry.sizeWarned then
				entry.sizeWarned = true
				say("[Store] a profile is " .. bytes .. " bytes (limit 4,000,000): archive its receipt history")
			end
		end
	end

	-- after a write that errored: did it land? "yes", doc | "no" | "unknown"
	local function verify(entry, expectedRev)
		for attempt = 1, 3 do
			local ok, doc = pcall(backend.GetAsync, backend, Store.key(entry.userId))
			if ok then
				if type(doc) == "table" then
					if expectedRev ~= nil and tonumber(doc.rev) == expectedRev and ownsLock(doc) then
						return "yes", doc
					end
					if tonumber(doc.rev) == entry.rev then
						return "no"
					end
				end
				return "unknown"
			end
			if attempt < 3 then
				pause(1)
			end
		end
		return "unknown"
	end

	-- One atomic write (the caller holds the mutex and has set entry.blocking).
	-- Returns a copy of the saved profile, or nil and a reason.
	local function transact(entry, transform)
		if prepare then
			prepare(entry.data)
		end
		local base = deepCopy(entry.data)
		if entry.mode ~= "datastore" then
			local okT, draft = pcall(transform, deepCopy(base))
			if not okT then
				say("[Store] transaction refused: " .. tostring(draft))
				return nil, "TransformError"
			end
			if draft == nil then
				return nil, "Declined"
			end
			adoptInto(entry.data, draft)
			return deepCopy(entry.data)
		end

		local declined, lost, failure, expectedRev, reconciled = false, false, nil, nil, false
		local ok, saved = pcall(backend.UpdateAsync, backend, Store.key(entry.userId), function(old)
			declined, lost, failure, expectedRev, reconciled = false, false, nil, nil, false
			if not ownsLock(old) then
				lost = true
				return nil
			end
			local working = deepCopy(base)
			if (tonumber(old.rev) or 0) ~= entry.rev and type(old.data) == "table" then
				-- a write of ours landed without our knowing: keep its paid state
				reconciled = true
				if reconcile then
					local okR, merged = pcall(reconcile, working, deepCopy(old.data))
					if not okR then
						failure = merged
						return nil
					end
					working = merged or working
				end
			end
			local okT, draft = pcall(transform, working)
			if not okT then
				failure = draft
				return nil
			end
			if draft == nil then
				declined = true
				return nil
			end
			local doc = writeDoc(old, draft, entry)
			expectedRev = doc.rev
			return doc
		end)
		if not ok then
			local landed, doc = verify(entry, expectedRev)
			if landed == "yes" then
				saved = doc
			else
				entry.failures += 1
				if landed == "unknown" then
					entry.suspect = true
				end
				return nil, "SaveFailed"
			end
		end
		if type(saved) ~= "table" or type(saved.data) ~= "table" then
			if lost then
				loseLock(entry)
				return nil, "LockLost"
			end
			if failure ~= nil then
				say("[Store] transaction refused: " .. tostring(failure))
				return nil, "TransformError"
			end
			return nil, "Declined"
		end
		entry.rev = tonumber(saved.rev) or entry.rev
		entry.suspect = false
		entry.failures = 0
		entry.lastSave = clock()
		adoptInto(entry.data, saved.data)
		watchSize(entry, saved)
		if reconciled and opts.onReconciled then
			task.spawn(opts.onReconciled, entry.userId)
		end
		return deepCopy(saved.data)
	end

	-- A plain save of the live profile (the caller holds the mutex). Nothing is copied back.
	-- giveBack = also drop the session lock (leaving). "Saved" | "Failed" | "Mismatch" | "LockLost"
	local function snapshotWrite(entry, giveBack)
		if prepare then
			prepare(entry.data)
		end
		local base = deepCopy(entry.data)
		local lost, mismatch, expectedRev = false, false, nil
		local ok, saved = pcall(backend.UpdateAsync, backend, Store.key(entry.userId), function(old)
			lost, mismatch, expectedRev = false, false, nil
			if not ownsLock(old) then
				lost = true
				return nil
			end
			local data = base
			if (tonumber(old.rev) or 0) ~= entry.rev and type(old.data) == "table" then
				if not giveBack then
					mismatch = true -- reconcile under the gameplay hold instead (see save)
					return nil
				end
				if reconcile then
					local okR, merged = pcall(reconcile, deepCopy(base), deepCopy(old.data))
					if okR and merged then
						data = merged
					end
				end
			end
			local doc = writeDoc(old, data, entry)
			if giveBack then
				doc.lock = nil
			end
			expectedRev = doc.rev
			return doc
		end)
		if not ok then
			entry.failures += 1
			return "Failed" -- if it did land, the next write sees `rev` moved and reconciles
		end
		if type(saved) ~= "table" then
			if lost then
				loseLock(entry)
				return "LockLost"
			end
			if mismatch then
				return "Mismatch"
			end
			entry.failures += 1
			return "Failed"
		end
		entry.rev = tonumber(saved.rev) or entry.rev
		entry.failures = 0
		entry.lastSave = clock()
		watchSize(entry, saved)
		return "Saved"
	end

	-- give a lock we just took straight back (the player left while loading, or the save is unreadable)
	local function dropLock(key)
		pcall(backend.UpdateAsync, backend, key, function(old)
			if not ownsLock(old) then
				return nil
			end
			old.lock = nil
			return old
		end)
	end

	local function upgrade(data, fromVersion, userId)
		local v = tonumber(fromVersion) or 1
		while v < version do
			local migrate = migrations[v]
			if migrate then
				data = migrate(data) or data
			end
			v += 1
		end
		if restore then
			data = restore(data, userId)
		end
		return data
	end

	local function sessionEntry(userId, reason)
		local entry = newEntry(userId, create(userId), "session")
		entry.reason = reason
		entries[userId] = entry
		return entry.data, "session", reason
	end

	-- Load (or create) a player's profile and take its session lock. Yields.
	-- alive() (optional) -> false when the player left meanwhile.
	-- Returns profile, mode ("datastore" | "session"), reason (why session), or nil, nil, "Left".
	function self.load(userId, alive)
		local waited = 0
		while entries[userId] and entries[userId].releasing and waited < 30 do
			pause(0.25) -- the same player's last visit is still being saved
			waited += 0.25
		end
		local existing = entries[userId]
		if existing then
			if not existing.releasing then
				return existing.data, existing.mode, existing.reason
			end
			return sessionEntry(userId, "Busy")
		end
		if sessionOnly then
			if not warnedSession then
				warnedSession = true
				say("[Store] no data store (" .. sessionReason .. "): profiles last for this session only")
			end
			return sessionEntry(userId, sessionReason)
		end

		local key = Store.key(userId)
		local reason = "LoadFailed"
		local attempts = opts.loadAttempts or Store.LOAD_ATTEMPTS
		for attempt = 1, attempts do
			local locked = false
			local ok, doc = pcall(backend.UpdateAsync, backend, key, function(old)
				locked = false
				if
					type(old) == "table"
					and type(old.lock) == "table"
					and old.lock.job ~= jobId
					and clock() - (tonumber(old.lock.at) or 0) < stale
				then
					locked = true -- another server holds it: leave it alone
					return nil
				end
				local new = type(old) == "table" and old or { version = version, rev = 0 }
				new.rev = (tonumber(new.rev) or 0) + 1
				new.lock = { job = jobId, at = clock() }
				return new
			end)
			local got = ok and type(doc) == "table"
			if alive and not alive() then
				if got then
					dropLock(key)
				end
				return nil, nil, "Left"
			end
			if got then
				local data = doc.data
				local original = nil -- the save as it is in the store, when it is of an older version
				if type(data) == "table" then
					local fromVersion = tonumber(doc.version) or 1
					if fromVersion < version then
						-- not when this very version is already kept (a migrated save whose first write
						-- landed without the version moving on cannot exist, but never keep two)
						local kept = type(doc.backup) == "table" and (tonumber(doc.backup.version) or 1) == fromVersion
						if not kept and type(doc.backups) == "table" and doc.backups["v" .. tostring(fromVersion)] ~= nil then
							kept = true
						end
						if not kept then
							original = { version = fromVersion, at = clock(), data = deepCopy(data) }
						end
					end
					local good, restored = pcall(upgrade, data, doc.version, userId)
					if not good or type(restored) ~= "table" then
						-- never overwrite a save this build cannot read
						say("[Store] a saved profile could not be read (" .. tostring(restored) .. "); it is left untouched")
						dropLock(key)
						return sessionEntry(userId, "Unreadable")
					end
					data = restored
				else
					data = create(userId) -- first visit
				end
				local entry = newEntry(userId, data, "datastore")
				entry.backup = original -- written with the first save of the migrated profile (see writeDoc)
				entry.rev = tonumber(doc.rev) or 0
				entries[userId] = entry
				return entry.data, "datastore", nil
			end
			if ok and locked then
				reason = "Locked"
				if attempt < attempts then
					pause(opts.lockRetrySeconds or 5)
				end
			else
				reason = "LoadFailed"
				if isStudio then
					-- Studio without API access: every call fails. Do not keep the developer waiting.
					sessionOnly = true
					sessionReason = "NoApiAccess"
					if not warnedSession then
						warnedSession = true
						say("[Store] the data store cannot be reached from Studio (" .. tostring(doc) .. "): profiles last for this session only. Enable Studio access to API services to test real saving.")
					end
					return sessionEntry(userId, sessionReason)
				end
				if attempt < attempts then
					pause(math.min(2 * attempt, 8))
				end
			end
		end
		say("[Store] a profile could not be loaded (" .. reason .. "): that player plays this session without saving")
		return sessionEntry(userId, reason)
	end

	-- The transaction of the Lucky Shop kit. Yields. Returns a copy of the saved profile only on
	-- durable success; nil (and a reason) otherwise. See the header.
	function self.atomic(userId, transform)
		local entry = entries[userId]
		if not entry or entry.releasing then
			return nil, "NoProfile"
		end
		if entry.mode ~= "datastore" and not isStudio then
			return nil, "NotSaved" -- a live server never "grants" into a profile that is not backed by the store
		end
		lock(entry)
		if entry.released or entries[userId] ~= entry or (entry.mode ~= "datastore" and not isStudio) then
			unlock(entry)
			return nil, "NoProfile"
		end
		entry.blocking = true
		local ok, result, reason = pcall(transact, entry, transform)
		entry.blocking = false
		unlock(entry)
		if not ok then
			say("[Store] transaction failed: " .. tostring(result))
			return nil, "Error"
		end
		return result, reason
	end

	-- Autosave one player now (also the lock heartbeat). Yields. Returns true when the store has it.
	function self.save(userId)
		local entry = entries[userId]
		if not entry or entry.releasing then
			return false
		end
		if entry.mode ~= "datastore" then
			return false
		end
		lock(entry)
		if entry.released or entry.mode ~= "datastore" then
			unlock(entry)
			return false
		end
		local ok, outcome = pcall(snapshotWrite, entry, false)
		if ok and outcome == "Mismatch" then
			entry.blocking = true
			local ok2, saved = pcall(transact, entry, function(draft)
				return draft
			end)
			entry.blocking = false
			outcome = (ok2 and saved ~= nil) and "Saved" or "Failed"
		end
		local good = ok and outcome == "Saved"
		local failures = entry.failures
		unlock(entry)
		if not good and failures == 3 then
			say("[Store] saving keeps failing for a player; will keep trying")
			note(userId, "SaveFailed")
		end
		return good
	end

	-- Final save and unlock when the player leaves. Yields. Returns true when the store has it
	-- (or the profile was session only).
	function self.release(userId)
		local entry = entries[userId]
		if not entry or entry.releasing then
			return false
		end
		entry.releasing = true
		lock(entry)
		local good = true
		if entry.mode == "datastore" then
			good = false
			for attempt = 1, 3 do
				local ok, outcome = pcall(snapshotWrite, entry, true)
				if ok and outcome == "Saved" then
					good = true
					break
				end
				if ok and outcome == "LockLost" then
					break
				end
				if attempt < 3 then
					pause(attempt)
				end
			end
			if not good then
				say("[Store] the final save of a leaving player failed")
			end
		end
		entry.released = true
		if entries[userId] == entry then
			entries[userId] = nil
		end
		unlock(entry)
		return good
	end

	-- Run fn now, or as soon as the player's atomic write in flight has finished (see the header).
	function self.whenIdle(userId, fn)
		local entry = entries[userId]
		if entry and entry.blocking then
			table.insert(entry.actions, fn)
		else
			fn()
		end
	end

	function self.get(userId)
		local entry = entries[userId]
		return entry and entry.data or nil
	end

	-- { mode, saved (bool: backed by the data store), reason, bytes, failures, lastSave, held } | nil
	function self.info(userId)
		local entry = entries[userId]
		if not entry then
			return nil
		end
		return {
			mode = entry.mode,
			saved = entry.mode == "datastore",
			reason = entry.reason,
			bytes = entry.bytes,
			failures = entry.failures,
			lastSave = entry.lastSave,
			held = entry.blocking,
		}
	end

	-- is one of this player's atomic writes in flight right now (gameplay held)? Never yields and
	-- allocates nothing: the gym asks on every tick of its rep timer.
	function self.held(userId)
		local entry = entries[userId]
		return entry ~= nil and entry.blocking == true
	end

	-- may this player's profile take a paid grant right now?
	function self.canGrant(userId)
		local entry = entries[userId]
		return entry ~= nil and not entry.releasing and (entry.mode == "datastore" or isStudio)
	end

	-- one autosave pass: saves every profile whose last save is at least `interval` seconds old
	function self.autosave(interval)
		interval = interval or Store.AUTOSAVE_SECONDS
		local due = {}
		for userId, entry in pairs(entries) do
			if entry.mode == "datastore" and not entry.releasing and clock() - entry.lastSave >= interval then
				table.insert(due, userId)
			end
		end
		for _, userId in ipairs(due) do
			task.spawn(self.save, userId)
		end
		return #due
	end

	-- shutdown: final save of everybody, waiting up to `timeout` seconds
	function self.closeAll(timeout)
		local pending = 0
		local ids = {}
		for userId in pairs(entries) do
			table.insert(ids, userId)
		end
		for _, userId in ipairs(ids) do
			pending += 1
			task.spawn(function()
				pcall(self.release, userId)
				pending -= 1
			end)
		end
		local waited = 0
		while pending > 0 and waited < (timeout or 25) do
			pause(0.2)
			waited += 0.2
		end
		return pending == 0
	end

	function self.sessionOnly()
		return sessionOnly
	end

	return self
end

----------------------------------------------------------------------------------------
-- The game's one store: Store.start(opts) once at server start, then Store.atomic(userId,
-- transform), Store.load, Store.save, Store.release, Store.whenIdle, Store.held, Store.get, Store.info,
-- Store.canGrant, Store.autosave, Store.closeAll.
----------------------------------------------------------------------------------------
Store.started = false

function Store.atomic(_userId, _transform)
	return nil, "NotStarted"
end

function Store.whenIdle(_userId, fn)
	fn()
end

function Store.held(_userId)
	return false
end

function Store.start(opts)
	if Store.started then
		return Store.instance
	end
	local instance = Store.new(opts)
	for name, fn in pairs(instance) do
		Store[name] = fn
	end
	Store.instance = instance
	Store.started = true
	return instance
end

return Store
