--!nonstrict
-- LIFT FOR SEA MONSTERS / OceanGuide.GuidePath (client, pure math: no instances).
-- Where the chevrons of one guide path lie: a straight line on the floor from the player's feet to
-- the target, chevrons from START studs in front of the feet, SPACING apart, at most MAX of them
-- (far away they bunch at the player's feet and point the way), none inside ARRIVE studs of the
-- target. `phase` (0..1, growing with time) slides every chevron one SPACING toward the target
-- per cycle (a conveyor: they fade in at the feet and fade out near the target); calm = static.
--
--   Path.layout(from, to, phase, calm) -> list of { pos = Vector3 (Y = 0), s = studs from the feet,
--                                          alpha = 0..1 (1 = fully shown) }, dir (unit XZ), dist
--   Path.samples(from, to, heightAt) -> list of { s, y }   floor heights along the line (re-path)
--   Path.heightAt(samples, s, fallback) -> y               linear between samples
--   Path.chevron(pos, dir, y) -> leftArmCFrame, rightArmCFrame
--   Path.ARM = Vector3 size of one arm (X width, Y thickness, Z length)

local Path = {}

Path.MAX = 8
Path.SPACING = 1.9
Path.START = 1.8 -- first chevron this far in front of the feet
Path.STOP = 2.0 -- the conveyor ends this far before the target
Path.ARRIVE = 3.0 -- closer than this: no chevrons (the player is there)
Path.FADE = 0.7 -- in SPACING units: how long a chevron takes to fade in / out
Path.SAMPLES = 9
Path.LIFT = 0.07 -- chevron centre above the floor
Path.ARM = Vector3.new(0.44, 0.1, 1.55)
Path.ARM_ANGLE = math.rad(42)
Path.TIP = 0.5 -- the tip sits this far in front of the chevron's centre

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

function Path.layout(from, to, phase, calm)
	local d = flat(to) - flat(from)
	local dist = d.Magnitude
	if dist < Path.ARRIVE or dist ~= dist then
		return {}, Vector3.new(0, 0, -1), dist
	end
	local dir = d / dist
	local run = math.max(0, dist - Path.START - Path.STOP) -- where chevrons may stand
	local count = math.clamp(math.floor(run / Path.SPACING) + 1, 1, Path.MAX)
	local shift = calm and 0 or (phase % 1)
	local out = table.create(count)
	local base = flat(from)
	for i = 0, count - 1 do
		local k = i + shift -- 0 .. count
		local s = Path.START + k * Path.SPACING
		local alpha = 1
		if not calm then
			local fadeIn = math.clamp(k / Path.FADE, 0, 1)
			local fadeOut = math.clamp((count - k) / Path.FADE, 0, 1)
			alpha = math.min(fadeIn, fadeOut)
		end
		-- never past the end of the run (the last one fades out there)
		local room = (Path.START + run + Path.SPACING * 0.35) - s
		if room < 0 then
			alpha = 0
		elseif room < Path.SPACING * 0.5 then
			alpha = math.min(alpha, room / (Path.SPACING * 0.5))
		end
		out[i + 1] = { pos = base + dir * s, s = s, alpha = alpha }
	end
	return out, dir, dist
end

-- floor heights along the first part of the line (where chevrons can be)
function Path.samples(from, to, heightAt)
	local d = flat(to) - flat(from)
	local dist = d.Magnitude
	local reach = math.min(dist, Path.START + (Path.MAX + 1) * Path.SPACING)
	local dir = dist > 1e-3 and d / dist or Vector3.new(0, 0, -1)
	local out = {}
	local n = Path.SAMPLES
	for i = 0, n - 1 do
		local s = reach * i / (n - 1)
		local p = flat(from) + dir * s
		local y = heightAt(p.X, p.Z)
		out[i + 1] = { s = s, y = y }
	end
	return out
end

function Path.heightAt(samples, s, fallback)
	if type(samples) ~= "table" or #samples == 0 then
		return fallback
	end
	local prev = samples[1]
	if s <= prev.s then
		return prev.y or fallback
	end
	for i = 2, #samples do
		local cur = samples[i]
		if s <= cur.s then
			if prev.y == nil or cur.y == nil then
				return cur.y or prev.y or fallback
			end
			local span = cur.s - prev.s
			local u = span > 1e-6 and (s - prev.s) / span or 0
			return prev.y + (cur.y - prev.y) * u
		end
		prev = cur
	end
	return prev.y or fallback
end

-- the two arms of a chevron whose tip points along `dir`
function Path.chevron(pos, dir, y)
	local centre = Vector3.new(pos.X, y + Path.LIFT, pos.Z)
	local cf = CFrame.lookAt(centre, centre + dir) -- -Z = toward the target
	local half = Path.ARM.Z * 0.5
	local sa, ca = math.sin(Path.ARM_ANGLE), math.cos(Path.ARM_ANGLE)
	local tip = Vector3.new(0, 0, -Path.TIP)
	local left = cf * CFrame.new(tip + Vector3.new(-sa, 0, ca) * half) * CFrame.Angles(0, -Path.ARM_ANGLE, 0)
	local right = cf * CFrame.new(tip + Vector3.new(sa, 0, ca) * half) * CFrame.Angles(0, Path.ARM_ANGLE, 0)
	return left, right
end

return Path
