--!nonstrict
-- Fish17Verify.Suite: the game's own suite (Tests) and the integration cases (ZCases) on the
-- candidate folders, through the harness. Counted as checks of this report.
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
end
