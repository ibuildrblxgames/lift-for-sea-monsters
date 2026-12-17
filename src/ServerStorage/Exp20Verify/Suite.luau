--!nonstrict
-- Exp20Verify.Suite: the game's own suite (Tests), the integration cases (ZCases) and the earlier
-- independent checkers (Fish17Verify, Lots18Verify) on the candidate folders, counted here.
--   Z3 / Z4 run when asked for: Run(server, shared, { "Z3", "Z4" }) or options.others = true.
return function(ctx)
	local T = ctx.T

	T.case("Z1 the game's own suite (Tests through ZHarness.suiteReport): 0 failed", function()
		local passed, failed, fails = ctx.H.suiteReport(ctx.server, ctx.shared)
		T.pass(passed)
		for _, line in ipairs(fails or {}) do
			T.fail("suite: " .. line)
		end
		for _ = (fails and #fails or 0) + 1, failed do
			T.fail("suite: a failed check whose line was not found in the log")
		end
		T.note("Z1 suite: " .. tostring(passed) .. " passed, " .. tostring(failed) .. " failed")
	end)

	T.case("Z2 the integration cases (ZCases through ZHarness.run): 0 failed", function()
		if ctx.cases == nil then
			T.note("Z2 SKIPPED: no ZCases module found")
			return
		end
		local cases = require(ctx.cases:Clone())
		local passed, failed, lines = ctx.H.run(cases, ctx.server, ctx.shared)
		T.pass(passed)
		for _, line in ipairs(lines) do
			if string.sub(line, 1, 4) == "FAIL" then
				T.fail("ZCases: " .. string.sub(line, 1, 600))
			end
		end
		T.note("Z2 ZCases: " .. tostring(passed) .. " passed, " .. tostring(failed) .. " failed")
	end)

	local function other(tag, home, args)
		local folder = game:GetService("ServerStorage"):FindFirstChild(home)
		if folder == nil or folder:FindFirstChild("Run") == nil then
			T.fail(tag .. ": ServerStorage." .. home .. ".Run not found")
			return
		end
		local text, passed, failed = require(folder.Run:Clone())(ctx.server, ctx.shared, table.unpack(args or {}))
		T.pass(passed or 0)
		local shown = 0
		for line in string.gmatch(tostring(text) .. "\n", "(.-)\n") do
			if string.sub(line, 1, 4) == "FAIL" and shown < 30 then
				shown += 1
				T.note(tag .. " " .. string.sub(line, 1, 300))
			elseif string.sub(line, 1, 8) == "      - " and shown < 30 then
				shown += 1
				T.note(tag .. "   " .. string.sub(line, 1, 400))
			end
		end
		for _ = 1, failed or 0 do
			T.fail(home .. ": a failed check (see the NOTE lines '" .. tag .. " FAIL ..')")
		end
		T.note(tag .. " " .. home .. ": " .. string.match(tostring(text), "^[^\n]*"))
	end

	if ctx.options.others == true or (ctx.only ~= nil and T.wanted("Z3 ")) then
		T.case("Z3 Fish17Verify (phase 17's independent checker) on the same folders: 0 failed", function()
			other("Z3", "Fish17Verify")
		end)
	end
	if ctx.options.others == true or (ctx.only ~= nil and T.wanted("Z4 ")) then
		T.case("Z4 Lots18Verify (phase 18's independent checker) on the same folders: 0 failed", function()
			other("Z4", "Lots18Verify")
		end)
	end
end
