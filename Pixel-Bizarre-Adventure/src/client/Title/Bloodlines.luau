--!strict
-- Bloodlines for the Character Creator's roll: the family a new character
-- is born into, shown as the surname ("Rike" + Kishibe = "Rike Kishibe").
-- They are not the Hall of Ancestors' bloodline upgrade tree.
--
-- A roll picks a tier by its chance, then one bloodline in that tier with
-- equal odds. Joestar is the only Bizarre bloodline. Common bloodlines are
-- ordinary surnames with no buffs, so the Creator's list doesn't show them
-- one by one.
--
-- Client-side and free while the game is in testing. The live roll belongs
-- on the server once the save-slot contract exists.

export type Rarity = "Bizarre" | "Legendary" | "Epic" | "Rare" | "Common"

export type Bloodline = {
	id: string,
	name: string,
	rarity: Rarity,
}

export type RarityStyle = {
	label: string,
	-- Chance in percent that a roll lands in this tier.
	chance: number,
	color: Color3,
	-- Bizarre draws as an animated gradient between these colors.
	gradient: { Color3 }?,
	-- Outline around Bizarre text and swatches.
	stroke: Color3?,
	-- Whether the Creator lists every bloodline in the tier.
	listed: boolean,
}

local Bloodlines = {}

Bloodlines.TIERS = table.freeze({ "Bizarre", "Legendary", "Epic", "Rare", "Common" } :: { Rarity })

-- TESTING: every tier is 20% so each one can be rolled and checked. The
-- intended odds are in INTENDED_CHANCE; put them back before launch.
Bloodlines.TESTING_EQUAL_ODDS = true
local TEST_CHANCE = 20
Bloodlines.INTENDED_CHANCE = table.freeze({ Bizarre = 1, Legendary = 5, Epic = 14, Rare = 30, Common = 50 })

local function chanceFor(rarity: string): number
	return if Bloodlines.TESTING_EQUAL_ODDS then TEST_CHANCE else (Bloodlines.INTENDED_CHANCE :: any)[rarity]
end

Bloodlines.RARITY = table.freeze({
	Bizarre = {
		label = "BIZARRE",
		chance = chanceFor("Bizarre"),
		color = Color3.fromHex("#e843c8"),
		gradient = { Color3.fromHex("#ff6fd8"), Color3.fromHex("#9b4dff") },
		stroke = Color3.fromHex("#2a0b45"),
		listed = true,
	},
	Legendary = { label = "LEGENDARY", chance = chanceFor("Legendary"), color = Color3.fromHex("#f4ca4c"), listed = true },
	Epic = { label = "EPIC", chance = chanceFor("Epic"), color = Color3.fromHex("#b06cff"), listed = true },
	Rare = { label = "RARE", chance = chanceFor("Rare"), color = Color3.fromHex("#38d4ff"), listed = true },
	Common = { label = "COMMON", chance = chanceFor("Common"), color = Color3.fromHex("#b6a6d6"), listed = false },
} :: { [Rarity]: RarityStyle })

local NAMES: { [Rarity]: { string } } = {
	Bizarre = { "Joestar" },
	-- Pucci: Enrico Pucci's family.
	Legendary = { "Brando", "Kira", "Valentine", "Higashikata", "Kujo", "Giovanna", "Pucci" },
	Epic = {
		"Zeppeli",
		"Speedwagon",
		"Stroheim",
		"Lisa",
		"Steel",
		"Polnareff",
		"Hirose",
		"Nijimura",
		"Kishibe",
		"Bucciarati",
		"Mista",
		"Fugo",
		"Anasui",
		"Ermes",
		"Report",
		"Alniño",
	},
	-- Well-known anime surnames, or the name a character is best known by.
	Rare = {
		"Monkey",
		"Uzumaki",
		"Uchiha",
		"Hatake",
		"Kurosaki",
		"Gojo",
		"Itadori",
		"Kamado",
		"Yeager",
		"Ackerman",
		"Elric",
		"Zoldyck",
		"Freecss",
		"Yagami",
		"Midoriya",
		"Todoroki",
		"Roronoa",
		"Lamperouge",
		"Saitama",
		"Kaneki",
	},
	-- Ordinary surnames. No buffs.
	Common = {
		"Smith", "Johnson", "Williams", "Brown", "Jones", "Garcia", "Miller", "Davis",
		"Rodriguez", "Martinez", "Hernandez", "Lopez", "Gonzalez", "Wilson", "Anderson", "Thomas",
		"Taylor", "Moore", "Jackson", "Martin", "Lee", "Perez", "Thompson", "White",
		"Harris", "Sanchez", "Clark", "Ramirez", "Lewis", "Robinson", "Walker", "Young",
		"Allen", "Wright", "Scott", "Torres", "Nguyen", "Hill", "Flores", "Green",
		"Adams", "Nelson", "Baker", "Hall", "Rivera", "Campbell", "Mitchell", "Carter",
		"Roberts", "Tanaka", "Suzuki", "Sato", "Takahashi", "Watanabe", "Ito", "Yamamoto",
		"Nakamura", "Kobayashi", "Kato", "Muller", "Schmidt", "Schneider", "Fischer", "Weber",
		"Rossi", "Russo", "Ferrari", "Esposito", "Bianchi", "Dubois", "Moreau", "Laurent",
		"Kim", "Park", "Chen", "Wang", "Silva", "Santos", "Novak", "Kowalski",
	},
}

local function idFor(name: string): string
	local id = string.lower(name)
	id = string.gsub(id, "ñ", "n")
	return (string.gsub(id, "[^%a]", ""))
end

local list: { Bloodline } = {}
local byTier: { [Rarity]: { Bloodline } } = {}
for _, rarity in Bloodlines.TIERS do
	byTier[rarity] = {}
	for _, name in NAMES[rarity] do
		local line = table.freeze({ id = idFor(name), name = name, rarity = rarity })
		table.insert(list, line)
		table.insert(byTier[rarity], line)
	end
	table.freeze(byTier[rarity])
end

-- Every bloodline, highest tier first.
Bloodlines.LIST = table.freeze(list)

-- The bloodlines of one tier, in list order.
function Bloodlines.inTier(rarity: Rarity): { Bloodline }
	return byTier[rarity]
end

-- Chance in percent for one bloodline, for example 0.875 for Kishibe.
function Bloodlines.chance(bloodline: Bloodline): number
	return Bloodlines.RARITY[bloodline.rarity].chance / #byTier[bloodline.rarity]
end

-- "1%", "0.88%", "0.63%": whole numbers bare, others to two places at most.
function Bloodlines.formatChance(percent: number): string
	local whole = math.round(percent)
	if math.abs(percent - whole) < 1e-6 then
		return `{whole}%`
	end
	local text = string.format("%.2f", percent)
	text = string.gsub(text, "0+$", "")
	return `{text}%`
end

-- Upper case that also handles the ñ in Alniño.
function Bloodlines.upper(text: string): string
	return (string.gsub(string.upper(text), "ñ", "Ñ"))
end

function Bloodlines.byId(id: string?): Bloodline?
	for _, line in list do
		if line.id == id then
			return line
		end
	end
	return nil
end

-- The default source for roll(); a number in [0, 1). Tests replace it.
Bloodlines.rng = function(): number
	return math.random()
end

-- One roll. `random` returns a number in [0, 1); it is called twice, once
-- for the tier and once for the bloodline inside it.
function Bloodlines.roll(random: (() -> number)?): Bloodline
	local draw = random or Bloodlines.rng
	local total = 0
	for _, rarity in Bloodlines.TIERS do
		total += Bloodlines.RARITY[rarity].chance
	end
	local pick = draw() * total
	local tier: Rarity = Bloodlines.TIERS[#Bloodlines.TIERS]
	for _, rarity in Bloodlines.TIERS do
		pick -= Bloodlines.RARITY[rarity].chance
		if pick < 0 then
			tier = rarity
			break
		end
	end
	local lines = byTier[tier]
	local index = math.clamp(math.floor(draw() * #lines) + 1, 1, #lines)
	return lines[index]
end

return Bloodlines
