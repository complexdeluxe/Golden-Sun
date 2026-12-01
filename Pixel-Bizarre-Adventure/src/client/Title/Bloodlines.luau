--!strict
-- Test bloodlines (also called clans) for the Character Creator's free roll.
--
-- These are the family a new character is born into, shown as the surname
-- ("Rike" + Kishibe = "Rike Kishibe"). They are not the Hall of Ancestors'
-- bloodline upgrade tree.
--
-- Client-side and free while the game is in testing. The live roll belongs on
-- the server once the save-slot contract exists; until then nothing here is
-- saved.

export type Rarity = "Bizarre" | "Legendary" | "Epic" | "Rare" | "Common"

export type Bloodline = {
	id: string,
	name: string,
	rarity: Rarity,
	-- Roll weight. The percentages shown are weight / total weight.
	weight: number,
}

export type RarityStyle = {
	label: string,
	-- What the tier is for, from the design notes.
	blurb: string,
	color: Color3,
	-- Bizarre draws its name as a gradient between these two colors.
	gradient: { Color3 }?,
}

local Bloodlines = {}

-- Highest rarity first, the order the list panel shows them.
Bloodlines.LIST = table.freeze({
	table.freeze({ id = "joestar", name = "Joestar", rarity = "Bizarre", weight = 1 }),
	table.freeze({ id = "brando", name = "Brando", rarity = "Legendary", weight = 5 }),
	table.freeze({ id = "kishibe", name = "Kishibe", rarity = "Epic", weight = 14 }),
	table.freeze({ id = "monkey", name = "Monkey", rarity = "Rare", weight = 30 }),
	table.freeze({ id = "smith", name = "Smith", rarity = "Common", weight = 50 }),
} :: { Bloodline })

Bloodlines.RARITY = table.freeze({
	Bizarre = { label = "BIZARRE", blurb = "Joestar", color = Color3.fromHex("#c46be8"), gradient = { Color3.fromHex("#ff9ee0"), Color3.fromHex("#9b4dff") } },
	Legendary = { label = "LEGENDARY", blurb = "Villains & sub-Joestar", color = Color3.fromHex("#f2c94c") },
	Epic = { label = "EPIC", blurb = "Notable side characters", color = Color3.fromHex("#e6d9ff") },
	Rare = { label = "RARE", blurb = "Non-JoJo characters", color = Color3.fromHex("#4aa3ff") },
	Common = { label = "COMMON", blurb = "Any random names", color = Color3.fromHex("#a3a6b4") },
} :: { [Rarity]: RarityStyle })

local function totalWeight(): number
	local total = 0
	for _, line in Bloodlines.LIST do
		total += line.weight
	end
	return total
end

-- Chance in percent, for example 14 for Kishibe.
function Bloodlines.chance(bloodline: Bloodline): number
	return bloodline.weight / totalWeight() * 100
end

function Bloodlines.byId(id: string?): Bloodline?
	for _, line in Bloodlines.LIST do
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

-- One weighted roll. `random` returns a number in [0, 1).
function Bloodlines.roll(random: (() -> number)?): Bloodline
	local pick = (if random then random() else Bloodlines.rng()) * totalWeight()
	for _, line in Bloodlines.LIST do
		pick -= line.weight
		if pick < 0 then
			return line
		end
	end
	return Bloodlines.LIST[#Bloodlines.LIST]
end

return Bloodlines
