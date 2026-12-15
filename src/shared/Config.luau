-- Config: shared data and formulas (required by server AND client). All balance tuning is here.
-- Game: orbs float in one field; drag two of the same tier together to make the next tier.
-- A tier 9 orb is a "top": it is collected, and `clearTops` of them unlock the next stage.
-- Pacing per stage: `spawn` = base seconds per orb, `clearTops` = how long the stage lasts.
-- Estimated active play per stage: 5 min, 25 min, 2.5 h, 8 h, 20 h, 40 h (early fast, late long).
--
-- Sections, in order: Types, Constants, Tuning (formula numbers), Stages (content + pacing), Shop,
-- Formulas (tierColor, cost, reward, globalMult, stats), Fresh save data, Number formatting.
-- To rebalance: pacing -> Stages (clearTops, spawn); prices -> Shop; formula numbers -> Tuning.

-- == Types ==================================================================================
-- Data shapes, for reading code (not enforced at runtime). A profile is what gets saved per player.
export type Orb = { id: number, t: number, x: number, y: number } -- t = tier 1..MAX_TIER; x, y in 0..1 across the pane
export type StageData = {
	currency: number, tops: number, best: number, fusions: number, cleared: boolean, nextId: number,
	lv: { speed: number, value: number, tier: number, autoFuse: number, dup: number, cap: number, catalyst: number },
	orbs: { Orb },
}
export type Profile = { v: number, unlocked: number, stages: { StageData } }
export type Stats = { -- derived per-stage numbers from Config.stats
	spawnInterval: number, spawnTier: number, codex: number, yield: number,
	autoInterval: number?, dupChance: number, capacity: number, catalyst: number,
}

local Config = {}

-- == Constants ================================================================================

Config.MAX_TIER = 9       -- units per stage
Config.START_CAP = 14     -- orbs allowed on the field at the start
Config.CAP_PER_LEVEL = 4
Config.HARD_CAP = 80

-- == Tuning ==================================================================================
-- Every number the formulas below use. Change balance here, not inside the formulas.
-- The shop `desc` strings quote some of these (+30%, +3%, +2%): update them together.
Config.Tuning = {
	COST_GROWTH_PER_STAGE = 1.9,    -- shop prices x1.9 for each stage after the first
	YIELD_GROWTH_PER_STAGE = 1.7,   -- currency per fusion x1.7 for each stage after the first (slower than prices)
	GLOBAL_BONUS_PER_CLEAR = 0.15,  -- every cleared stage adds +15% income to all stages
	YIELD_PER_VALUE_LEVEL = 0.3,    -- Fusion Yield: +30% per level
	YIELD_PER_CODEX_UNIT = 0.05,    -- +5% yield per unit discovered (st.best)
	SPAWN_SPEEDUP_PER_LEVEL = 0.95, -- Spawn Rate: interval x0.95 per level
	MIN_SPAWN_INTERVAL = 0.5,       -- seconds; the spawn interval never goes below this
	AUTO_BASE_INTERVAL = 8,         -- seconds between auto fusions at Auto Fuser level 1
	AUTO_SPEEDUP_PER_LEVEL = 0.84,  -- interval x0.84 for each further Auto Fuser level
	DUP_CHANCE_PER_LEVEL = 0.03,    -- Duplicator: +3% chance to spawn two units per level
	CATALYST_CHANCE_PER_LEVEL = 0.02, -- Catalyst: +2% chance to skip a tier per level
}

-- == Stages (content + pacing) ===============================================================
local function u(name, short)
	return { name = name, short = short }
end

-- accent  = UI accent colour for the stage
-- h1..h2  = hue ramp across the 9 units, s = saturation, v1..v2 = brightness ramp
-- clearTops = how many top-tier units to fuse to unlock the next stage (grind knob)
-- spawn = seconds between spawns before the Spawn Rate upgrade
-- Pacing target per stage (active play): 5 min, 25 min, 2.5 h, 8 h, 20 h, 40 h. Shop upgrades compound, so
-- stage time grows slower than clearTops: re-check pacing with a simulation after changing clearTops/spawn
-- rather than scaling them by hand.
Config.Stages = {
	{
		name = "Atoms", currency = "Energy", clearTops = 2, spawn = 0.7, art = "atom",
		accent = Color3.fromRGB(255, 96, 96),
		h1 = 0.0, h2 = 0.62, s = 0.78, v1 = 0.85, v2 = 1,
		units = { u("Hydrogen", "H"), u("Helium", "He"), u("Carbon", "C"), u("Oxygen", "O"), u("Neon", "Ne"), u("Silicon", "Si"), u("Iron", "Fe"), u("Silver", "Ag"), u("Gold", "Au") },
	},
	{
		name = "Molecules", currency = "Bonds", clearTops = 6, spawn = 1.6, art = "molecule",
		bonds = { 2, 4, 2, 3, 2, 1, 5, 4, 3 }, -- satellites drawn around each molecule
		accent = Color3.fromRGB(40, 210, 215),
		h1 = 0.45, h2 = 0.78, s = 0.7, v1 = 0.8, v2 = 1,
		units = { u("Water", "H2O"), u("Methane", "CH4"), u("Carbon Dioxide", "CO2"), u("Ammonia", "NH3"), u("Silicate", "SiO2"), u("Iron Sulfide", "FeS"), u("Iron Ore", "Fe2O3"), u("Amino Acid", "Aa"), u("Protein", "Pr") },
	},
	{
		name = "Crystals", currency = "Lattice", clearTops = 50, spawn = 3.0, art = "crystal",
		accent = Color3.fromRGB(185, 110, 255),
		h1 = 0.72, h2 = 0.98, s = 0.62, v1 = 0.8, v2 = 1,
		units = { u("Quartz", "Qz"), u("Calcite", "Ca"), u("Pyrite", "Py"), u("Garnet", "Gt"), u("Sapphire", "Sp"), u("Ruby", "Rb"), u("Diamond", "Dm"), u("Emerald", "Em"), u("Alexandrite", "Ax") },
	},
	{
		name = "Asteroids", currency = "Mass", clearTops = 330, spawn = 4.4, art = "asteroid",
		accent = Color3.fromRGB(255, 172, 72),
		h1 = 0.06, h2 = 0.11, s = 0.45, v1 = 0.55, v2 = 0.95,
		units = { u("Dust", "Du"), u("Grain", "Gr"), u("Pebble", "Pb"), u("Rock", "Rk"), u("Boulder", "Bd"), u("Asteroid", "As"), u("Planetoid", "Pt"), u("Planetesimal", "Ps"), u("Protomoon", "Pm") },
	},
	{
		name = "Moons", currency = "Gravity", clearTops = 1700, spawn = 5.6, art = "moon",
		accent = Color3.fromRGB(150, 195, 240),
		h1 = 0.55, h2 = 0.64, s = 0.35, v1 = 0.7, v2 = 1,
		units = { u("Moonlet", "Ml"), u("Small Moon", "Sm"), u("Icy Moon", "Ic"), u("Rocky Moon", "Rm"), u("Large Moon", "Lm"), u("Giant Moon", "Gm"), u("Dwarf Planet", "Dp"), u("Super Moon", "Su"), u("Titan", "Ti") },
	},
	{
		name = "Planets", currency = "Cores", clearTops = 4100, spawn = 6.8, art = "planet",
		accent = Color3.fromRGB(100, 225, 120),
		h1 = 0.28, h2 = 0.5, s = 0.65, v1 = 0.8, v2 = 1,
		units = { u("Protoplanet", "Pp"), u("Rocky Planet", "Rp"), u("Ocean World", "Ow"), u("Ice Giant", "Ig"), u("Gas Giant", "Gg"), u("Super-Earth", "Se"), u("Mega Planet", "Mp"), u("Brown Dwarf", "Bd"), u("Star", "Sr") },
	},
}

function Config.tierColor(stageIndex: number, tier: number): Color3
	local s = Config.Stages[stageIndex]
	local t = (tier - 1) / (Config.MAX_TIER - 1)
	return Color3.fromHSV(s.h1 + (s.h2 - s.h1) * t, s.s, s.v1 + (s.v2 - s.v1) * t)
end

-- == Shop ====================================================================================
-- Shop: Upgrades / Modules / Parts.
-- cost = base * Tuning.COST_GROWTH_PER_STAGE^(stage-1) * growth^level
Config.Shop = {
	{ id = "speed",    cat = "Upgrades", name = "Spawn Rate",     desc = "Units spawn faster",              max = 30, base = 60,    growth = 1.55 },
	{ id = "value",    cat = "Upgrades", name = "Fusion Yield",   desc = "+30% currency per fusion",       max = 60, base = 80,    growth = 1.6 },
	{ id = "tier",     cat = "Upgrades", name = "Starting Tier",  desc = "Units spawn one tier higher",    max = 4,  base = 2500,  growth = 7 },
	{ id = "autoFuse", cat = "Modules",  name = "Auto Fuser",     desc = "Auto-merges a matching pair",    max = 20, base = 600,   growth = 1.75 },
	{ id = "dup",      cat = "Modules",  name = "Duplicator",     desc = "+3% chance to spawn two units",  max = 12, base = 1500,  growth = 2.1 },
	{ id = "cap",      cat = "Parts",    name = "Field Capacity", desc = "+4 orbs allowed on the field",   max = 10, base = 300,   growth = 2.3 },
	{ id = "catalyst", cat = "Parts",    name = "Catalyst",       desc = "+2% chance to skip a tier",      max = 20, base = 2500,  growth = 1.8 },
}
Config.Categories = { "Upgrades", "Modules", "Parts" }

Config.ShopById = {}
for _, def in Config.Shop do
	Config.ShopById[def.id] = def
end

-- == Formulas =================================================================================
function Config.cost(stageIndex: number, def, level: number): number
	return math.floor(def.base * (Config.Tuning.COST_GROWTH_PER_STAGE ^ (stageIndex - 1)) * (def.growth ^ level))
end

-- Currency paid when a fusion produces `tier` (before multipliers).
function Config.reward(tier: number): number
	return 2 ^ (tier - 2)
end

-- Each cleared stage adds Tuning.GLOBAL_BONUS_PER_CLEAR (+15%) to every stage's income.
function Config.globalMult(profile: Profile): number
	local n = 0
	for _, st in profile.stages do
		if st.cleared then n += 1 end
	end
	return 1 + Config.Tuning.GLOBAL_BONUS_PER_CLEAR * n
end

-- Derived stats for one stage. `st` is that stage's saved table.
-- Later stages spawn slower (`spawn`), and income per fusion grows slower than costs do.
function Config.stats(stageIndex: number, st: StageData, globalMult: number): Stats
	local lv = st.lv
	local base = Config.Stages[stageIndex].spawn
	local T = Config.Tuning
	local codex = 1 + T.YIELD_PER_CODEX_UNIT * st.best -- yield bonus for units discovered
	return {
		spawnInterval = math.max(base * (T.SPAWN_SPEEDUP_PER_LEVEL ^ lv.speed), T.MIN_SPAWN_INTERVAL),
		spawnTier = 1 + lv.tier,
		codex = codex,
		yield = (1 + T.YIELD_PER_VALUE_LEVEL * lv.value) * globalMult * codex * (T.YIELD_GROWTH_PER_STAGE ^ (stageIndex - 1)),
		autoInterval = lv.autoFuse > 0 and (T.AUTO_BASE_INTERVAL * T.AUTO_SPEEDUP_PER_LEVEL ^ (lv.autoFuse - 1)) or nil,
		dupChance = T.DUP_CHANCE_PER_LEVEL * lv.dup,
		capacity = Config.START_CAP + Config.CAP_PER_LEVEL * lv.cap,
		catalyst = T.CATALYST_CHANCE_PER_LEVEL * lv.catalyst,
	}
end

-- == Fresh save data ==========================================================================
function Config.newStage(): StageData
	return {
		currency = 0,
		tops = 0,
		best = 1,
		fusions = 0,
		cleared = false,
		nextId = 0,
		lv = { speed = 0, value = 0, tier = 0, autoFuse = 0, dup = 0, cap = 0, catalyst = 0 },
		orbs = {}, -- { id, t (tier), x, y } with x,y in 0..1 across the pane
	}
end

function Config.newProfile(): Profile
	local stages = {}
	for i = 1, #Config.Stages do stages[i] = Config.newStage() end
	return { v = 2, unlocked = 1, stages = stages }
end

-- == Number formatting ========================================================================
local suffixes = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
function Config.format(n: number): string
	n = math.floor(n)
	if n < 1000 then return tostring(n) end
	local i = 0
	while n >= 999.995 and i < #suffixes - 1 do
		n /= 1000
		i += 1
	end
	return string.format("%.2f%s", n, suffixes[i + 1])
end

return Config
