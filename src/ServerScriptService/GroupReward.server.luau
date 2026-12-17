--!nonstrict
-- GROUP REWARD (server): members of the group get ONE free 100x Luck Slam, once per account.
-- The pop-up is StarterPlayerScripts.GroupReward. The charge is granted and saved by
-- LiftService.grantFreeSlam (one atomic save with the claim, never twice).

local GROUP_ID = 469759771 -- Bold Pixel Studios
local REWARD_KEY = "group:" .. GROUP_ID -- changing this would let everybody claim again

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GroupService = game:GetService("GroupService")

-- loaded on the first request, so this script never touches the game's start-up order
local LiftService = nil
local function lift()
	if LiftService == nil then
		LiftService = require(game:GetService("ServerScriptService"):WaitForChild("Ocean"):WaitForChild("LiftService"))
	end
	return LiftService
end

local remote = ReplicatedStorage:FindFirstChild("GroupReward")
if not remote then
	remote = Instance.new("RemoteFunction")
	remote.Name = "GroupReward"
	remote.Parent = ReplicatedStorage
end

-- Fresh membership: GetGroupsAsync asks Roblox each time (Player:IsInGroup keeps the answer it
-- had when the player joined the server, so it would miss a join made in the game).
-- Returns true / false, or nil when Roblox could not be asked.
local function isMember(player)
	local ok, groups = pcall(GroupService.GetGroupsAsync, GroupService, player.UserId)
	if ok and type(groups) == "table" then
		for _, g in ipairs(groups) do
			if g.Id == GROUP_ID then
				return true
			end
		end
		return false
	end
	local ok2, inGroup = pcall(player.IsInGroup, player, GROUP_ID)
	if ok2 and inGroup then
		return true
	end
	return nil
end

local lastCall = {} -- [player] = os.clock(): one request per second

remote.OnServerInvoke = function(player, action)
	local now = os.clock()
	if lastCall[player] and now - lastCall[player] < 1 then
		return { status = "Busy" }
	end
	lastCall[player] = now

	local claimed = lift().rewardClaimed(player, REWARD_KEY)
	if claimed == nil then
		return { status = "NotReady", groupId = GROUP_ID }
	end
	if claimed then
		return { status = "Claimed", groupId = GROUP_ID }
	end

	if action == "status" then
		return { status = "Open", groupId = GROUP_ID, member = isMember(player) == true }
	elseif action == "claim" then
		local member = isMember(player)
		if member == nil then
			return { status = "CheckFailed", groupId = GROUP_ID }
		end
		if not member then
			return { status = "NotMember", groupId = GROUP_ID }
		end
		local _, status = lift().grantFreeSlam(player, REWARD_KEY)
		return { status = status, groupId = GROUP_ID }
	end
	return { status = "BadRequest" }
end

Players.PlayerRemoving:Connect(function(player)
	lastCall[player] = nil
end)
