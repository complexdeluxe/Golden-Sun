--!strict
-- Verifies Castle boss names, two-phase boss metadata, Part 5 hidden
-- silhouette, Dungeon Miniboss tags, and the simultaneous Bruford + Tarkus fight.

local ActBattle = require("../src/shared/Core/CampaignActBattle")
local Combat = require("../src/shared/Contracts/CombatTypes")
local Remote = require("../src/shared/Contracts/RemoteContract")
local Loadout = require("../src/shared/Core/LoadoutValidator")
local Parts = require("../src/shared/Data/CampaignPartsData")

local function rng(): () -> number
	local seed = 7
	return function()
		seed = (seed * 1103515245 + 12345) % 2147483648
		return seed / 2147483648
	end
end

local function clock(): () -> number
	local t = 100
	return function()
		t += 0.1
		return t
	end
end

local STOCK = { MineralWater = 2 }

-- 1. Verify all 5 Castle boss names and metadata.
local expectedBosses = {
	[1] = { name = "DIO, The Ice Devil", hidden = false },
	[2] = { name = "Kars, The Thousand Blades", hidden = false },
	[3] = { name = "DIO & The World", hidden = false },
	[4] = { name = "Yoshikage Kira, The Salaryman", hidden = false },
	[5] = { name = "The Boss of Passione", hidden = true },
}

for partNum, want in expectedBosses do
	local castle = Parts.Parts[partNum].nodes[#Parts.Parts[partNum].nodes]
	assert(castle.kind == "Castle", `Part {partNum} final node should be Castle`)
	assert(castle.opponent == want.name, `Part {partNum} boss mismatch: {castle.opponent}`)

	local fight = ActBattle.new(
		{ battleId = `boss-{partNum}`, nodeId = "Castle", mode = "FirstClear", act = partNum },
		"Part1_Hamon", 20, STOCK, 0, 0, nil, rng(), clock()
	)
	local snap = ActBattle.snapshot(fight)
	assert(snap.bossPhase == 1 and snap.bossPhaseCount == 2, `Part {partNum} boss phase metadata missing`)
	local boss = snap.actors[2]
	assert(boss and boss.team == "Enemy", `Part {partNum} boss actor missing`)
	assert(boss.displayName == want.name, `Part {partNum} actor name mismatch: {boss.displayName}`)
	assert(boss.enemyTier == "Boss", `Part {partNum} boss enemyTier should be Boss`)
	assert((boss.silhouette == true) == want.hidden, `Part {partNum} silhouette flag mismatch`)
end

-- 2. Verify Part 1 D3 spawns Bruford AND Tarkus together as twin Minibosses.
local d3 = ActBattle.new(
	{ battleId = "p1-d3", nodeId = "D3", mode = "FirstClear", act = 1 },
	"Part1_Hamon", 25, STOCK, 10, 0, nil, rng(), clock(), nil, Loadout.battleMoves({ slotMoveIds = { "BasicStrike" } })
)
-- Clear wave 1 (approach enemy). AutoGood keeps the defence rings out of this headless run.
local snap = assert(ActBattle.apply(d3, { kind = "Mode", request = {
	battleId = "p1-d3", expectedRevision = ActBattle.snapshot(d3).revision, qteMode = "AutoGood",
} }).snapshot)
assert(snap.waveIndex == 1 and snap.waveCount == 2)
for _ = 1, 60 do
	if snap.waveIndex == 2 then break end
	local targetId = snap.actors[2].id
	local reply = ActBattle.apply(d3, { kind = "Primary", request = {
		battleId = "p1-d3", expectedRevision = snap.revision, actorId = assert(snap.activeActorId),
		slot = "Primary", moveId = "BasicStrike", targetId = targetId,
	} })
	assert(reply.ok)
	snap = reply.snapshot
end

assert(snap.waveIndex == 2 and snap.outcome == "InProgress", "Expected D3 wave 2 to start")
local enemies: { Combat.SandboxActorState } = {}
for _, actor in snap.actors do
	if actor.team == "Enemy" then enemies[#enemies + 1] = actor end
end
assert(#enemies == 2, `Expected 2 simultaneous enemies in Part 1 D3, got {#enemies}`)
assert(enemies[1].displayName == "Bruford" and enemies[1].enemyTier == "Miniboss", "Expected Bruford Miniboss")
assert(enemies[2].displayName == "Tarkus" and enemies[2].enemyTier == "Miniboss", "Expected Tarkus Miniboss")
assert(#snap.enemyIntents == 2, "Expected intents for both Bruford and Tarkus")
for _, option in snap.primaryOptions do
	assert(option.moveId == "BasicStrike" or option.moveId == "Defend", "Unequipped move leaked into the duo fight")
	if option.moveId == "BasicStrike" then assert(#option.targets == 2, "Equipped move must offer both living foes") end
end

-- Defeat Bruford first; battle must stay InProgress while Tarkus lives.
for _ = 1, 60 do
	local bruford = nil
	for _, actor in snap.actors do
		if actor.id == "bruford" then bruford = actor end
	end
	if bruford and bruford.hp == 0 then break end
	local reply = ActBattle.apply(d3, { kind = "Primary", request = {
		battleId = "p1-d3", expectedRevision = snap.revision, actorId = assert(snap.activeActorId),
		slot = "Primary", moveId = "BasicStrike", targetId = "bruford",
	} })
	assert(reply.ok)
	snap = reply.snapshot
end
assert(snap.outcome == "InProgress", "Battle should continue while Tarkus is still alive")

-- Attacking defeated Bruford must be rejected.
local illegal = ActBattle.apply(d3, { kind = "Primary", request = {
	battleId = "p1-d3", expectedRevision = snap.revision, actorId = assert(snap.activeActorId),
	slot = "Primary", moveId = "BasicStrike", targetId = "bruford",
} })
assert(not illegal.ok, "Attacking defeated enemy should be rejected")

-- Defeat Tarkus to win the dungeon.
for _ = 1, 60 do
	if snap.outcome ~= "InProgress" then break end
	local reply = ActBattle.apply(d3, { kind = "Primary", request = {
		battleId = "p1-d3", expectedRevision = snap.revision, actorId = assert(snap.activeActorId),
		slot = "Primary", moveId = "BasicStrike", targetId = "tarkus",
	} })
	assert(reply.ok)
	snap = reply.snapshot
end
assert(snap.outcome == "Victory", "Expected Victory after both Bruford and Tarkus fall")

-- Schoolyard's actual Kakyoin encounter publishes the cue at resolution for
-- the same actor and target whether the volley connects or is dodged.
local function checkEmeraldSplash(randomValue: number, expectedKind: "Damage" | "Dodged")
	local fight = ActBattle.new(
		{ battleId = "schoolyard", nodeId = "F2", mode = "FirstClear", act = 1 },
		"Part3_Stand", 2, { SmokePellet = 1 }, 0, 0, nil, function() return randomValue end, clock()
	)
	local current = assert(ActBattle.apply(fight, { kind = "Mode", request = {
		battleId = "schoolyard", expectedRevision = ActBattle.snapshot(fight).revision, qteMode = "AutoGood",
	} }).snapshot)
	if expectedKind == "Dodged" then
		local useSmoke: Remote.SandboxSecondaryRequest = {
			kind = "UseBeltItem", battleId = current.battleId, expectedRevision = current.revision,
			actorId = current.playerActorId, targetId = current.playerActorId, itemId = "SmokePellet" :: Combat.BeltItemId,
		}
		local smoke = ActBattle.apply(fight, { kind = "Secondary", request = useSmoke })
		assert(smoke.ok)
		current = smoke.snapshot
	end
	local reply = ActBattle.apply(fight, { kind = "Primary", request = {
		battleId = current.battleId, expectedRevision = current.revision, actorId = assert(current.activeActorId),
		slot = "Primary", moveId = "Defend", targetId = current.playerActorId,
	} })
	assert(reply.ok)
	local cues = 0
	for _, event in reply.snapshot.log do
		if event.vfxKey == "EmeraldSplash" then
			assert(event.kind == expectedKind and event.actorId == "kakyoin" and event.targetId == current.playerActorId)
			cues += 1
		end
	end
	assert(cues == 1, "Expected one Emerald Splash cue for Kakyoin's volley")
end

checkEmeraldSplash(0, "Damage")
checkEmeraldSplash(0.9999, "Dodged")

print("PASS: combat_bosses_duo")
