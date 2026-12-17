--!nonstrict
-- Lots18Verify.Suite: the game's own suite (Tests), the integration cases (ZCases) and the phase-17
-- checker (Fish17Verify) on the candidate folders, counted as checks of this report.
--   Z3 (Fish17Verify, about 40 s) runs only when asked for: Run(server, shared, { "Z3" }) or
--   options.fish17 = true.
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
			T.note("Z2 SKIPPED: no ZCases module found (pass options.cases, 4th argument of Run)")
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

	local wantFish = ctx.options.fish17 == true or (ctx.only ~= nil and T.wanted("Z3 "))
	if wantFish then
		T.case("Z3 Fish17Verify (the independent checker of phase 17) on the same folders: 0 failed", function()
			local home = game:GetService("ServerStorage"):FindFirstChild("Fish17Verify")
			if home == nil or home:FindFirstChild("Run") == nil then
				T.note("Z3 SKIPPED: ServerStorage.Fish17Verify.Run not found")
				return
			end
			local text, passed, failed = require(home.Run:Clone())(ctx.server, ctx.shared)
			T.pass(passed or 0)
			local shown = 0
			for line in string.gmatch(tostring(text) .. "\n", "(.-)\n") do
				if string.sub(line, 1, 4) == "FAIL" or (string.sub(line, 1, 8) == "      - " and shown < 40) then
					shown += 1
					if string.sub(line, 1, 4) == "FAIL" then
						T.note("Z3 " .. string.sub(line, 1, 300))
					end
				end
			end
			for _ = 1, failed or 0 do
				T.fail("Fish17Verify: a failed check (see the NOTE lines 'Z3 FAIL ..' and run Fish17Verify.Run for the detail)")
			end
			T.note("Z3 Fish17Verify: " .. string.match(tostring(text), "^[^\n]*"))
		end)
	end
end
