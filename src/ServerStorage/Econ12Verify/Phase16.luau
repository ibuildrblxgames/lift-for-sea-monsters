--!nonstrict
-- Econ12Verify.Phase16: RETIRED in phase 17 (SERVER job). The five groups this part held asserted
-- rules that phase 17 replaces ON PURPOSE (the owner's Bait-and-Fish kit):
--   A1  "AUTO uses the equipped bait: one portion per committed AUTO lift, luck = base + bonus"
--   A2  "AUTO with food and a data store: catch + debit are one write"
--       -> a bait is permanent and never used up; an AUTO lift and a 100x slam leave it on the chain
--          and get NO bonus (CONTRACT17 decision 2). Proven by ZCases 70 and 71, Econ12Verify F5,
--          M6 and O4, and the suite's Phase9 / Phase17 tests.
--   A3  "Result.oddsN = 1 / (species share in the rolled pool x size x mutation x earnings roll)"
--   A4  "CatchMath.specimenOdds as pure functions (864 outcomes in five pools)"
--       -> the odds of exactly this fish are species (1 in 6) x its rolled rarity x size x mutation
--          x earnings roll (CONTRACT17 decision 3). Proven by ZCases 74 (36 real lifts on every
--          route, the gift, snapshot.pending) and the suite's Phase16 / Phase17 tests (every
--          species x rarity x size x mutation x yield, the chances add up to 1).
--   A5  "the same scripted visit on the pre-phase-16 server and on the candidate gives the same
--       Results field by field" -> phase 17 changes what a catch is (two independent draws), so
--       the Results differ by design; the payload contract is K1 (Shape) and ZCases 70 .. 76.
-- The retired source is kept in ServerStorage.PrePhase17ServerBackup.Econ12Verify.Phase16.
return function(ctx)
	ctx.T.note("A1 .. A5 (phase 16: AUTO uses the bait / the old exact-odds formula / same Results as before phase 16) are RETIRED by phase 17: replaced by ZCases 70, 71, 74, Econ12Verify F5 / M6 / O4 / K1 and the suite's Phase9, Phase16 and Phase17 tests")
end
