-- OrbField: the orbs on the fusion pane: create, sync with the server, drift, drag and merge.
-- Call: require(OrbField)(ctx) -> { render(silent), tick(t, dt), clear(), buildArt(parent, tier), diameter(tier) }
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local OrbArt = require(script.Parent:WaitForChild("OrbArt"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local make, corner, stroke, tween, hoverable = Theme.make, Theme.corner, Theme.stroke, Theme.tween, Theme.hoverable
local FONT, FONT_BLACK, FONT_REG, WHITE = Theme.FONT, Theme.FONT_BLACK, Theme.FONT_REG, Theme.WHITE
local BG, PANEL, CARD, EDGE, MUTED = Theme.BG, Theme.PANEL, Theme.CARD, Theme.EDGE, Theme.MUTED
local GOOD, BAD, MAXED, CAT_COLORS = Theme.GOOD, Theme.BAD, Theme.MAXED, Theme.CAT_COLORS

return function(ctx)
	local state, ui, fx, ActionEvent = ctx.state, ctx.ui, ctx.fx, ctx.action
	local pane, paneScale, dragLayer, infoLabel = ui.pane, ui.paneScale, ui.dragLayer, ui.infoLabel
	local orbsById = {} -- [id] = orb object
	local removedUntil = {} -- [id] = time; ignore server echoes of orbs we just consumed
	local drag = nil
	local hoverId = nil

	local function orbDiameter(tier)
		return pane.AbsoluteSize.Y / paneScale.Scale * 0.165 * (0.62 + 0.07 * tier)
	end

	local function buildArt(parent, tier)
		local cfg = Config.Stages[state.viewStage]
		return OrbArt.build(parent, cfg.art, tier, Config.tierColor(state.viewStage, tier), cfg.bonds and cfg.bonds[tier])
	end

	local function styleOrb(o)
		local old = o.frame:FindFirstChild("Art")
		if old then old:Destroy() end
		o.animate = buildArt(o.frame, o.tier)
		o.frame.ZIndex = 2 + o.tier
		o.label.Text = Config.Stages[state.viewStage].units[o.tier].short
	end

	local beginDrag
	local updateInfo

	local function createOrb(so, silent)
		local frame = make("Frame", { Name = "Orb", AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, Position = UDim2.fromScale(so.x, so.y) }, pane)
		local halo = make("Frame", { Name = "Highlight", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1.35, 1.35), BackgroundTransparency = 1, ZIndex = 7 }, frame)
		corner(halo, 1)
		local highlight = stroke(halo, WHITE, 4, 1)
		local label = make("TextLabel", { Name = "Label", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = FONT_BLACK, TextScaled = true, TextColor3 = WHITE, ZIndex = 8 }, frame)
		make("UITextSizeConstraint", { MaxTextSize = 24, MinTextSize = 6 }, label)
		make("UIPadding", { PaddingTop = UDim.new(0.3, 0), PaddingBottom = UDim.new(0.3, 0), PaddingLeft = UDim.new(0.18, 0), PaddingRight = UDim.new(0.18, 0) }, label)
		local ls = stroke(label, Color3.new(0, 0, 0), 1.5, 0.3)
		ls.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
		local hit = make("TextButton", { Name = "Hit", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1.35, 1.35), BackgroundTransparency = 1, Text = "", ZIndex = 10 }, frame) -- a bit bigger than the orb so small touch screens are easier to grab

		local o = {
			id = so.id, tier = so.t, frame = frame, label = label, highlight = highlight,
			cx = so.x, cy = so.y, tx = so.x, ty = so.y, phase = math.random() * 6.28, lockUntil = 0,
		}
		orbsById[so.id] = o
		styleOrb(o)

		local d = orbDiameter(o.tier)
		if silent then
			frame.Size = UDim2.fromOffset(d, d)
		else
			frame.Size = UDim2.fromOffset(0, 0)
			tween(frame, 0.35, { Size = UDim2.fromOffset(d, d) }, Enum.EasingStyle.Back)
			fx:spawnPop(so.x, so.y, d, Config.tierColor(state.viewStage, o.tier))
		end

		hit.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				beginDrag(o, input)
			end
		end)
		hit.MouseEnter:Connect(function()
			hoverId = o.id
			updateInfo()
		end)
		hit.MouseLeave:Connect(function()
			if hoverId == o.id then hoverId = nil end
			updateInfo()
		end)
		return o
	end

	function updateInfo()
		local id = drag and drag.o.id or hoverId
		local o = id and orbsById[id]
		if o then
			local cfg = Config.Stages[state.viewStage]
			local nextUnit = cfg.units[o.tier + 1]
			infoLabel.Text = ("%s  (tier %d)   -   fuse two to make %s"):format(cfg.units[o.tier].name, o.tier, nextUnit and nextUnit.name or "the top unit")
			infoLabel.TextColor3 = Config.tierColor(state.viewStage, o.tier):Lerp(WHITE, 0.4)
		else
			infoLabel.Text = "Drag an orb onto a matching one to fuse them"
			infoLabel.TextColor3 = MUTED
		end
	end

	local function destroyOrb(id)
		local o = orbsById[id]
		if not o then return end
		if drag and drag.o == o then
			if drag.cand and drag.cand.frame.Parent then drag.cand.highlight.Transparency = 1 end
			drag = nil
		end
		if hoverId == id then hoverId = nil end
		orbsById[id] = nil
		o.frame:Destroy()
	end

	local function renderOrbs(silent)
		local st = state.data.stages[state.viewStage]
		local seen = {}
		local now = os.clock()
		for _, so in st.orbs do
			seen[so.id] = true
			local o = orbsById[so.id]
			if not o then
				if not (removedUntil[so.id] and removedUntil[so.id] > now) then
					createOrb(so, silent)
				end
			else
				if o.tier ~= so.t then
					o.tier = so.t
					styleOrb(o)
					if not (drag and drag.o == o) then
						local d = orbDiameter(o.tier)
						o.frame.Size = UDim2.fromOffset(d * 1.7, d * 1.7)
						tween(o.frame, 0.45, { Size = UDim2.fromOffset(d, d) }, Enum.EasingStyle.Elastic)
					else
						local d = orbDiameter(o.tier) * 1.12 -- a held orb keeps its lifted size at the new tier
						o.frame.Size = UDim2.fromOffset(d, d)
					end
				end
				if not (drag and drag.o == o) and now >= o.lockUntil then
					o.tx, o.ty = so.x, so.y
				end
			end
		end
		for id in orbsById do
			if not seen[id] then destroyOrb(id) end
		end
		updateInfo()
	end

	local function resizeOrbs()
		for _, o in orbsById do
			if not (drag and drag.o == o) then
				local d = orbDiameter(o.tier)
				o.frame.Size = UDim2.fromOffset(d, d)
			end
		end
	end
	pane:GetPropertyChangedSignal("AbsoluteSize"):Connect(resizeOrbs)

	-- per frame: drift and ease orbs toward their server position
	local function tick(t, dt)
		-- the server only protects a held orb from the Auto Fuser for a few seconds, so keep renewing it
		if drag and os.clock() - drag.grabbed > 4 then
			drag.grabbed = os.clock()
			ActionEvent:FireServer("grab", state.viewStage, drag.o.id)
		end
		local k = math.min(1, dt * 8)
		-- the unit we're about to fuse with pulses so the target is obvious
		if drag and drag.cand and drag.cand.frame.Parent then
			drag.cand.highlight.Thickness = 4 + math.sin(t * 12) * 1.5
		end
		for _, o in orbsById do
			o.animate(t + o.phase)
			if not (drag and drag.o == o) then
				o.cx += (o.tx - o.cx) * k
				o.cy += (o.ty - o.cy) * k
				o.frame.Position = UDim2.new(o.cx, math.sin(t * 0.9 + o.phase) * 3, o.cy, math.cos(t * 0.7 + o.phase * 1.3) * 3)
			end
		end
	end

	local function absCenter(o)
		return o.frame.AbsolutePosition + o.frame.AbsoluteSize / 2
	end

	local function setCandidate(c)
		if drag.cand == c then return end
		if drag.cand and drag.cand.frame.Parent then
			drag.cand.highlight.Transparency = 1
		end
		drag.cand = c
		if c then
			c.highlight.Transparency = 0
			fx:sound("pop", 1.6, 0.2)
		end
	end

	function beginDrag(o, input)
		if drag or not state.data then return end
		local size = o.frame.AbsoluteSize
		local center = o.frame.AbsolutePosition + size / 2
		local p = Vector2.new(input.Position.X, input.Position.Y)
		drag = { o = o, input = input, isTouch = input.UserInputType == Enum.UserInputType.Touch, offset = p - center, grabbed = os.clock() }
		o.frame.Parent = dragLayer
		o.frame.Size = UDim2.fromOffset(size.X * 1.12, size.Y * 1.12)
		o.frame.Position = UDim2.fromOffset(center.X - dragLayer.AbsolutePosition.X, center.Y - dragLayer.AbsolutePosition.Y)
		ActionEvent:FireServer("grab", state.viewStage, o.id) -- keeps the Auto Fuser off it
		fx:sound("pop", 1, 0.3)
		updateInfo()
	end

	UserInputService.InputChanged:Connect(function(input)
		if not drag then return end
		if not drag.o.frame.Parent then drag = nil return end
		if (drag.isTouch and input == drag.input) or (not drag.isTouch and input.UserInputType == Enum.UserInputType.MouseMovement) then
			local c = Vector2.new(input.Position.X, input.Position.Y) - drag.offset
			drag.o.frame.Position = UDim2.fromOffset(c.X - dragLayer.AbsolutePosition.X, c.Y - dragLayer.AbsolutePosition.Y)
			local stamp = os.clock()
			if stamp - (drag.lastTrail or 0) > 0.035 then
				drag.lastTrail = stamp
				fx:trail(dragLayer, c.X - dragLayer.AbsolutePosition.X, c.Y - dragLayer.AbsolutePosition.Y, drag.o.frame.AbsoluteSize.X, Config.tierColor(state.viewStage, drag.o.tier))
			end

			-- find a matching orb we're overlapping
			local best, bestDist
			local myR = drag.o.frame.AbsoluteSize.X / 2
			for _, other in orbsById do
				if other ~= drag.o and other.tier == drag.o.tier then
					local dist = (absCenter(other) - c).Magnitude
					if dist < (myR + other.frame.AbsoluteSize.X / 2) * 0.85 and (not bestDist or dist < bestDist) then
						best, bestDist = other, dist
					end
				end
			end
			setCandidate(best)
		end
	end)

	local function endDrag()
		local d = drag
		if not d then return end
		local o = d.o
		local cand = d.cand
		if cand then setCandidate(nil) end
		drag = nil
		if not o.frame.Parent then return end

		if cand and orbsById[cand.id] == cand and cand.tier == o.tier then
			-- merge: fly into the target, server confirms and spawns the effects
			local stage = state.viewStage
			ActionEvent:FireServer("merge", stage, o.id, cand.id)
			removedUntil[o.id] = os.clock() + 1.5
			orbsById[o.id] = nil
			local c = absCenter(cand) - dragLayer.AbsolutePosition
			local tw = tween(o.frame, 0.12, { Position = UDim2.fromOffset(c.X, c.Y), Size = UDim2.fromOffset(0, 0) })
			tw.Completed:Once(function()
				o.frame:Destroy()
			end)
			-- if the server refused the merge, bring the orb back
			task.delay(1.6, function()
				if state.data and state.viewStage == stage then renderOrbs() end
			end)
		else
			-- just move it
			local center = absCenter(o)
			local ps, pz = pane.AbsolutePosition, pane.AbsoluteSize
			local x = math.clamp((center.X - ps.X) / pz.X, 0.04, 0.96)
			local y = math.clamp((center.Y - ps.Y) / pz.Y, 0.06, 0.9)
			o.cx, o.cy, o.tx, o.ty = x, y, x, y
			o.lockUntil = os.clock() + 0.6
			o.frame.Parent = pane
			o.frame.Position = UDim2.fromScale(x, y)
			local dia = orbDiameter(o.tier)
			tween(o.frame, 0.12, { Size = UDim2.fromOffset(dia, dia) })
			ActionEvent:FireServer("move", state.viewStage, o.id, x, y)
		end
		updateInfo()
	end

	UserInputService.InputEnded:Connect(function(input)
		if not drag then return end
		local isEnd = (drag.isTouch and input == drag.input) or (not drag.isTouch and input.UserInputType == Enum.UserInputType.MouseButton1)
		if isEnd then endDrag() end
	end)
	-- releasing outside the window would otherwise leave an orb stuck to the cursor
	UserInputService.WindowFocusReleased:Connect(endDrag)

	-- drop every orb (used when switching stage; orb ids are only unique within a stage)
	local function clear()
		drag = nil
		hoverId = nil
		removedUntil = {}
		for id in orbsById do destroyOrb(id) end
	end

	return { render = renderOrbs, tick = tick, clear = clear, buildArt = buildArt, diameter = orbDiameter }
end
