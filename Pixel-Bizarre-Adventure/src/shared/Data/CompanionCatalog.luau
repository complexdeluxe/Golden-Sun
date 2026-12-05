--!strict
-- Companions the player can put in the party. The party is the player plus
-- up to two companions. Slot 1 fights beside the player; slot 2 is saved and
-- joins fights once battles hold three allies.
--
-- Sources:
--   Test      granted to every profile while the party system is tested
--   Tutorial  granted once the tutorial is complete
--   Story     the route's Dungeon 1 recruit (Speedwagon or Avdol), once recruited

local Assets = require("../Contracts/AssetManifest")

export type Rarity = "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary"
export type Source = "Test" | "Tutorial" | "Story"
export type Ability = {
	read name: string,
	read detail: string,
	-- Target shape shown in the Party window.
	read target: "Single" | "AllFoes" | "Self",
	-- Damage as a multiple of the companion's Power. 0 for no damage.
	read power: number,
	read trueDamage: boolean?,
	read freezeTurns: number?,
}
export type Companion = {
	read id: string,
	read label: string,
	read rarity: Rarity,
	read storyPart: number,
	read description: string,
	read spriteKey: Assets.AssetKey?,
	read standSpriteKey: Assets.AssetKey?,
	read source: Source,
	-- Multipliers on the companion's base fight stats.
	read hpScale: number,
	read powerScale: number,
	read speed: number,
	read abilities: { Ability },
}

local function ability(name: string, detail: string, target: "Single" | "AllFoes" | "Self", power: number, trueDamage: boolean?, freezeTurns: number?): Ability
	return table.freeze({ name = name, detail = detail, target = target, power = power, trueDamage = trueDamage, freezeTurns = freezeTurns })
end

local function companion(
	id: string, label: string, rarity: Rarity, storyPart: number, description: string, spriteKey: Assets.AssetKey?,
	standSpriteKey: Assets.AssetKey?, source: Source, hpScale: number, powerScale: number, speed: number, abilities: { Ability }
): Companion
	return table.freeze({
		id = id, label = label, rarity = rarity, storyPart = storyPart, description = description, spriteKey = spriteKey,
		standSpriteKey = standSpriteKey, source = source, hpScale = hpScale, powerScale = powerScale, speed = speed, abilities = table.freeze(abilities),
	})
end

local list: { Companion } = {
	companion("dio_brando", "Dio Brando", "Epic", 1, "The vampire of the Joestar estate. His blood freezes whatever it touches.",
		nil, nil, "Test", 1.25, 0.85, 12, {
			ability("Flash Freeze", "Freezes one foe for 1 turn and deals 1.2x Power damage.", "Single", 1.2, nil, 1),
			ability("Space Ripper Stingy Eyes", "Pressurised eye beams hit every foe for 0.9x Power damage.", "AllFoes", 0.9),
		}),
	companion("okuyasu", "Okuyasu Nijimura", "Rare", 4, "Not half bad. The Hand scrapes away whatever is in front of it.",
		nil, nil, "Test", 1.1, 0.7, 10, {
			ability("Erasure", "True damage: 1.1x Power that goes straight through Guard, block and damage reduction.", "Single", 1.1, true),
		}),
	companion("hired_assassin", "Hired Assassin", "Uncommon", 5, "A Passione gun for hire. No tricks, just steady hits.",
		nil, nil, "Test", 1, 0.6, 11, {
			ability("Concealed Shot", "Fires a pinpoint shot at one foe for 1.05x Power damage.", "Single", 1.05),
		}),
	companion("danny", "Danny", "Common", 1, "Jonathan's loyal dog. Just a good boy.",
		"DannyIdle", nil, "Tutorial", 0.8, 0.45, 13, {
			ability("Fierce Bite", "Lunges to bite one foe for 1.0x Power damage.", "Single", 1.0),
		}),
	companion("speedwagon", "Speedwagon", "Uncommon", 1, "A streetwise ally from Ogre Street.",
		"CompanionIdle", nil, "Story", 1, 0.55, 10, {
			ability("Sledgehammer Swing", "Swings a heavy hammer into one foe for 1.05x Power damage.", "Single", 1.05),
			ability("Ogre Street Rally", "Calls out weak spots, sharpening ally strikes next turn.", "Self", 0),
		}),
	companion("avdol", "Avdol", "Rare", 3, "A Stand user whose Magician's Red commands scorching flames.",
		"AvdolIdle", "MagiciansRedSheet", "Story", 1, 0.55, 10, {
			ability("Crossfire Hurricane", "Magician's Red hurls twin ankh flames at one foe for 1.2x Power damage.", "Single", 1.2),
			ability("Red Bind", "Magician's Red snares all foes in flame ropes for 0.85x Power damage.", "AllFoes", 0.85),
		}),
}

local byId: { [string]: Companion } = {}
for _, entry in list do byId[entry.id] = entry end

local rarityOrder: { Rarity } = { "Legendary", "Epic", "Rare", "Uncommon", "Common" }

return table.freeze({
	List = table.freeze(list),
	ById = table.freeze(byId),
	RarityOrder = table.freeze(rarityOrder),
	PartySlots = 2,
	-- Grant the Test companions to every profile.
	GrantTestCompanions = true,
})
