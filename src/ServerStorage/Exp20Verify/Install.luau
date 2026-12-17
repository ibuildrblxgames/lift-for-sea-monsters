--!nonstrict
-- Exp20Verify.Install: moves verified modules of an inserted staging folder into Exp20Verify
-- (length + hash h=(h*31+byte)%2^32 and a compile check), then destroys the staging folder.
return function(stagingName, expect)
	local home = game:GetService("ServerStorage").Exp20Verify
	local st = home:FindFirstChild(stagingName)
	assert(st, "no staging folder " .. stagingName)
	for _, d in ipairs(st:GetDescendants()) do
		if d:IsA("PackageLink") then
			d:Destroy()
		end
	end
	local function h(s)
		local x = 0
		for i = 1, #s do
			x = (x * 31 + string.byte(s, i)) % 4294967296
		end
		return x
	end
	local out = {}
	for name, e in pairs(expect) do
		local m = st:FindFirstChild(name, true)
		if not m then
			table.insert(out, name .. " MISSING")
			continue
		end
		local s = m.Source
		local ok = #s == e[1] and h(s) == e[2]
		local f, err = loadstring(s)
		table.insert(out, name .. " " .. (ok and "ok" or "HASH MISMATCH") .. (f and "" or (" COMPILE " .. tostring(err))))
		if ok and f then
			local old = home:FindFirstChild(name)
			if old then
				old:Destroy()
			end
			m.Parent = home
		end
	end
	st:Destroy()
	return table.concat(out, "; ")
end
