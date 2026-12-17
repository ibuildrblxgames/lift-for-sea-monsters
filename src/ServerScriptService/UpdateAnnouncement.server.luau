--!nonstrict
-- UPDATE ANNOUNCEMENT (server): a big banner each player sees ONCE after an update.
-- For the next update: change UPDATE_ID and the words below, then publish. Everybody sees the new
-- banner the first time they join a server running that version (for example after a restart).
-- The banner itself is drawn by StarterPlayerScripts.UpdateAnnouncement.

local UPDATE_ID = "2026-12-15-biomes" -- any new text here shows the banner to everybody again
local KICKER = "New Update"          -- the small line on top
local HEADLINE = "10 NEW BIOMES"     -- the big line
local SECONDS = 6                    -- how long it stays on screen

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

local event = ReplicatedStorage:FindFirstChild("UpdateAnnouncementEvent")
if not event then
	event = Instance.new("RemoteEvent")
	event.Name = "UpdateAnnouncementEvent"
	event.Parent = ReplicatedStorage
end

-- who has seen which update; without a data store (Studio without API access) everybody is shown it
local store = nil
pcall(function()
	store = DataStoreService:GetDataStore("UpdateAnnouncements_v1")
end)
local inStudio = RunService:IsStudio() -- Studio always shows it and never marks it as seen

local asked = {}   -- [player] = true once the client said it is ready
local pending = {} -- [player] = true while a banner is on that player's screen

event.OnServerEvent:Connect(function(player, what)
	if what == "ready" then
		if asked[player] then
			return
		end
		asked[player] = true
		if store and not inStudio then
			local ok, seen = pcall(store.GetAsync, store, "u_" .. player.UserId)
			if ok and seen == UPDATE_ID then
				return
			end
		end
		if player.Parent ~= Players then
			return
		end
		pending[player] = true
		event:FireClient(player, { id = UPDATE_ID, kicker = KICKER, headline = HEADLINE, seconds = SECONDS })
	elseif what == "seen" then
		if not pending[player] then
			return
		end
		pending[player] = nil
		if store and not inStudio then
			pcall(store.SetAsync, store, "u_" .. player.UserId, UPDATE_ID)
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	asked[player] = nil
	pending[player] = nil
end)
