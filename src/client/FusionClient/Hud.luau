-- Hud: stage tabs, currency readout, income rate, unlock progress and the codex strip.
-- Call: require(Hud)(ctx) -> { tabs(), update(), tick(t, dt), addIncome(reward), reset() }
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local make, corner, stroke, tween, hoverable = Theme.make, Theme.corner, Theme.stroke, Theme.tween, Theme.hoverable
local FONT, FONT_BLACK, FONT_REG, WHITE = Theme.FONT, Theme.FONT_BLACK, Theme.FONT_REG, Theme.WHITE
local BG, PANEL, CARD, EDGE, MUTED = Theme.BG, Theme.PANEL, Theme.CARD, Theme.EDGE, Theme.MUTED
local GOOD, BAD, MAXED, CAT_COLORS = Theme.GOOD, Theme.BAD, Theme.MAXED, Theme.CAT_COLORS

return function(ctx)
	local state, ui, buildArt = ctx.state, ctx.ui, ctx.buildArt
	local tabButtons, codexOrbs = ui.tabButtons, ui.codexOrbs
	local nameLabel, bonusLabel, fusionsLabel, capLabel = ui.nameLabel, ui.bonusLabel, ui.fusionsLabel, ui.capLabel
	local progressLabel, progressFill = ui.progressLabel, ui.progressFill
	local amountLabel, amountScale, rateLabel = ui.amountLabel, ui.amountScale, ui.rateLabel
	local income = {} -- recent fusion rewards for the /s readout
	local shownAmount = 0 -- currency readout counts up towards the real value
	local rateTimer = 0

	local function updateTabs()
		for i, t in tabButtons do
			local open = i <= state.data.unlocked
			local cfg = Config.Stages[i]
			local active = i == state.viewStage
			t.btn.Text = open and cfg.name or "Locked"
			t.btn.TextTransparency = open and 0 or 0.55
			t.stroke.Transparency = active and 0 or (open and 0.55 or 0.9)
			t.btn.BackgroundColor3 = active and cfg.accent:Lerp(BG, 0.6) or PANEL
		end
	end

	local function updateHUD()
		local cfg = Config.Stages[state.viewStage]
		local st = state.data.stages[state.viewStage]
		local stats = Config.stats(state.viewStage, st, Config.globalMult(state.data))
		nameLabel.Text = string.upper(cfg.currency)
		bonusLabel.Text = ("Global x%.2f   Codex x%.2f"):format(Config.globalMult(state.data), stats.codex)
		fusionsLabel.Text = ("Fusions  %s"):format(Config.format(st.fusions))
		capLabel.Text = ("Orbs  %d / %d"):format(#st.orbs, stats.capacity)
		capLabel.TextColor3 = (#st.orbs >= stats.capacity) and Color3.fromRGB(255, 130, 120) or MUTED

		local top = cfg.units[Config.MAX_TIER].name
		local need = cfg.clearTops
		local nextName = Config.Stages[state.viewStage + 1] and Config.Stages[state.viewStage + 1].name
		if st.cleared then
			progressLabel.Text = nextName and ("Stage cleared  -  %s unlocked"):format(nextName) or "Stage cleared  -  every stage complete!"
			progressFill.Size = UDim2.fromScale(1, 1)
		else
			progressLabel.Text = ("Fuse %d x %s to %s     %d / %d"):format(need, top, nextName and ("unlock " .. nextName) or "finish the game", st.tops, need)
			progressFill.Size = UDim2.fromScale(math.clamp(st.tops / need, 0, 1), 1)
		end

		for i = 1, Config.MAX_TIER do
			local c = codexOrbs[i]
			local found = st.best >= i
			local col = Config.tierColor(state.viewStage, i)
			local key = found and (state.viewStage .. ":" .. i) or nil
			if c.key ~= key then
				c.key = key
				c.animate = nil
				c.art:ClearAllChildren()
				if found then c.animate = buildArt(c.art, i) end
			end
			c.stroke.Color = found and col:Lerp(WHITE, 0.5) or EDGE
			c.label.Text = found and cfg.units[i].short or "?"
			c.label.TextTransparency = found and 0 or 0.5
		end
	end

	local function addIncome(reward)
		table.insert(income, { os.clock(), reward })
		amountScale.Scale = 1.06
		tween(amountScale, 0.18, { Scale = 1 })
	end

	local function reset()
		income = {}
		shownAmount = state.data.stages[state.viewStage].currency
	end

	local function tick(t, dt)
		local target = state.data.stages[state.viewStage].currency
		shownAmount = math.abs(target - shownAmount) < 1 and target or shownAmount + (target - shownAmount) * math.min(1, dt * 10)
		local text = Config.format(shownAmount)
		if amountLabel.Text ~= text then amountLabel.Text = text end
		for _, codex in codexOrbs do
			if codex.animate then codex.animate(t) end
		end

		rateTimer += dt
		if rateTimer >= 0.25 then
			rateTimer = 0
			local now = os.clock()
			local sum = 0
			for i = #income, 1, -1 do
				if now - income[i][1] > 10 then
					table.remove(income, i)
				else
					sum += income[i][2]
				end
			end
			local window = #income > 0 and math.clamp(now - income[1][1], 3, 10) or 10
			local rate = sum / window
			rateLabel.Text = sum > 0 and ("+%s/s"):format(rate < 10 and ("%.1f"):format(rate) or Config.format(rate)) or ""
		end
	end

	return { tabs = updateTabs, update = updateHUD, tick = tick, addIncome = addIncome, reset = reset }
end
