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
	read id: string,
	read name: string,
	read detail: string,
	-- Target shape shown in the Party window. Ally heals the most hurt ally.
	read target: "Single" | "AllFoes" | "Self" | "Ally",
	-- Damage as a multiple of the companion's basic hit. 0 for no damage.
	read power: number,
	read trueDamage: boolean?,
	read freezeTurns: number?,
	-- Heals this fraction of the target's max HP.
	read heal: number?,
	-- Heals the companion for this fraction of the damage dealt.
	read drain: number?,
	-- Turns the companion waits before using it again.
	read cooldown: number,
}
export type Companion = {
	read id: string,
	read label: string,
	read rarity: Rarity,
	read storyPart: number,
	read description: string,
	read spriteKey: Assets.AssetKey?,
	read source: Source,
	-- Multipliers on the companion's base fight stats.
	read hpScale: number,
	read powerScale: number,
	read speed: number,
	-- The companion's Stand (or signature) skills. The server plays them on its own.
	read abilities: { Ability },
}

type Extra = { trueDamage: boolean?, freezeTurns: number?, heal: number?, drain: number? }

local function ability(id: string, name: string, detail: string, target: "Single" | "AllFoes" | "Self" | "Ally", power: number,
	cooldown: number, extra: Extra?): Ability
	local more: Extra = extra or {}
	return table.freeze({
		id = id, name = name, detail = detail, target = target, power = power, cooldown = cooldown,
		trueDamage = more.trueDamage, freezeTurns = more.freezeTurns, heal = more.heal, drain = more.drain,
	})
end

local function companion(
	id: string, label: string, rarity: Rarity, storyPart: number, description: string, spriteKey: Assets.AssetKey?,
	source: Source, hpScale: number, powerScale: number, speed: number, abilities: { Ability }
): Companion
	return table.freeze({
		id = id, label = label, rarity = rarity, storyPart = storyPart, description = description, spriteKey = spriteKey,
		source = source, hpScale = hpScale, powerScale = powerScale, speed = speed, abilities = table.freeze(abilities),
	})
end

local list: { Companion } = {
	companion("dio_brando", "Dio Brando", "Epic", 1, "The vampire of the Joestar estate. His blood freezes whatever it touches.",
		nil, "Test", 1.25, 0.85, 12, {
			ability("dio_flash_freeze", "Flash Freeze", "Freezes one foe out of its next attack and deals 1.2x damage.", "Single", 1.2, 3, { freezeTurns = 1 }),
			ability("dio_space_ripper", "Space Ripper Stingy Eyes", "Pressurised eye beams hit every foe for 0.9x damage.", "AllFoes", 0.9, 3),
			ability("dio_vampiric_drain", "Vampiric Drain", "Drinks from one foe for 1.0x damage and heals half of it back.", "Single", 1.0, 2, { drain = 0.5 }),
		}),
	companion("okuyasu", "Okuyasu Nijimura", "Rare", 4, "Not half bad. The Hand scrapes away whatever is in front of it.",
		nil, "Test", 1.1, 0.7, 10, {
			ability("the_hand_erasure", "The Hand: Erasure", "True damage: 1.1x that goes straight through Guard, block and damage reduction.", "Single", 1.1, 2, { trueDamage = true }),
			ability("the_hand_space_pull", "The Hand: Space Pull", "Erases the space between and drags every foe in for 0.6x damage.", "AllFoes", 0.6, 3),
		}),
	companion("hired_assassin", "Hired Assassin", "Uncommon", 5, "A Passione gun for hire. No tricks, just steady hits.",
		nil, "Test", 1, 0.6, 11, {
			ability("assassin_point_blank", "Point-Blank Shot", "A close shot at one foe for 1.3x damage.", "Single", 1.3, 2),
			ability("assassin_covering_fire", "Covering Fire", "Sprays every foe for 0.6x damage.", "AllFoes", 0.6, 3),
		}),
	companion("danny", "Danny", "Common", 1, "Jonathan's loyal dog. Just a good boy.",
		nil, "Tutorial", 0.8, 0.45, 13, {
			ability("danny_loyal_bite", "Loyal Bite", "Latches onto one foe for 1.2x damage.", "Single", 1.2, 2),
			ability("danny_lick_wounds", "Lick Wounds", "Heals the most hurt ally for 15% of their max HP.", "Ally", 0, 3, { heal = 0.15 }),
		}),
	companion("speedwagon", "Speedwagon", "Uncommon", 1, "A streetwise ally from Ogre Street.",
		"CompanionIdle", "Story", 1, 0.55, 10, {
			ability("speedwagon_blade_hat", "Blade Hat Toss", "Flings his bladed hat at one foe for 1.3x damage.", "Single", 1.3, 2),
			ability("speedwagon_cool_aid", "Speedwagon Coolly Lends a Hand", "Patches up the most hurt ally for 25% of their max HP.", "Ally", 0, 4, { heal = 0.25 }),
		}),
	companion("avdol", "Avdol", "Rare", 3, "A Stand user who guided you through the Tiger Balm Garden spar.",
		"AvdolIdle", "Story", 1, 0.55, 10, {
			ability("magicians_red_crossfire", "Crossfire Hurricane", "Magician's Red hurls a flaming ankh at one foe for 1.4x damage.", "Single", 1.4, 2),
			ability("magicians_red_red_bind", "Red Bind", "Flame ropes bind one foe out of its next attack for 0.8x damage.", "Single", 0.8, 3, { freezeTurns = 1 }),
			ability("magicians_red_crossfire_special", "Crossfire Hurricane Special", "A spread of flaming ankhs hits every foe for 0.8x damage.", "AllFoes", 0.8, 4),
		}),
}

local byId: { [string]: Companion } = {}
for _, entry in list do byId[entry.id] = entry end

local byLabel: { [string]: Companion } = {}
for _, entry in list do byLabel[entry.label] = entry end

local rarityOrder: { Rarity } = { "Legendary", "Epic", "Rare", "Uncommon", "Common" }

return table.freeze({
	List = table.freeze(list),
	ById = table.freeze(byId),
	ByLabel = table.freeze(byLabel),
	RarityOrder = table.freeze(rarityOrder),
	PartySlots = 2,
	-- Grant the Test companions to every profile.
	GrantTestCompanions = true,
})
