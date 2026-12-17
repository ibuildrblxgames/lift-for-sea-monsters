--!nonstrict
-- LIFT THE OCEAN! / self-tests, part five (phase 10: selling from the tank, Replace, the carry
-- deadline's settings). A child of the Tests module, like Phase7 / Phase8 / Phase9: Tests.run()
-- calls the function below with its `test` and helpers, so these tests count in the same
-- "[OceanTests] N passed, M failed".
-- (The same rules through the remotes, the Carry deadline and its timers: the integration cases of
-- the working tools, ServerStorage.Server4Staging.ZCases, 30 and up.)
return function(ctx)
	local test, expect, expectEqual = ctx.test, ctx.expect, ctx.expectEqual
	local Config, CatchMath, Cash, BigCash = ctx.Config, ctx.CatchMath, ctx.Cash, ctx.BigCash
	local Profile, Remotes = ctx.Profile, ctx.Remotes
	local T, ZONES, KOI, TITAN = ctx.T, ctx.ZONES, ctx.KOI, ctx.TITAN
	local profileWith = ctx.profileWith

	local COSMIC = Config.creatures[ZONES[12].id] -- the six Cosmic Ocean creatures (phase 28: zone 12, no longer the last)
	local STAR = COSMIC[#COSMIC].id -- the rarest of them

	local function copy(v)
		if type(v) ~= "table" then
			return v
		end
		local out = {}
		for k, x in pairs(v) do
			out[k] = copy(x)
		end
		return out
	end
	local function same(a, b)
		if type(a) ~= type(b) then
			return false
		end
		if type(a) ~= "table" then
			return a == b
		end
		for k, x in pairs(a) do
			if not same(x, b[k]) then
				return false
			end
		end
		for k in pairs(b) do
			if a[k] == nil then
				return false
			end
		end
		return true
	end

	-- a profile with one creature of the given variant in slot `slotIndex`, docked at time 0
	local function withSpecimen(speciesId, size, mutation, slotIndex, stage)
		local profile = Profile.new(0)
		if stage then
			expect(Profile.setCosmic(profile, 0, stage), "setup: the Cosmic rank")
		end
		local ok, reason = Profile.dock(profile, 0, slotIndex or 1, speciesId, { size = size, mutation = mutation })
		expect(ok, "setup dock failed: " .. tostring(reason))
		return profile
	end

	test("phase 10 settings: carryTimeout is 180 s and longer than the decision timeout; the Tank remote is registered once", function()
		expectEqual(T.timing.carryTimeout, 180, "Config.tuning.timing.carryTimeout")
		expectEqual(T.timing.decisionTimeout, 45, "Config.tuning.timing.decisionTimeout")
		expect(T.timing.carryTimeout > T.timing.decisionTimeout, "the carry deadline is the longer one")
		local found = 0
		for _, name in ipairs(Remotes.names) do
			if name == "Tank" then
				found = found + 1
			end
		end
		expectEqual(found, 1, "Remotes.names holds Tank once")
		expect(table.find(Remotes.names, "Decision") ~= nil and table.find(Remotes.names, "Pin") ~= nil, "the old remotes are still there")
	end)

	test("Profile.sell pays exactly what Profile.release pays for that creature and frees the slot (every size and mutation, Cosmic ranks)", function()
		local picks = {
			{ KOI, "Standard", "Natural", nil },
			{ KOI, "Giant", "Gilded", nil },
			{ TITAN, "Colossal", "Celestial", nil },
			{ TITAN, "Large", "Prismatic", nil },
			{ STAR, "Standard", "Natural", 0 },
			{ STAR, "Colossal", "Celestial", 1 },
			{ STAR, "Giant", "Prismatic", 3 },
		}
		for _, pick in ipairs(picks) do
			local label = table.concat({ pick[1], pick[2], pick[3], tostring(pick[4]) }, " / ")
			local a = withSpecimen(pick[1], pick[2], pick[3], 2, pick[4])
			a.coins = "12345678901234567890"
			local b = copy(a)
			local uid = a.slots[2].uid
			local rate = Profile.slotRate(a, 2)
			local value = Profile.sellValue(a, 2)
			expectEqual(value, BigCash.mulSmall(rate, T.releaseSeconds), label .. ": sellValue = 20 x its own rate")
			expectEqual(value, Profile.releaseValue(a, pick[1], { size = pick[2], mutation = pick[3] }), label .. ": sellValue = releaseValue")
			local ok, reason, sold = Profile.sell(a, 7.25, 2, uid)
			expect(ok, label .. ": sell refused: " .. tostring(reason))
			local ok2, _, payout = Profile.release(b, 7.25, pick[1], { size = pick[2], mutation = pick[3] })
			expect(ok2, label .. ": release")
			expectEqual(sold.coins, payout, label .. ": the payout is Release's payout")
			expectEqual(a.coins, b.coins, label .. ": the wallets agree to the last digit")
			expectEqual(a.milli, b.milli, label .. ": and to the thousandth")
			expectEqual(a.slots[2], false, label .. ": the slot is empty")
			expectEqual(sold.slot, 2, label .. ": slot")
			expectEqual(sold.uid, uid, label .. ": uid")
			expectEqual(sold.speciesId, pick[1], label .. ": speciesId")
			expectEqual(sold.name, Config.species[pick[1]].name, label .. ": name")
			expectEqual(sold.tier, Config.species[pick[1]].tier, label .. ": tier")
			expectEqual(sold.size, pick[2], label .. ": size")
			expectEqual(sold.mutation, pick[3], label .. ": mutation")
			expectEqual(sold.rate, rate, label .. ": rate")
			expectEqual(Profile.totalRate(a), "0", label .. ": it earns nothing any more")
			if pick[4] and Profile.cosmicStage(a) == pick[4] then
				expectEqual(rate, Cash.rate(pick[1], pick[2], pick[3], pick[4]), label .. ": the Cosmic rank is in the rate")
			end
		end
	end)

	test("Profile.sell settles the income first at the old rate, then the creature stops earning", function()
		local profile = profileWith({ KOI, TITAN }) -- $1/s and $125/s (phase 12: the kit's base rates), docked at 0
		local start = profile.coins
		local ok, _, sold = Profile.sell(profile, 10, 2, profile.slots[2].uid)
		expect(ok, "sell")
		expectEqual(sold.coins, "2500", "20 s of $125/s")
		expectEqual(profile.coins, BigCash.add(start, "3760"), "10 s of $126/s, then the payout")
		expectEqual(profile.milli, 0, "nothing owed")
		local coins = Profile.walletAt(profile, 20)
		expectEqual(coins, BigCash.add(start, "3770"), "afterwards only the Koi earns")
	end)

	test("Profile.sell refusals pay nothing and change no slot: wrong uid, empty slot, pinned slot, bad slot, bad arguments", function()
		local profile = profileWith({ KOI, TITAN })
		local uid = profile.slots[2].uid
		expect(Profile.pin(profile, 0, 1, true), "setup pin")
		local before = copy(profile)
		local function refused(reason, now, slotIndex, id)
			local ok, why, info = Profile.sell(profile, now, slotIndex, id)
			expect(ok == false and why == reason and info == nil, "wanted " .. reason .. ", got " .. tostring(ok) .. " " .. tostring(why))
			expect(same(profile.slots, before.slots), reason .. ": the tank is as it was")
		end
		refused("SlotChanged", 0, 2, uid + 1)
		refused("SlotChanged", 0, 2, profile.slots[1].uid)
		refused("SlotEmpty", 0, 3, uid)
		refused("SlotPinned", 0, 1, profile.slots[1].uid)
		refused("BadSlot", 0, 0, uid)
		refused("BadSlot", 0, #profile.slots + 1, uid)
		refused("BadSlot", 0, 1.5, uid)
		refused("BadArguments", 0, 2, nil)
		refused("BadArguments", 0, 2, 0)
		refused("BadArguments", 0, 2, 2.5)
		refused("BadArguments", 0, 2, tostring(uid))
		refused("BadTime", 0 / 0, 2, uid)
		refused("BadTime", nil, 2, uid)
		expect(same(profile, before), "no refusal changed the profile at all")
		expectEqual(Profile.sellValue(profile, 3), nil, "an empty slot has no sell value")
	end)

	test("a repeated sell never pays twice and never sells the next creature in that slot", function()
		local profile = profileWith({ KOI, TITAN })
		local uid = profile.slots[2].uid
		expect(Profile.sell(profile, 0, 2, uid), "the sale")
		local coins = profile.coins
		local ok, reason = Profile.sell(profile, 0, 2, uid)
		expect(ok == false and reason == "SlotEmpty", "the repeat finds the slot empty")
		expectEqual(profile.coins, coins, "and pays nothing")
		expect(Profile.dock(profile, 0, 2, TITAN), "another Titan moves in")
		expect(profile.slots[2].uid ~= uid, "it is another specimen")
		ok, reason = Profile.sell(profile, 0, 2, uid)
		expect(ok == false and reason == "SlotChanged", "the late repeat cannot sell it")
		expectEqual(profile.coins, coins, "and pays nothing")
		expectEqual(profile.slots[2].speciesId, TITAN, "the newcomer stays")
	end)

	test("Profile.replace sells the creature in the slot and docks the catch there in one step: the wallet and the tank equal sell-then-dock", function()
		local a = profileWith({ KOI, TITAN })
		a.coins = "999999999999999999999999"
		local b = copy(a)
		local oldUid = a.slots[1].uid
		local extra = { size = "Giant", mutation = "Gilded", uid = Profile.newUid(a) }
		Profile.newUid(b)
		local ok, reason, info = Profile.replace(a, 12.5, 1, TITAN, extra)
		expect(ok, "replace refused: " .. tostring(reason))
		expect(Profile.sell(b, 12.5, 1, oldUid), "twin: sell")
		expect(Profile.dock(b, 12.5, 1, TITAN, { size = "Giant", mutation = "Gilded", uid = extra.uid }), "twin: dock")
		expectEqual(a.coins, b.coins, "the same wallet")
		expectEqual(a.milli, b.milli, "the same thousandths")
		expect(same(a.slots, b.slots), "the same tank")
		expectEqual(a.slots[1].uid, extra.uid, "the catch kept its uid")
		expectEqual(a.slots[1].pinned, false, "not pinned")
		expectEqual(info.sold, "20", "the Koi's payout")
		expectEqual(info.oldSpeciesId, KOI, "oldSpeciesId")
		expectEqual(info.oldName, Config.species[KOI].name, "oldName")
		expectEqual(info.oldUid, oldUid, "oldUid")
		expectEqual(info.oldSize, "Standard", "oldSize")
		expectEqual(info.oldMutation, "Natural", "oldMutation")
		expectEqual(info.oldRate, "1", "oldRate")
		expectEqual(info.newRate, "625", "newRate: 125 x 2.5 x 2")
		expectEqual(info.gain, "624", "gain")
		expectEqual(info.loss, "0", "loss")
		-- a cheaper catch: the loss is reported, the payout is still the old creature's
		local c = profileWith({ TITAN })
		local start = c.coins
		ok, reason, info = Profile.replace(c, 0, 1, KOI, nil)
		expect(ok, "replace with a cheaper catch: " .. tostring(reason))
		expectEqual(info.sold, "2500", "the Titan's payout")
		expectEqual(info.gain, "0", "gain")
		expectEqual(info.loss, "124", "loss")
		expectEqual(c.coins, BigCash.add(start, "2500"), "paid once")
		expectEqual(c.slots[1].speciesId, KOI, "the Koi sits there now")
	end)

	test("Profile.replace refuses a pinned slot, an empty slot, a changed slot, the same specimen twice and an unknown creature; a refusal pays nothing", function()
		local profile = profileWith({ KOI, TITAN })
		expect(Profile.pin(profile, 0, 2, true), "setup pin")
		local before = copy(profile)
		local function refused(reason, ...)
			local ok, why, info = Profile.replace(profile, ...)
			expect(ok == false and why == reason and info == nil, "wanted " .. reason .. ", got " .. tostring(ok) .. " " .. tostring(why))
			expect(same(profile, before), reason .. ": nothing changed")
		end
		refused("SlotPinned", 0, 2, KOI, nil)
		refused("SlotEmpty", 0, 3, KOI, nil)
		refused("SlotChanged", 0, 1, TITAN, nil, profile.slots[1].uid + 40)
		refused("DuplicateSpecimen", 0, 1, TITAN, { uid = profile.slots[2].uid })
		refused("UnknownSpecies", 0, 1, "NoSuchCreature", nil)
		refused("BadSlot", 0, 0, KOI, nil)
		refused("BadTime", 0 / 0, 1, KOI, nil)
		local ok = Profile.replace(profile, 0, 1, TITAN, nil, profile.slots[1].uid)
		expect(ok, "with the right uid it goes through")
	end)

	test("Profile.swap is unchanged: the replaced creature is gone and pays nothing", function()
		local profile = profileWith({ KOI })
		local start = profile.coins
		local ok, _, info = Profile.swap(profile, 0, 1, TITAN, nil)
		expect(ok, "swap")
		expectEqual(profile.coins, start, "no cash")
		expectEqual(info.sold, nil, "no payout reported")
		expectEqual(info.oldSpeciesId, KOI, "oldSpeciesId")
		expectEqual(profile.slots[1].speciesId, TITAN, "the Titan sits there")
		for key, value in pairs(profile) do
			if key ~= "slots" and type(value) == "table" then
				for _, entry in pairs(value) do
					expect(not (type(entry) == "table" and entry.speciesId == KOI), "the Koi is not kept in profile." .. tostring(key))
				end
			end
		end
	end)

	test("snapshot.slots: every occupied row carries uid and sell (what selling pays now) beside every earlier field; an empty slot stays false", function()
		local profile = Profile.new(0)
		expect(Profile.dock(profile, 0, 1, KOI, { size = "Large", mutation = "Gilded" }), "dock 1")
		expect(Profile.dock(profile, 0, 3, STAR, { size = "Colossal", mutation = "Celestial" }), "dock 3")
		expect(Profile.pin(profile, 0, 3, true), "pin 3")
		local snapshot = Profile.snapshot(profile, 5, {})
		expectEqual(snapshot.tank, nil, "the rows live in snapshot.slots (there is no snapshot.tank)")
		expectEqual(snapshot.slots[2], false, "an empty slot")
		for _, i in ipairs({ 1, 3 }) do
			local row, slot = snapshot.slots[i], profile.slots[i]
			for _, field in ipairs({ "uid", "speciesId", "name", "rate", "tier", "pinned", "size", "mutation", "sell" }) do
				expect(row[field] ~= nil, "slots[" .. i .. "]." .. field)
			end
			expectEqual(row.uid, slot.uid, "uid")
			expect(BigCash.valid(row.sell), "sell is a canonical digit string")
			expectEqual(row.sell, BigCash.mulSmall(row.rate, T.releaseSeconds), "sell = 20 x rate")
			expectEqual(row.sell, Profile.sellValue(profile, i), "sell = Profile.sellValue")
			expectEqual(row.sell, CatchMath.releasePayout(row.rate), "sell = CatchMath.releasePayout(rate)")
		end
		expectEqual(snapshot.slots[1].sell, "60", "Large Gilded Koi: 1 x 1.5 x 2 x 20")
		expectEqual(snapshot.slots[3].pinned, true, "a pinned row still shows its value")
		-- the value follows the Cosmic rank
		local before = snapshot.slots[3].sell
		expect(Profile.setCosmic(profile, 5, 3), "rank 3")
		local after = Profile.snapshot(profile, 5, {}).slots[3].sell
		if Profile.cosmicStage(profile) == 3 then
			expectEqual(after, BigCash.mulSmall(before, 1000), "x1000 at Cosmic rank 3")
		else
			expectEqual(after, before, "the Cosmic test is off: unchanged")
		end
	end)

	test("selling with very large cash: exact to the last digit on a 100-digit wallet; at the 120-digit ceiling the sale is refused and the creature kept", function()
		local profile = withSpecimen(STAR, "Colossal", "Celestial", 1, 3)
		local uid = profile.slots[1].uid
		local value = Profile.sellValue(profile, 1)
		expect(#value >= 16, "a payout beyond double precision (" .. value .. ")")
		local wallet = "7" .. string.rep("9", 99)
		profile.coins = wallet
		profile.milli = 999
		local ok, reason, sold = Profile.sell(profile, 0, 1, uid)
		expect(ok, "sell: " .. tostring(reason))
		expectEqual(sold.coins, value, "the payout")
		expectEqual(profile.coins, BigCash.add(wallet, value), "added exactly")
		expectEqual(#profile.coins, 100, "still 100 digits")
		expectEqual(profile.milli, 999, "the thousandths are untouched")
		-- Replace with the same big numbers
		local other = withSpecimen(STAR, "Colossal", "Celestial", 1, 3)
		other.coins = wallet
		local ok2, _, info = Profile.replace(other, 0, 1, KOI, nil)
		expect(ok2, "replace")
		expectEqual(info.sold, value, "the same payout")
		expectEqual(other.coins, BigCash.add(wallet, value), "added exactly")
		-- the ceiling
		local full = withSpecimen(STAR, "Colossal", "Celestial", 1, 3)
		full.coins = string.rep("9", 120)
		local fullUid = full.slots[1].uid
		ok, reason = Profile.sell(full, 0, 1, fullUid)
		expect(ok == false and reason == "WalletFull", "sell at the ceiling: " .. tostring(reason))
		expectEqual(full.coins, string.rep("9", 120), "the wallet is as it was")
		expectEqual(full.slots[1].uid, fullUid, "the creature is still there")
		ok, reason = Profile.replace(full, 0, 1, KOI, nil)
		expect(ok == false and reason == "WalletFull", "replace at the ceiling: " .. tostring(reason))
		expectEqual(full.slots[1].uid, fullUid, "and still there")
	end)
end
