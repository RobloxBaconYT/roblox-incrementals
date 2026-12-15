-- Effects: client-only fusion VFX, banners, screen shake and sound.
-- Effects.new(pane, overlay, shaker) where `pane` is the fusion field, `overlay` a
-- full-screen frame for big moments, and `shaker` the frame that shakes.

local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local WHITE = Color3.new(1, 1, 1)
local MAX_LIVE = 260 -- particle budget so auto-fusing never lags

local Effects = {}
Effects.__index = Effects

local function tween(inst, time, props, style, dir, delayTime)
	local info = TweenInfo.new(time, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out, 0, false, delayTime or 0)
	local t = TweenService:Create(inst, info, props)
	t:Play()
	return t
end

local function round(inst)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = inst
end

local function stroke(inst, color, thickness, transparency)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.Parent = inst
	return s
end

function Effects.new(pane, overlay, shaker)
	local self = setmetatable({
		pane = pane, overlay = overlay, shaker = shaker,
		live = 0, muted = false, lastSound = {}, players = {},
		bannerToken = 0, shakeEnd = 0, shakePower = 0,
		particles = {}, combo = 0, comboAt = 0,
	}, Effects)

	local output = Instance.new("AudioDeviceOutput")
	output.Parent = SoundService
	for name, file in { fuse = "electronicpingshort.wav", pop = "clickfast.wav", boom = "bass.wav", buy = "switch.wav", whoosh = "swoosh.wav" } do
		local player = Instance.new("AudioPlayer")
		player.Name = "Fx_" .. name
		player.Asset = "rbxasset://sounds/" .. file
		player.Parent = SoundService
		local wire = Instance.new("Wire")
		wire.SourceInstance = player
		wire.TargetInstance = output
		wire.Parent = player
		self.players[name] = player
	end

	local home = shaker.Position
	RunService.RenderStepped:Connect(function(dt)
		local left = self.shakeEnd - os.clock()
		if left > 0 then
			local p = self.shakePower * math.min(1, left * 3)
			shaker.Position = home + UDim2.fromOffset((math.random() - 0.5) * p, (math.random() - 0.5) * p)
		elseif self.shakePower > 0 then
			self.shakePower = 0
			shaker.Position = home
		end

		-- ballistic sparks: velocity, drag and gravity, shrinking and fading out
		local parts = self.particles
		for i = #parts, 1, -1 do
			local p = parts[i]
			p.age += dt
			if p.age >= p.life then
				p.frame:Destroy()
				self.live -= 1
				parts[i] = parts[#parts]
				parts[#parts] = nil
			else
				local damp = 1 - math.min(1, p.drag * dt)
				p.vx *= damp
				p.vy = p.vy * damp + p.gravity * dt
				p.px += p.vx * dt
				p.py += p.vy * dt
				local k = p.age / p.life
				local s = p.size * (1 - k * 0.7)
				p.frame.Position = UDim2.new(p.x, p.px, p.y, p.py)
				p.frame.Size = UDim2.fromOffset(s, s)
				p.frame.BackgroundTransparency = k > 0.5 and (k - 0.5) * 2 or 0
			end
		end
	end)
	return self
end

function Effects:sound(name, speed, volume)
	if self.muted then return end
	local now = os.clock()
	if now - (self.lastSound[name] or 0) < 0.06 then return end
	self.lastSound[name] = now
	local player = self.players[name]
	player.PlaybackSpeed = speed or 1
	player.Volume = volume or 0.4
	player.TimePosition = 0
	player:Play()
end

function Effects:shake(power, duration)
	self.shakePower = math.max(self.shakePower, power)
	self.shakeEnd = math.max(self.shakeEnd, os.clock() + duration)
end

-- A budgeted, self-destroying piece of the effect.
function Effects:bit(life, parent, props)
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.BorderSizePixel = 0
	for k, v in props do
		f[k] = v
	end
	f.Parent = parent
	self.live += 1
	task.delay(life, function()
		self.live -= 1
		f:Destroy()
	end)
	return f
end

function Effects:ring(parent, pos, from, to, color, thickness, time, delayTime)
	local r = self:bit(time + (delayTime or 0) + 0.05, parent, { Position = pos, Size = UDim2.fromOffset(from, from), BackgroundTransparency = 1, ZIndex = 20 })
	round(r)
	local s = stroke(r, color, thickness)
	tween(r, time, { Size = UDim2.fromOffset(to, to) }, nil, nil, delayTime)
	tween(s, time, { Transparency = 1, Thickness = 0.5 }, nil, nil, delayTime)
end

-- Light streaks flying outwards from (x, y) in parent scale coordinates.
function Effects:rays(parent, x, y, count, reach, length, width, color, time)
	for k = 1, count do
		if self.live >= MAX_LIVE then return end
		local a = (k / count) * math.pi * 2 + math.random() * 0.4
		local cx, cy = math.cos(a), math.sin(a)
		local far = reach * (0.75 + math.random() * 0.5)
		local ray = self:bit(time + 0.05, parent, {
			Position = UDim2.new(x, cx * far * 0.25, y, cy * far * 0.25),
			Size = UDim2.fromOffset(length, width), Rotation = math.deg(a),
			BackgroundColor3 = color, ZIndex = 21,
		})
		round(ray)
		tween(ray, time, { Position = UDim2.new(x, cx * far, y, cy * far), Size = UDim2.fromOffset(2, width * 0.5), BackgroundTransparency = 1 })
	end
end

-- Matter being sucked into the fusion point.
function Effects:implode(x, y, d, color)
	for k = 1, 8 do
		if self.live >= MAX_LIVE then return end
		local a = (k / 8) * math.pi * 2
		local spark = self:bit(0.2, self.pane, {
			Position = UDim2.new(x, math.cos(a) * d * 1.5, y, math.sin(a) * d * 1.5),
			Size = UDim2.fromOffset(d * 0.2, d * 0.2), BackgroundColor3 = color, ZIndex = 22,
		})
		round(spark)
		tween(spark, 0.16, { Position = UDim2.new(x, math.cos(a + 1.3) * 3, y, math.sin(a + 1.3) * 3), Size = UDim2.fromOffset(3, 3) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end
end

-- A burst of sparks flying out of (x, y) with real arcs. Counts against the particle budget.
function Effects:sparks(x, y, count, speed, size, color, life, gravity)
	local parts = self.particles
	for _ = 1, count do
		if self.live >= MAX_LIVE then return end
		local a = math.random() * math.pi * 2
		local v = speed * (0.35 + math.random() * 0.65)
		local sz = size * (0.6 + math.random() * 0.8)
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.BorderSizePixel = 0
		f.BackgroundColor3 = math.random() < 0.35 and WHITE or color
		f.ZIndex = 24
		f.Position = UDim2.fromScale(x, y)
		f.Size = UDim2.fromOffset(sz, sz)
		round(f)
		f.Parent = self.pane
		self.live += 1
		table.insert(parts, {
			frame = f, x = x, y = y, px = 0, py = 0,
			vx = math.cos(a) * v, vy = math.sin(a) * v - speed * 0.2,
			age = 0, life = life * (0.7 + math.random() * 0.6), size = sz,
			gravity = gravity or 260, drag = 2.2,
		})
	end
end

function Effects:popText(x, y, dy, text, color, size, life)
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	local jx = math.random(-14, 14) -- stops stacked numbers landing exactly on top of each other
	label.Position = UDim2.new(x, jx, y, dy)
	label.Rotation = math.random(-7, 7)
	label.Size = UDim2.fromOffset(320, size + 6)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextSize = math.floor(size * 0.4)
	label.TextColor3 = color
	label.Text = text
	label.ZIndex = 30
	local s = stroke(label, Color3.new(0, 0, 0), 2, 0.25)
	label.Parent = self.pane
	life = life or 0.9
	tween(label, 0.18, { TextSize = size }, Enum.EasingStyle.Back)
	tween(label, life, { Position = UDim2.new(x, jx, y, dy - 55) })
	tween(label, 0.3, { Rotation = 0 }, Enum.EasingStyle.Back)
	tween(label, life * 0.4, { TextTransparency = 1 }, nil, nil, life * 0.6)
	tween(s, life * 0.4, { Transparency = 1 }, nil, nil, life * 0.6)
	task.delay(life + 0.05, function() label:Destroy() end)
end

-- One fusion. info = { tier, reward text, bonus, discovered name, auto }
function Effects:fusion(x, y, d, color, info)
	local bright = color:Lerp(WHITE, 0.5)
	local tier = info.tier
	local pos = UDim2.fromScale(x, y)
	if not info.auto then self:implode(x, y, d, bright) end

	-- quick back-to-back manual fusions build a combo (visual only)
	if not info.auto then
		local now = os.clock()
		self.combo = (now - self.comboAt < 1.4) and self.combo + 1 or 1
		self.comboAt = now
	end
	local combo = self.combo

	task.delay(info.auto and 0 or 0.13, function()
		if self.live < MAX_LIVE then
			local core = self:bit(0.3, self.pane, { Position = pos, Size = UDim2.fromOffset(d * 0.6, d * 0.6), BackgroundColor3 = WHITE, ZIndex = 23 })
			round(core)
			tween(core, 0.28, { Size = UDim2.fromOffset(d * (1.7 + tier * 0.15), d * (1.7 + tier * 0.15)), BackgroundTransparency = 1, BackgroundColor3 = color })
			self:ring(self.pane, pos, d * 0.4, d * (1.9 + tier * 0.25), bright, 3 + tier * 0.6, 0.45)
			-- soft colour bloom behind the burst
			local glow = self:bit(0.42, self.pane, { Position = pos, Size = UDim2.fromOffset(d, d), BackgroundColor3 = color, BackgroundTransparency = 0.55, ZIndex = 19 })
			round(glow)
			local gs = d * (2.6 + tier * 0.25)
			tween(glow, 0.4, { Size = UDim2.fromOffset(gs, gs), BackgroundTransparency = 1 })
		end
		if tier >= 3 then self:ring(self.pane, pos, d * 0.4, d * (2.8 + tier * 0.3), color, 3, 0.6, 0.08) end
		if tier >= 6 then self:ring(self.pane, pos, d * 0.6, d * (3.6 + tier * 0.25), WHITE, 2, 0.75, 0.16) end -- echo ring for big fusions
		self:sparks(x, y, info.auto and 5 or (8 + tier * 2), 170 + tier * 28, 5 + tier * 0.5, bright, 0.7, 280)
		self:rays(self.pane, x, y, info.auto and 6 or 7 + tier * 2, d * (1.1 + tier * 0.2), d * 0.55, 3 + math.floor(tier / 3), bright, 0.45 + tier * 0.03)
		self:popText(x, y, -d * 0.7, info.reward, bright, 18 + tier * 2)
		if info.bonus then self:popText(x, y, d * 0.8, "TIER SKIP!", Color3.fromRGB(255, 220, 90), 24, 1.1) end
		if info.discovered then
			self:popText(x, y, -d * 0.7 - 36, "NEW: " .. info.discovered, WHITE, 28, 1.6)
			self:ring(self.pane, pos, d, d * 6, WHITE, 5, 0.8)
		end
		if combo >= 3 and not info.auto then
			local hot = Color3.fromRGB(255, 170, 70):Lerp(WHITE, math.min(combo / 20, 0.6))
			self:popText(x, y, d * 0.8 + (info.bonus and 30 or 0), ("COMBO x%d"):format(combo), hot, 20 + math.min(combo, 10), 0.8)
		end
		-- pitch climbs with the combo
		local pitch = math.min(2, 0.7 + tier * 0.14 + (info.auto and 0 or math.min(combo - 1, 8) * 0.035))
		self:sound("fuse", pitch, info.auto and 0.12 or 0.4)
		if not info.auto and tier >= 4 then self:shake(tier * 1.6, 0.18) end
	end)
end

-- Auto Fuser: a ghost of the absorbed unit streaks into its partner, leaving a fading trail.
function Effects:streak(x0, y0, x1, y1, d, color)
	if self.live >= MAX_LIVE then return end
	local bright = color:Lerp(WHITE, 0.4)
	local ghost = self:bit(0.22, self.pane, { Position = UDim2.fromScale(x0, y0), Size = UDim2.fromOffset(d * 0.7, d * 0.7), BackgroundColor3 = bright, BackgroundTransparency = 0.25, ZIndex = 22 })
	round(ghost)
	tween(ghost, 0.16, { Position = UDim2.fromScale(x1, y1), Size = UDim2.fromOffset(d * 0.25, d * 0.25), BackgroundTransparency = 0.7 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	for k = 1, 4 do
		if self.live >= MAX_LIVE then return end
		local f = k / 5
		local dot = self:bit(0.5, self.pane, { Position = UDim2.fromScale(x0 + (x1 - x0) * f, y0 + (y1 - y0) * f), Size = UDim2.fromOffset(d * 0.3, d * 0.3), BackgroundColor3 = bright, BackgroundTransparency = 0.4, ZIndex = 21 })
		round(dot)
		tween(dot, 0.28, { Size = UDim2.fromOffset(2, 2), BackgroundTransparency = 1 }, nil, nil, 0.03 * k)
	end
end

-- A new unit appearing: a small ripple and a few sparks.
function Effects:spawnPop(x, y, d, color)
	if self.live >= MAX_LIVE - 20 then return end
	local bright = color:Lerp(WHITE, 0.4)
	self:ring(self.pane, UDim2.fromScale(x, y), d * 0.3, d * 1.5, bright, 2, 0.35)
	self:sparks(x, y, 4, 70, 3.5, bright, 0.45, 60)
end

-- Faint afterimage behind a dragged orb. `parent` is the drag layer; px, py are offsets.
function Effects:trail(parent, px, py, d, color)
	if self.live >= MAX_LIVE then return end
	local f = self:bit(0.3, parent, { Position = UDim2.fromOffset(px, py), Size = UDim2.fromOffset(d * 0.55, d * 0.55), BackgroundColor3 = color, BackgroundTransparency = 0.65, ZIndex = 1 })
	round(f)
	tween(f, 0.25, { Size = UDim2.fromOffset(d * 0.15, d * 0.15), BackgroundTransparency = 1 })
end

function Effects:flash(color, transparency, time)
	local f = self:bit((time or 0.5) + 0.05, self.overlay, { AnchorPoint = Vector2.zero, Size = UDim2.fromScale(1, 1), BackgroundColor3 = color, BackgroundTransparency = transparency, ZIndex = 140 })
	tween(f, time or 0.5, { BackgroundTransparency = 1 })
end

function Effects:banner(title, subtitle, color)
	self.bannerToken += 1
	local token = self.bannerToken
	local old = self.overlay:FindFirstChild("Banner")
	if old then old:Destroy() end

	local holder = Instance.new("CanvasGroup")
	holder.Name = "Banner"
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.42)
	holder.Size = UDim2.fromScale(1, 0)
	holder.BackgroundColor3 = Color3.fromRGB(5, 7, 16)
	holder.BackgroundTransparency = 0.25
	holder.BorderSizePixel = 0
	holder.ZIndex = 150
	for i, spec in { { title, 0.06, 0.56, color, Enum.Font.GothamBlack }, { subtitle, 0.64, 0.28, WHITE, Enum.Font.GothamBold } } do
		local label = Instance.new("TextLabel")
		label.Name = "Line" .. i
		label.Position = UDim2.fromScale(0.05, spec[2])
		label.Size = UDim2.fromScale(0.9, spec[3])
		label.BackgroundTransparency = 1
		label.Text = spec[1]
		label.TextColor3 = spec[4]
		label.Font = spec[5]
		label.TextScaled = true
		stroke(label, Color3.new(0, 0, 0), 2, 0.3)
		label.Parent = holder
	end
	-- accent lines on the top and bottom edge
	for _, edge in { 0, 1 } do
		local line = Instance.new("Frame")
		line.AnchorPoint = Vector2.new(0.5, edge)
		line.Position = UDim2.fromScale(0.5, edge)
		line.Size = UDim2.new(1, 0, 0, 3)
		line.BackgroundColor3 = color
		line.BorderSizePixel = 0
		line.ZIndex = 151
		line.Parent = holder
	end
	-- light sweep across the banner (the CanvasGroup clips it)
	local sweep = Instance.new("Frame")
	sweep.AnchorPoint = Vector2.new(0.5, 0.5)
	sweep.Position = UDim2.fromScale(-0.15, 0.5)
	sweep.Size = UDim2.fromScale(0.1, 2.5)
	sweep.Rotation = 20
	sweep.BackgroundColor3 = WHITE
	sweep.BackgroundTransparency = 0.8
	sweep.BorderSizePixel = 0
	sweep.ZIndex = 152
	sweep.Parent = holder
	tween(sweep, 0.8, { Position = UDim2.fromScale(1.15, 0.5) }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, 0.25)
	holder.Parent = self.overlay
	tween(holder, 0.3, { Size = UDim2.fromScale(1, 0.17) }, Enum.EasingStyle.Back)
	task.delay(2.1, function()
		if token ~= self.bannerToken then return end
		tween(holder, 0.45, { GroupTransparency = 1 })
		task.delay(0.5, function() holder:Destroy() end)
	end)
end

-- Completing a top unit: the big one.
function Effects:supernova(x, y, d, color, light) -- light = toned down (Auto Fuser)
	local bright = color:Lerp(WHITE, 0.5)
	local pos = UDim2.fromScale(x, y)
	self:implode(x, y, d * 2, bright)
	task.delay(0.16, function()
		if not light then self:flash(bright, 0.35, 0.6) end
		for k = 0, 3 do
			self:ring(self.pane, pos, d * 0.3, d * (5 + k * 2), k % 2 == 0 and WHITE or color, 9 - k, 0.7 + k * 0.1, k * 0.09)
		end
		self:rays(self.pane, x, y, 28, d * 4.5, d * 1.4, 6, bright, 0.8)
		self:rays(self.pane, x, y, 18, d * 2.6, d * 0.7, 9, WHITE, 0.55)
		self:sparks(x, y, 36, 430, 8, bright, 1.1, 300)
		self:sparks(x, y, 18, 260, 6, WHITE, 0.9, 200)
		if not light then self:shake(20, 0.5) end
		self:sound("boom", 0.9, light and 0.3 or 0.7)
	end)
end

function Effects:clear()
	local old = self.overlay:FindFirstChild("Banner")
	if old then old:Destroy() end
	for i = #self.particles, 1, -1 do
		self.particles[i].frame:Destroy()
		self.live -= 1
		self.particles[i] = nil
	end
	self.combo = 0
end

return Effects
