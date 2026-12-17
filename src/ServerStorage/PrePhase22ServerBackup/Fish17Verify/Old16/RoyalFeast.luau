--!nonstrict
-- LIFT THE OCEAN! / RoyalFeast (server). From the owner's Bait-Market kit (Server/RoyalFeast.luau).
-- Server-only configuration. A zero ID disables the pass: the offer is shown as "not on sale yet"
-- and can never be prompted. No live prompts are installed here.
-- THE OWNER creates the one-time game pass (design price 599 Robux) and puts its id in `passId`
-- himself. Nothing else in the game may set it. Ownership is only ever read from
-- MarketplaceService:UserOwnsGamePassAsync(passId), and only when passId > 0.
return table.freeze({
	id = "royal_feast",
	key = "feast", -- the key of the existing pass offer / prompt path (Shop "offer" / "prompt")
	name = "Royal Feast",
	passId = 0,
	targetRobux = 599,
	multiplier = 2,
})
