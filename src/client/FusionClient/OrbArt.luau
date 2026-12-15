-- OrbArt: draws each stage's units out of plain UI (no image assets).
-- OrbArt.build(parent, art, tier, color, satellites) fills a square `parent`
-- and returns update(t), which animates it.

local OrbArt = {}

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local function frame(parent, x, y, w, h, color, transparency, z, round)
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(x, y)
	f.Size = UDim2.fromScale(w, h)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = transparency or 0
	f.BorderSizePixel = 0
	f.ZIndex = z or 1
	if round then
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(round, 0)
		c.Parent = f
	end
	f.Parent = parent
	return f
end

local function dot(parent, x, y, size, color, transparency, z)
	return frame(parent, x, y, size, size, color, transparency, z, 1)
end

local function outline(parent, color, thickness, transparency)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.Parent = parent
	return s
end

local function shade(parent, rotation, dark)
	local g = Instance.new("UIGradient")
	g.Rotation = rotation
	g.Color = ColorSequence.new(WHITE, dark or Color3.fromRGB(95, 95, 120))
	g.Parent = parent
	return g
end

local function shine(parent, z)
	local s = frame(parent, 0.34, 0.24, 0.3, 0.16, WHITE, 0.5, z, 1)
	s.Rotation = -30
	return s
end

local builders = {}

-- Atoms: glowing nucleus with electrons racing round tilted orbits.
function builders.atom(root, tier, color)
	local core = dot(root, 0.5, 0.5, 0.64, color, 0, 3)
	shade(core, 45)
	outline(core, color:Lerp(WHITE, 0.6), 2)
	shine(core, 1)

	local orbits = tier <= 2 and 1 or tier <= 4 and 2 or 3
	local electrons = {}
	for k = 1, orbits do
		local tilt = (k - 1) * math.pi / orbits + 0.4
		local trail = {}
		for j = 1, 4 do
			trail[j] = dot(root, 0.5, 0.5, 0.23 - 0.042 * j, color:Lerp(WHITE, 0.75), (j - 1) * 0.22, 5)
		end
		electrons[k] = { tilt = tilt, trail = trail, speed = 2.2 + 0.5 * k + 0.15 * tier, offset = k * 2.1 }
	end

	return function(t)
		for _, e in electrons do
			local cosT, sinT = math.cos(e.tilt), math.sin(e.tilt)
			for j, d in e.trail do
				local a = t * e.speed + e.offset - (j - 1) * 0.24
				local ex, ey = math.cos(a) * 0.68, math.sin(a) * 0.24
				d.Position = UDim2.fromScale(0.5 + ex * cosT - ey * sinT, 0.5 + ex * sinT + ey * cosT)
			end
		end
	end
end

-- Molecules: a central atom with bonded neighbours, slowly tumbling.
function builders.molecule(root, tier, color, satellites)
	local n = satellites or 2
	local parts = {}
	for k = 1, n do
		local bond = frame(root, 0.5, 0.5, 0.42, 0.1, color:Lerp(WHITE, 0.55), 0.1, 1, 1)
		local atom = dot(root, 0.5, 0.5, n > 3 and 0.3 or 0.36, color:Lerp(WHITE, 0.35), 0, 2)
		shade(atom, 45)
		outline(atom, color:Lerp(WHITE, 0.7), 1)
		parts[k] = { bond = bond, atom = atom, angle = (k - 1) * math.pi * 2 / n }
	end
	local core = dot(root, 0.5, 0.5, 0.62, color, 0, 3)
	shade(core, 45)
	outline(core, color:Lerp(WHITE, 0.6), 2)
	shine(core, 1)

	return function(t)
		for _, p in parts do
			local a = p.angle + t * 0.8
			local r = 0.47 + math.sin(t * 2.5 + p.angle * 3) * 0.03
			local cx, cy = math.cos(a), math.sin(a)
			p.atom.Position = UDim2.fromScale(0.5 + cx * r, 0.5 + cy * r)
			p.bond.Position = UDim2.fromScale(0.5 + cx * r * 0.5, 0.5 + cy * r * 0.5)
			p.bond.Rotation = math.deg(a)
		end
	end
end

-- Crystals: faceted gems with twinkling glints.
function builders.crystal(root, tier, color)
	local back
	if tier >= 3 then
		back = frame(root, 0.5, 0.5, 0.74, 0.74, color:Lerp(BLACK, 0.3), 0, 1, 0.1)
		outline(back, color:Lerp(WHITE, 0.4), 1.5)
	end
	local gem = frame(root, 0.5, 0.5, 0.76, 0.76, color, 0, 2, 0.12)
	gem.Rotation = 45
	shade(gem, 0)
	outline(gem, color:Lerp(WHITE, 0.7), 2)
	local facet = frame(gem, 0.5, 0.5, 0.56, 0.56, color:Lerp(WHITE, 0.3), 0.15, 1, 0.08)
	shade(facet, 180)
	outline(facet, WHITE, 1, 0.4)

	local glints = {}
	local count = tier >= 5 and 3 or tier >= 2 and 2 or 1
	local spots = { { 0.24, 0.24 }, { 0.78, 0.66 }, { 0.68, 0.16 } }
	for k = 1, count do
		local holder = frame(root, spots[k][1], spots[k][2], 0.3, 0.3, WHITE, 1, 4)
		frame(holder, 0.5, 0.5, 1, 0.12, WHITE, 0, 1, 1)
		frame(holder, 0.5, 0.5, 0.12, 1, WHITE, 0, 1, 1)
		glints[k] = holder
	end

	return function(t)
		if back and tier >= 6 then back.Rotation = (t * 40) % 360 end
		for k, g in glints do
			local pulse = math.max(0, math.sin(t * 2.4 + k * 2.2))
			g.Size = UDim2.fromScale(0.36 * pulse, 0.36 * pulse)
		end
	end
end

-- Asteroids: lumpy cratered rock with orbiting debris.
function builders.asteroid(root, tier, color)
	local rng = Random.new(tier * 31)
	for k = 1, 6 do
		local a = k * math.pi / 3 + rng:NextNumber(-0.3, 0.3)
		local lump = dot(root, 0.5 + math.cos(a) * 0.27, 0.5 + math.sin(a) * 0.27, rng:NextNumber(0.34, 0.5), color:Lerp(BLACK, 0.18), 0, 1)
		shade(lump, 45)
	end
	local body = dot(root, 0.5, 0.5, 0.78, color, 0, 2)
	shade(body, 45, Color3.fromRGB(80, 70, 75))
	for _ = 1, 4 do
		local crater = dot(body, rng:NextNumber(0.2, 0.8), rng:NextNumber(0.2, 0.8), rng:NextNumber(0.12, 0.26), color:Lerp(BLACK, 0.45), 0.2, 1)
		outline(crater, color:Lerp(WHITE, 0.3), 1, 0.5)
	end

	local debris = {}
	for k = 1, math.clamp(tier - 2, 0, 4) do
		debris[k] = frame(root, 0.5, 0.5, 0.12, 0.12, color:Lerp(WHITE, 0.25), 0, 3, 0.3)
	end

	return function(t)
		for k, d in debris do
			local a = t * (0.9 + k * 0.17) + k * 1.7
			d.Position = UDim2.fromScale(0.5 + math.cos(a) * 0.66, 0.5 + math.sin(a) * 0.3)
			d.Rotation = (t * 90 * k) % 360
		end
	end
end

-- Moons: cratered sphere with a shadowed side and a halo.
function builders.moon(root, tier, color)
	local halo
	if tier >= 4 then
		halo = dot(root, 0.5, 0.5, 1.18, color, 1, 1)
		outline(halo, color:Lerp(WHITE, 0.5), 2, 0.4)
	end
	local body = dot(root, 0.5, 0.5, 0.88, color, 0, 2)
	shade(body, 20, Color3.fromRGB(45, 50, 80))
	outline(body, color:Lerp(WHITE, 0.6), 1.5)
	local rng = Random.new(tier * 17)
	for _ = 1, 3 + math.floor(tier / 2) do
		local crater = dot(body, rng:NextNumber(0.2, 0.8), rng:NextNumber(0.2, 0.8), rng:NextNumber(0.16, 0.3), color:Lerp(BLACK, 0.55), 0.1, 1)
		outline(crater, color:Lerp(WHITE, 0.6), 1, 0.45)
	end

	return function(t)
		if halo then
			local s = 1.18 + math.sin(t * 2) * 0.07
			halo.Size = UDim2.fromScale(s, s)
		end
	end
end

-- Planets: banded worlds with rings and a little moon.
function builders.planet(root, tier, color)
	local body = dot(root, 0.5, 0.5, 0.86, WHITE, 0, 2)
	local light, dark = color:Lerp(WHITE, 0.35), color:Lerp(BLACK, 0.35)
	local keys = { ColorSequenceKeypoint.new(0, light) }
	local bands = 3 + (tier % 3)
	for k = 1, bands do
		table.insert(keys, ColorSequenceKeypoint.new(k / (bands + 1), k % 2 == 0 and light or (k % 3 == 0 and dark or color)))
	end
	table.insert(keys, ColorSequenceKeypoint.new(1, dark))
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(keys)
	g.Rotation = 72
	g.Parent = body
	outline(body, light, 1.5)
	shine(body, 1)

	if tier >= 4 then
		-- the ring is drawn twice: the whole ellipse behind the planet, and only its lower half in front,
		-- so it reads as wrapping around the planet instead of sitting on top of it
		local thick = tier >= 6 and 3 or 2
		local ringColor = color:Lerp(WHITE, 0.55)
		local back = frame(root, 0.5, 0.52, 1.5, 0.36, color, 1, 1, 1)
		back.Rotation = -18
		outline(back, ringColor:Lerp(BLACK, 0.3), thick, 0.25)
		local front = frame(root, 0.5, 0.52, 1.5, 0.36, color, 1, 3, 1)
		front.Rotation = -18
		local frontStroke = outline(front, ringColor, thick, 0.1)
		local cut = Instance.new("UIGradient")
		cut.Rotation = 90
		cut.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.499, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 0),
		})
		cut.Parent = frontStroke
	end
	local moon = tier >= 2 and dot(root, 0.5, 0.5, 0.18, Color3.fromRGB(215, 220, 235), 0, 4) or nil
	if moon then shade(moon, 45) end

	return function(t)
		if moon then
			local a = t * 1.4 + tier
			moon.Position = UDim2.fromScale(0.5 + math.cos(a) * 0.68, 0.5 + math.sin(a) * 0.34)
			moon.ZIndex = math.sin(a) > 0 and 4 or 1
		end
	end
end

function OrbArt.build(parent, art, tier, color, satellites)
	local root = Instance.new("Frame")
	root.Name = "Art"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.ZIndex = 2
	root.Parent = parent

	-- soft aura, stronger and pulsing for high tiers
	local inner = dot(root, 0.5, 0.5, 1.3, color, 0.84, 0)
	local outer = dot(root, 0.5, 0.5, 1.65, color, 0.93, 0)

	local animate = (builders[art] or builders.atom)(root, tier, color, satellites)

	return function(t)
		if tier >= 4 then
			local p = math.sin(t * (2 + tier * 0.3)) * 0.08
			inner.Size = UDim2.fromScale(1.34 + p, 1.34 + p)
			outer.Size = UDim2.fromScale(1.75 + p * 2, 1.75 + p * 2)
		end
		animate(t)
	end
end

return OrbArt
