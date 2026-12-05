--!strict

local Assets = require("../Contracts/AssetManifest")
local Map = require("../Contracts/MapTypes")
local Save = require("../Contracts/SaveTypes")
local Battle = require("../Core/BlackSabbathBattle")

type Recruit = {
	companionId: Map.CompanionId,
	label: string,
	description: string,
	spriteKey: Assets.AssetKey?,
}

type Route = {
	waves: { [Map.ActOneNodeId]: { Battle.ActOpponent } },
	recruit: Recruit,
}

local routes: { [Save.Origin]: Route } = {
	Part1_Hamon = {
		waves = {
			F1 = {
				{ id = "ogre_brawler", spriteKey = "OgreBrawlerIdle", label = "Street Thug", jabLabel = "Street Jab", heavyLabel = "Heavy Hook" },
			},
			F2 = {
				{ id = "ogre_knifeman", spriteKey = "OgreKnifemanIdle", label = "Jack the Ripper", jabLabel = "Knife Jab", heavyLabel = "Bleeding Slash",
					hp = 52, jabPower = 8, heavyPower = 15, heavyStatus = "Bleed" },
			},
			D1 = {
				{ id = "ogre_lookout", spriteKey = "OgreLookoutIdle", label = "Ogre Street Lookout", jabLabel = "Street Jab", heavyLabel = "Rally Rush", hp = 30, jabPower = 6, heavyPower = 12 },
				{ id = "speedwagon", spriteKey = "CompanionIdle", label = "Speedwagon", jabLabel = "Street Counter", heavyLabel = "Blade Hat Toss", hp = 54, jabPower = 8, heavyPower = 16, enemyTier = "Miniboss" },
			},
		},
		recruit = { companionId = "speedwagon", label = "Speedwagon", description = "A streetwise ally from Ogre Street.", spriteKey = "CompanionIdle" },
	},
	Part3_Stand = {
		waves = {
			F1 = {
				{ id = "jail_thug", spriteKey = "JailThugIdle", label = "Stand-Awakened Jail Thug", jabLabel = "Stand Jab", heavyLabel = "Cell Rush" },
			},
			F2 = {
				{ id = "kakyoin", spriteKey = "KakyoinIdle", label = "Kakyoin", jabLabel = "Emerald Splash", jabVfxKey = "EmeraldSplash",
					heavyLabel = "Barrier Snare",
					hp = 52, jabPower = 8, heavyPower = 14, heavyStatus = "Stun" },
			},
			D1 = {
				{ id = "harbor_duelist", spriteKey = "HarborDuelistIdle", label = "Harbor Sword Duelist", jabLabel = "Blade Tap", heavyLabel = "Windup Lunge", hp = 30, jabPower = 6, heavyPower = 12 },
				{ id = "avdol", spriteKey = "AvdolIdle", label = "Avdol", jabLabel = "Flame Jab", heavyLabel = "Fire Lane", hp = 54, jabPower = 8, heavyPower = 16, enemyTier = "Miniboss" },
			},
		},
		recruit = { companionId = "avdol", label = "Avdol", description = "A Stand user who guided you through the Tiger Balm Garden spar.", spriteKey = "AvdolIdle" },
	},
}

-- Rare Enemy Stand Users. They show up as a bonus wave on Flag fights: always on
-- an origin's first two Act 1 Flags, then rarely (CampaignActBattle rolls it).
-- Keyed by story part; parts without Stand users have none.
export type RareStandUser = Battle.ActOpponent & { intro: string }

local function rare(id: string, label: string, standName: string, jab: string, heavy: string, intro: string,
	standId: string?, heavyStatus: ("Bleed" | "Stun")?, heavyBlockOnly: boolean?): RareStandUser
	local entry: RareStandUser = {
		id = "rare_" .. id, label = label .. " (" .. standName .. ")", jabLabel = jab, heavyLabel = heavy, intro = intro,
		standId = standId, heavyStatus = heavyStatus, heavyBlockOnly = heavyBlockOnly, enemyTier = "Miniboss", rare = true,
	}
	return entry
end

local rareStandUsers: { [number]: { RareStandUser } } = {
	[3] = {
		rare("ndoul", "N'Doul", "Geb", "Water Lash", "Geb: Sand Strike",
			"The sand ripples. A blind man listens for your footsteps.", nil, "Bleed", true),
		rare("hol_horse", "Hol Horse", "Emperor", "Quick Draw", "Emperor: Homing Bullet",
			"A cowboy tips his hat. The bullet he fires can turn corners.", "emperor", nil, true),
		rare("mariah", "Mariah", "Bastet", "Heel Kick", "Bastet: Magnet Pull",
			"An outlet in the wall hums. Touch it and metal won't let go.", nil, "Stun"),
	},
	[4] = {
		rare("akira", "Akira Otoishi", "Red Hot Chili Pepper", "Static Jab", "Chili Pepper: Overload",
			"The streetlights flicker. Someone is riding the power lines.", "red_hot_chili_pepper", "Stun"),
		rare("tamami", "Tamami Kobayashi", "The Lock", "Cheap Shot", "The Lock: Guilt Weight",
			"A smiling hustler blocks the alley. Guilt starts to feel heavy.", nil, "Stun"),
	},
	[5] = {
		rare("ghiaccio", "Ghiaccio", "White Album", "Ice Skate Slash", "White Album: Gently Weeps",
			"The road freezes over. A man in a suit of ice skates in.", "white_album", "Bleed", true),
	},
}

local firstClearYen: { [Map.ActOneNodeId]: number } = { F1 = 12, F2 = 18, D1 = 30 }

return table.freeze({ Routes = routes, FirstClearYen = firstClearYen, RareStandUsers = rareStandUsers })
