--!strict
-- Randomized grunt squads (R6 looks + playable Stands) and Rare Enemy Stand
-- User encounters on Flag fights.

local ActBattle = require("../src/shared/Core/CampaignActBattle")
local Battle = require("../src/shared/Core/BlackSabbathBattle")
local BuildCatalog = require("../src/shared/Data/BuildCatalogData")
local Starter = require("../src/shared/Data/CampaignStarter")
local Appearance = require("../src/shared/Contracts/CharacterAppearanceTypes")

local function check(name: string, run: () -> ())
	run()
	print("PASS " .. name)
end

local function rng(seed: number): () -> number
	local value = seed
	return function()
		value = (value * 1103515245 + 12345) % 2147483648
		return value / 2147483648
	end
end

local function clock(): number return 0 end

local function hairIds(): { string }
	local ids: { string } = {}
	for _, style in Starter.Catalog.hairStyles do table.insert(ids, style.id) end
	return ids
end

check("grunt squads get random R6 looks and playable Stands from Part 3 on", function()
	local squad = ActBattle.gruntSquad(rng(7), { storyPart = 3, act = 2, count = 4, idPrefix = "g", labels = { "Prison Guard" } })
	assert(#squad == 4)
	local ids: { [string]: boolean } = {}
	local looks: { [string]: boolean } = {}
	for _, grunt in squad do
		assert(not ids[grunt.id]); ids[grunt.id] = true
		local look = assert(grunt.appearance)
		assert(table.find(Appearance.SkinTones, look.skinToneId :: any) and table.find(hairIds(), look.hairStyleId))
		looks[look.skinToneId .. look.hairStyleId .. (look.hairColorHex or "")] = true
		local stand = assert(BuildCatalog.StandsById[assert(grunt.standId)])
		assert(stand.sheetKey ~= nil and (stand :: any).playable ~= false and grunt.standSpriteKey == stand.sheetKey)
		assert(string.find(grunt.label, "Prison Guard (", 1, true) and string.find(grunt.jabLabel, stand.name, 1, true))
	end
	local distinct = 0
	for _ in looks do distinct += 1 end
	assert(distinct >= 2, "looks should vary")
	for _, stand in ActBattle.gruntStands(3) do assert(stand.sheetKey and (stand :: any).playable ~= false) end

	local hamon = ActBattle.gruntSquad(rng(3), { storyPart = 1, act = 1, count = 2, idPrefix = "h" })
	for _, grunt in hamon do assert(grunt.appearance and grunt.standId == nil and grunt.label == "Thug") end
end)

check("rare Stand Users: always when guaranteed, rarely otherwise", function()
	local guaranteed, intro = ActBattle.rollRareEncounter(function() return 0.5 end, 3, 1, true)
	local rare = assert(guaranteed)
	assert(rare.rare and rare.enemyTier == "Miniboss" and intro and #intro > 0 and rare.appearance)
	local missed = ActBattle.rollRareEncounter(function() return 0.5 end, 3, 1, false)
	assert(missed == nil)
	local lucky = ActBattle.rollRareEncounter(function() return 0.01 end, 3, 1, false)
	assert(lucky and lucky.rare)
	assert(ActBattle.rollRareEncounter(function() return 0 end, 1, 1, true) == nil, "Part 1 has no Stand users")
	-- N'Doul is in Part 3's pool, and Geb's strike can only be blocked.
	local ndoul = ActBattle.rollRareEncounter(function() return 0 end, 3, 1, true)
	assert(ndoul and string.find(ndoul.label, "N'Doul", 1, true) and ndoul.heavyBlockOnly == true)
end)

check("Part 3's first Flag ends with a rare wave; a replay usually doesn't", function()
	local first = ActBattle.new({ battleId = "p3-f1", nodeId = "F1", mode = "FirstClear", act = 1 },
		"Part3_Stand", 1, {}, 0, 0, nil, function() return 0.5 end, clock)
	assert(#first.waves == 2 and first.waves[2][1].rare)
	assert(ActBattle.snapshot(first).waveCount == 2)
	local replay = ActBattle.new({ battleId = "p3-f1r", nodeId = "F1", mode = "Replay", act = 1 },
		"Part3_Stand", 1, {}, 0, 0, nil, function() return 0.5 end, clock)
	assert(#replay.waves == 1)
	local hamon = ActBattle.new({ battleId = "p1-f1", nodeId = "F1", mode = "FirstClear", act = 1 },
		"Part1_Hamon", 1, {}, 0, 0, nil, function() return 0.5 end, clock)
	assert(#hamon.waves == 1)
end)

check("the rare wave enters with its intro and a block-only heavy", function()
	local fight = ActBattle.new({ battleId = "p3-f2", nodeId = "F2", mode = "FirstClear", act = 1 },
		"Part3_Stand", 1, {}, 0, 0, nil, function() return 0 end, clock)
	local rare = fight.waves[#fight.waves][1]
	assert(rare.heavyBlockOnly)
	-- Skip to the rare wave.
	for _, id in fight.battle.enemyIds do fight.battle.actors[id].view.hp = 0 end
	fight.battle.outcome = "Victory"
	fight.waveIndex = #fight.waves - 1
	local snapshot = ActBattle.apply(fight, { kind = "Get", request = { battleId = "p3-f2" } })
	assert(snapshot.ok)
	local intro = false
	for _, event in snapshot.snapshot.log do
		if event.kind == "Status" and string.find(event.message, "RARE STAND USER!", 1, true) then intro = true end
	end
	assert(intro, "the rare wave announces itself")
	assert(snapshot.snapshot.actors[2].rare == true and snapshot.snapshot.actors[2].appearance ~= nil)
	-- Its heavy windup carries blockOnly onto the intent.
	local sawBlockOnly = false
	for _ = 1, 6 do
		for _, intent in fight.battle.intents do
			if intent.blockOnly then sawBlockOnly = true end
		end
		if sawBlockOnly then break end
		local state = fight.battle
		Battle.setQteMode(state, { battleId = state.id, expectedRevision = state.revision, qteMode = "AutoGood" })
		Battle.submitSecondary(state, { battleId = state.id, expectedRevision = state.revision, actorId = "player", kind = "EndTurn" })
		Battle.submitPrimary(state, {
			battleId = state.id, expectedRevision = state.revision, actorId = "player", slot = "Primary", moveId = "Defend", targetId = "player",
		})
	end
	assert(sawBlockOnly)
end)

check("later Flags draw randomized grunts beside the named foe", function()
	local fight = ActBattle.new({ battleId = "p3-a2", nodeId = "F1", mode = "FirstClear", act = 2 },
		"Part3_Stand", 12, {}, 0, 0, nil, rng(11), clock)
	local wave = fight.waves[1]
	local grunts = 0
	for i = 2, #wave do
		if wave[i].appearance then grunts += 1 end
	end
	assert(grunts >= 1, "expected randomized grunts")
end)

print("Randomized grunts and rare Stand User encounters passed")
