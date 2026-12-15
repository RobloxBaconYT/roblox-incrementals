-- Backdrop: an animated scene per stage, drawn behind the UI.
-- Backdrop.new(parent) -> { set(art, color), update(t) }

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local Backdrop = {}

function Backdrop.new(parent)
	local root
	local updaters = {}

	local function frame(x, y, size, color, transparency, round)
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromScale(x, y)
		f.Size = UDim2.fromOffset(size, size)
		f.BackgroundColor3 = color
		f.BackgroundTransparency = transparency
		f.BorderSizePixel = 0
		if round then
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(round, 0)
			c.Parent = f
		end
		f.Parent = root
		return f
	end

	local function ring(x, y, size, color, transparency, thickness)
		local f = frame(x, y, size, color, 1, 1)
		local s = Instance.new("UIStroke")
		s.Color = color
		s.Thickness = thickness or 2
		s.Transparency = transparency
		s.Parent = f
		return f
	end

	-- particles that drift across the screen and wrap around
	local function drifters(count, rng, make, vx, vy, spin)
		for _ = 1, count do
			local f = make(rng)
			local x, y = rng:NextNumber(), rng:NextNumber()
			local speed = rng:NextNumber(0.5, 1.5)
			local phase = rng:NextNumber(0, 6.28)
			local turn = spin and rng:NextNumber(-spin, spin) or 0
			table.insert(updaters, function(t)
				local px = (x + t * vx * speed + math.sin(t * 0.4 + phase) * 0.02) % 1.1 - 0.05
				local py = (y + t * vy * speed + math.cos(t * 0.3 + phase) * 0.02) % 1.1 - 0.05
				f.Position = UDim2.fromScale(px, py)
				if turn ~= 0 then f.Rotation = (t * turn) % 360 end
			end)
		end
	end

	local scenes = {}

	function scenes.atom(color, rng)
		for k, spec in { { 0.14, 0.3, 190 }, { 0.86, 0.72, 260 } } do
			ring(spec[1], spec[2], spec[3], color, 0.82)
			ring(spec[1], spec[2], spec[3] * 1.55, color, 0.9)
			local e = frame(spec[1], spec[2], 12, color:Lerp(WHITE, 0.5), 0.2, 1)
			table.insert(updaters, function(t)
				local a = t * (0.9 + k * 0.3)
				e.Position = UDim2.new(spec[1], math.cos(a) * spec[3] * 0.5, spec[2], math.sin(a) * spec[3] * 0.5)
			end)
		end
		drifters(34, rng, function(r)
			return frame(0, 0, r:NextInteger(3, 9), color:Lerp(WHITE, 0.3), r:NextNumber(0.45, 0.8), 1)
		end, 0.012, -0.018)
	end

	function scenes.molecule(color, rng)
		drifters(30, rng, function(r)
			local size = r:NextInteger(12, 48)
			local bubble = ring(0, 0, size, color:Lerp(WHITE, 0.3), r:NextNumber(0.55, 0.8))
			local pip = Instance.new("Frame")
			pip.Position = UDim2.fromScale(0.2, 0.2)
			pip.Size = UDim2.fromScale(0.2, 0.2)
			pip.BackgroundColor3 = WHITE
			pip.BackgroundTransparency = 0.6
			pip.BorderSizePixel = 0
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(1, 0)
			c.Parent = pip
			pip.Parent = bubble
			return bubble
		end, 0.004, -0.035)
	end

	function scenes.crystal(color, rng)
		drifters(30, rng, function(r)
			local f = frame(0, 0, r:NextInteger(8, 34), color:Lerp(WHITE, r:NextNumber(0, 0.6)), r:NextNumber(0.6, 0.85), 0.12)
			f.Rotation = 45
			return f
		end, -0.006, 0.01)
		for _ = 1, 18 do
			local x, y, phase = rng:NextNumber(), rng:NextNumber(), rng:NextNumber(0, 6.28)
			local a = frame(x, y, 1, WHITE, 0.2, 1)
			local b = frame(x, y, 1, WHITE, 0.2, 1)
			table.insert(updaters, function(t)
				local s = math.max(0, math.sin(t * 1.7 + phase)) * 20
				a.Size = UDim2.fromOffset(s, 2)
				b.Size = UDim2.fromOffset(2, s)
			end)
		end
	end

	function scenes.asteroid(color, rng)
		drifters(36, rng, function(r)
			return frame(0, 0, r:NextInteger(6, 40), color:Lerp(BLACK, r:NextNumber(0.2, 0.55)), r:NextNumber(0.25, 0.65), 0.35)
		end, 0.035, 0.014, 45)
	end

	function scenes.moon(color, rng)
		frame(0.84, 0.2, 300, color, 0.55, 1)
		frame(0.805, 0.175, 270, Color3.fromRGB(8, 11, 22), 0.05, 1) -- shadow makes a crescent
		ring(0.84, 0.2, 380, color, 0.88)
		drifters(40, rng, function(r)
			return frame(0, 0, r:NextInteger(2, 6), WHITE, r:NextNumber(0.3, 0.75), 1)
		end, -0.008, 0.002)
	end

	function scenes.planet(color, rng)
		local sunColor = Color3.fromRGB(255, 205, 110)
		frame(0.5, 1.04, 280, sunColor, 0.45, 1)
		frame(0.5, 1.04, 420, sunColor, 0.85, 1)
		for k = 1, 5 do
			local radius = 150 + k * 95
			ring(0.5, 1.04, radius * 2, color, 0.85)
			local p = frame(0.5, 1.04, 12 + (k * 7) % 22, color:Lerp(WHITE, k * 0.14), 0.15, 1)
			local phase = rng:NextNumber(0, 6.28)
			table.insert(updaters, function(t)
				local a = phase + t * (0.5 / k)
				p.Position = UDim2.new(0.5, math.cos(a) * radius, 1.04, math.sin(a) * radius)
			end)
		end
	end

	local self = {}

	function self.set(art, color)
		if root then root:Destroy() end
		updaters = {}
		root = Instance.new("Frame")
		root.Name = "Scene"
		root.Size = UDim2.fromScale(1, 1)
		root.BackgroundTransparency = 1
		root.Parent = parent
		;(scenes[art] or scenes.atom)(color, Random.new(#art * 101))
	end

	function self.update(t)
		for _, u in updaters do
			u(t)
		end
	end

	return self
end

return Backdrop
