--!nonstrict
-- SERVER9 working tool (Edit mode only, NOT part of the game, never required by it).
-- Applies exact text edits to a script: every `old` text must occur exactly once.
--   local P = require(game.ServerStorage.Server4Staging.ZPatch:Clone())
--   P.run(script, { { "rep", old, new }, { "cut", from, upTo, new }, { "between", from, through, new } })
-- A step that does not apply is skipped and reported; the others are applied. The result is saved
-- when at least one step applied; the report says whether it compiles.
local P = {}
local function once(src, a)
	local i, j = string.find(src, a, 1, true)
	if not i then
		error("missing: " .. string.sub(a, 1, 70), 0)
	end
	if string.find(src, a, j + 1, true) then
		error("ambiguous: " .. string.sub(a, 1, 70), 0)
	end
	return i, j
end
function P.run(target, steps)
	local src = target.Source
	local report, applied = {}, 0
	for n, step in ipairs(steps) do
		local ok, result = pcall(function()
			local kind = step[1]
			if kind == "rep" then
				local i, j = once(src, step[2])
				return string.sub(src, 1, i - 1) .. step[3] .. string.sub(src, j + 1)
			elseif kind == "cut" then
				local i = once(src, step[2])
				local j = once(src, step[3])
				assert(j > i, "order")
				return string.sub(src, 1, i - 1) .. step[4] .. string.sub(src, j)
			elseif kind == "between" then
				local i = once(src, step[2])
				local _, j = once(src, step[3])
				assert(j > i, "order")
				return string.sub(src, 1, i - 1) .. step[4] .. string.sub(src, j + 1)
			end
			error("unknown step kind", 0)
		end)
		if ok then
			src = result
			applied += 1
		else
			table.insert(report, "step " .. n .. " FAILED: " .. tostring(result))
		end
	end
	local f, err = loadstring(src)
	if applied > 0 then
		target.Source = src
	end
	table.insert(report, target.Name .. ": " .. applied .. "/" .. #steps .. " applied, " .. #src .. " chars, " .. (f and "compiles" or ("DOES NOT COMPILE: " .. tostring(err))))
	return table.concat(report, "\n")
end
-- loadstring check over a list of scripts
function P.check(list)
	local out = {}
	for _, s in ipairs(list) do
		local f, err = loadstring(s.Source)
		table.insert(out, s:GetFullName() .. " " .. #s.Source .. " " .. (f and "ok" or ("ERROR " .. tostring(err))))
	end
	return table.concat(out, "\n")
end
return P
