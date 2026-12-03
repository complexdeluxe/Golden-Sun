--!strict
-- Verifies Castle boss names, two-phase boss metadata, Part 5 hidden
-- silhouette, Dungeon Miniboss tags, and the simultaneous Bruford + Tarkus fight.

local ActBattle = require("../src/shared/Core/CampaignActBattle")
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
	"Part1_Hamon", 25, STOCK, 10, 0, nil, rng(), clock()
)
-- Clear wave 1 (approach enemy).
local snap = ActBattle.snapshot(d3)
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
local enemies = {}
for _, actor in snap.actors do
	if actor.team == "Enemy" then table.insert(enemies, actor) end
end
assert(#enemies == 2, `Expected 2 simultaneous enemies in Part 1 D3, got {#enemies}`)
assert(enemies[1].displayName == "Bruford" and enemies[1].enemyTier == "Miniboss", "Expected Bruford Miniboss")
assert(enemies[2].displayName == "Tarkus" and enemies[2].enemyTier == "Miniboss", "Expected Tarkus Miniboss")
assert(#snap.enemyIntents == 2, "Expected intents for both Bruford and Tarkus")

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

print("PASS: combat_bosses_duo")
