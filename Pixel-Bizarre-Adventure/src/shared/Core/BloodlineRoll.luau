--!strict

type Rarity = "Bizarre" | "Legendary" | "Epic" | "Rare" | "Common"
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


local odds: { { rarity: Rarity, weight: number } } = {
	{ rarity = "Bizarre", weight = 1 }, { rarity = "Legendary", weight = 5 }, { rarity = "Epic", weight = 14 },
	{ rarity = "Rare", weight = 30 }, { rarity = "Common", weight = 50 },
}

local valid: { [string]: boolean } = {}
for _, list in NAMES do
	for index, name in list do
		local id = string.gsub(string.gsub(string.lower(name), "ñ", "n"), "[^%a]", "")
		list[index], valid[id] = id, true
	end
end

local function known(value: unknown): string?
	if type(value) ~= "string" then return nil end
	local id = string.lower(value)
	return if valid[id] then id else nil
end

local function roll(sample: () -> number): string
	local pick = math.clamp(sample(), 0, 1 - 1e-9) * 100
	for _, tier in odds do
		if pick < tier.weight then
			local list = NAMES[tier.rarity]
			return list[math.clamp(math.floor(sample() * #list) + 1, 1, #list)]
		end
		pick -= tier.weight
	end
	error("Bloodline odds must total 100")
end

return table.freeze({ known = known, roll = roll, maxRerolls = 3 })
