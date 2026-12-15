-- Shop: the upgrade cards and category buttons. Buying is decided by the server.
-- Call: require(Shop)(ctx) -> { build(), update() }
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local make, corner, stroke, tween, hoverable = Theme.make, Theme.corner, Theme.stroke, Theme.tween, Theme.hoverable
local FONT, FONT_BLACK, FONT_REG, WHITE = Theme.FONT, Theme.FONT_BLACK, Theme.FONT_REG, Theme.WHITE
local BG, PANEL, CARD, EDGE, MUTED = Theme.BG, Theme.PANEL, Theme.CARD, Theme.EDGE, Theme.MUTED
local GOOD, BAD, MAXED, CAT_COLORS = Theme.GOOD, Theme.BAD, Theme.MAXED, Theme.CAT_COLORS

return function(ctx)
	local state, ui, fx, ActionEvent = ctx.state, ctx.ui, ctx.fx, ctx.action
	local list, catButtons = ui.list, ui.catButtons
	local cards = {}
	local activeCat = "Upgrades"

	local function fmtStat(id, s, cfg)
		if id == "speed" then return ("%.2fs"):format(s.spawnInterval)
		elseif id == "value" then return ("x%.2f"):format(s.yield)
		elseif id == "tier" then return cfg.units[s.spawnTier].name
		elseif id == "autoFuse" then return s.autoInterval and ("%.1fs"):format(s.autoInterval) or "Off"
		elseif id == "dup" then return ("%d%%"):format(math.floor(s.dupChance * 100 + 0.5))
		elseif id == "cap" then return tostring(s.capacity)
		else return ("%d%%"):format(math.floor(s.catalyst * 100 + 0.5)) end
	end

	local function buildShop()
		for _, c in cards do c.frame:Destroy() end
		cards = {}
		local stage = state.viewStage
		for i, def in Config.Shop do
			local catColor = CAT_COLORS[def.cat]
			local frame = make("Frame", { LayoutOrder = i, Size = UDim2.new(1, -8, 0, 92), BackgroundColor3 = CARD, BorderSizePixel = 0 }, list)
			corner(frame, 0.1)
			stroke(frame, EDGE, 1, 0.4)
			local bar = make("Frame", { Size = UDim2.new(0, 4, 0.7, 0), Position = UDim2.fromScale(0, 0.15), BackgroundColor3 = catColor, BorderSizePixel = 0 }, frame)
			corner(bar, 1)
			make("TextLabel", { Position = UDim2.fromScale(0.05, 0.07), Size = UDim2.fromScale(0.42, 0.26), BackgroundTransparency = 1, Font = FONT, Text = def.name, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = WHITE }, frame)
			local lvl = make("TextLabel", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(0.66, 0.08), Size = UDim2.fromScale(0.18, 0.22), BackgroundTransparency = 1, Font = FONT, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = catColor }, frame)
			make("TextLabel", { Position = UDim2.fromScale(0.05, 0.34), Size = UDim2.fromScale(0.6, 0.2), BackgroundTransparency = 1, Font = FONT_REG, Text = def.desc, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = MUTED }, frame)
			local stat = make("TextLabel", { Position = UDim2.fromScale(0.05, 0.55), Size = UDim2.fromScale(0.6, 0.2), BackgroundTransparency = 1, Font = FONT, TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(210, 218, 240) }, frame)
			local barBack = make("Frame", { Position = UDim2.fromScale(0.05, 0.84), Size = UDim2.fromScale(0.6, 0.07), BackgroundColor3 = PANEL, BorderSizePixel = 0 }, frame)
			corner(barBack, 1)
			local barFill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = catColor, BorderSizePixel = 0 }, barBack)
			corner(barFill, 1)
			local buy = make("TextButton", { Position = UDim2.fromScale(0.69, 0.16), Size = UDim2.fromScale(0.28, 0.68), BackgroundColor3 = GOOD, AutoButtonColor = false, Font = FONT, TextScaled = true, TextColor3 = WHITE, Text = "" }, frame)
			corner(buy, 0.2)
			hoverable(buy, 1.05)
			make("UIPadding", { PaddingTop = UDim.new(0.2, 0), PaddingBottom = UDim.new(0.2, 0), PaddingLeft = UDim.new(0.07, 0), PaddingRight = UDim.new(0.07, 0) }, buy)
			buy.Activated:Connect(function()
				ActionEvent:FireServer("buy", stage, def.id)
				tween(buy, 0.08, { Size = UDim2.fromScale(0.26, 0.64) }).Completed:Once(function()
					tween(buy, 0.12, { Size = UDim2.fromScale(0.28, 0.68) }, Enum.EasingStyle.Back)
				end)
			end)
			cards[def.id] = { frame = frame, lvl = lvl, stat = stat, fill = barFill, buy = buy, def = def }
		end
	end

	local function updateShop()
		local st = state.data.stages[state.viewStage]
		local cfg = Config.Stages[state.viewStage]
		local gm = Config.globalMult(state.data)
		local now = Config.stats(state.viewStage, st, gm)
		for id, c in cards do
			local def = c.def
			c.frame.Visible = def.cat == activeCat
			local level = st.lv[id]
			if c.level and level > c.level then
				c.frame.BackgroundColor3 = CAT_COLORS[def.cat]
				tween(c.frame, 0.5, { BackgroundColor3 = CARD })
				fx:sound("buy", 1, 0.5)
			end
			c.level = level
			c.lvl.Text = ("Lv %d/%d"):format(level, def.max)
			c.fill.Size = UDim2.fromScale(level / def.max, 1)
			if level >= def.max then
				c.stat.Text = "Now: " .. fmtStat(id, now, cfg)
				c.buy.Text = "MAX"
				c.buy.BackgroundColor3 = MAXED
			else
				local lv2 = table.clone(st.lv)
				lv2[id] = level + 1
				local nxt = Config.stats(state.viewStage, { lv = lv2, best = st.best }, gm)
				c.stat.Text = fmtStat(id, now, cfg) .. "  >  " .. fmtStat(id, nxt, cfg)
				local cost = Config.cost(state.viewStage, def, level)
				c.buy.Text = Config.format(cost)
				c.buy.BackgroundColor3 = st.currency >= cost and GOOD or BAD
			end
		end
		for cat, b in catButtons do
			b.BackgroundColor3 = (cat == activeCat) and CAT_COLORS[cat]:Lerp(BG, 0.45) or CARD
		end
	end

	for cat, b in catButtons do
		b.Activated:Connect(function()
			activeCat = cat
			if state.data then updateShop() end
		end)
	end

	return { build = buildShop, update = updateShop }
end
