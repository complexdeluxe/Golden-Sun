--!strict
-- Companions fight on their own with their Stand-named skills: heals for the
-- most hurt ally, area skills on groups, and HP-based single targets.

local Battle = require("../src/shared/Core/BlackSabbathBattle")
local Companions = require("../src/shared/Data/CompanionCatalog")
local MoveCatalog = require("../src/shared/Data/MoveCatalogData")
local Combat = require("../src/shared/Contracts/CombatTypes")
local Remote = require("../src/shared/Contracts/RemoteContract")

local function check(name: string, run: () -> ())
	run()
	print("PASS " .. name)
end

local now, roll = 0, 0.5

local function foe(id: string, hp: number?): Battle.ActOpponent
	return { id = id, label = "Foe " .. id, jabLabel = "Jab", heavyLabel = "Haymaker", hp = hp or 300, jabPower = 6, heavyPower = 10 }
end

local function fight(companionId: string, foes: { Battle.ActOpponent }?): Battle.State
	now, roll = 0, 0.5
	local entry = assert(Companions.ById[companionId])
	local group = foes or { foe("a") }
	local state = Battle.newActEncounter("ally", {
		level = 10, act = 1, opponent = group[1], opponents = group, stock = {}, physicalBonus = 0, focus = 0,
		playerMoves = MoveCatalog.Universal,
		companion = { label = entry.label, companionId = entry.id, hpScale = entry.hpScale, powerScale = entry.powerScale, speed = entry.speed },
	}, function() return roll end, function() return now end)
	-- AutoGood keeps the defence rings out of these checks.
	local reply = Battle.setQteMode(state, { battleId = state.id, expectedRevision = state.revision, qteMode = "AutoGood" })
	assert(reply.ok)
	return state
end

local function ok(reply: Remote.SandboxResponse): Combat.SandboxSnapshot
	assert(reply.ok, if reply.ok then "" else reply.message)
	return reply.snapshot
end

local function strike(state: Battle.State, target: string): Combat.SandboxSnapshot
	return ok(Battle.submitPrimary(state, {
		battleId = state.id, expectedRevision = state.revision, actorId = "player", slot = "Primary",
		moveId = "BasicStrike", targetId = target,
	}))
end

local function plan(state: Battle.State): Battle.CompanionPlan
	return assert(Battle.planCompanionTurn(state, state.actors.companion))
end

check("every companion has named skills with unique ids", function()
	local seen: { [string]: boolean } = {}
	for _, entry in Companions.List do
		assert(#entry.abilities >= 2, entry.label .. " needs at least two skills")
		for _, ability in entry.abilities do
			assert(not seen[ability.id], "duplicate skill id " .. ability.id)
			seen[ability.id] = true
			assert(ability.cooldown >= 1 and (ability.power > 0 or ability.heal ~= nil))
		end
	end
	local avdol = assert(Companions.ById.avdol)
	local names: { string } = {}
	for _, ability in avdol.abilities do table.insert(names, ability.name) end
	assert(table.find(names, "Crossfire Hurricane") and table.find(names, "Red Bind"), "Avdol fights with Magician's Red moves")
	assert(Companions.ByLabel.Avdol == avdol)
end)

check("the companion plays its own turn on the server", function()
	local state = fight("avdol")
	local snapshot = strike(state, "a")
	assert(snapshot.activeActorId == "player", "the companion never waits on the client")
	local used: string? = nil
	for _, event in snapshot.log do
		if event.kind == "Action" and event.actorId == "companion" then used = event.moveId end
	end
	assert(used == "magicians_red_crossfire", `expected Crossfire Hurricane, got {used}`)
	-- Crossfire is on cooldown next turn, so Red Bind or a strike follows.
	snapshot = strike(state, "a")
	local second: string? = nil
	for _, event in snapshot.log do
		if event.kind == "Action" and event.actorId == "companion" then second = event.moveId end
	end
	assert(second ~= "magicians_red_crossfire", "cooldowns hold")
end)

check("Aggressive hits the lowest-HP foe, other tactics the highest", function()
	local state = fight("hired_assassin", { foe("a", 300), foe("b", 300) })
	state.actors.a.view.hp = 50
	state.actors.companion.readyTurnByMove.assassin_covering_fire = 99
	state.tactic = "Aggressive"
	local aggressive = plan(state)
	assert(aggressive.skill.id == "assassin_point_blank" and aggressive.targetIds[1] == "a")
	state.tactic = "Defensive"
	assert(plan(state).targetIds[1] == "b")
end)

check("area skills fire on groups", function()
	local state = fight("avdol", { foe("a"), foe("b") })
	local group = plan(state)
	assert(group.skill.id == "magicians_red_crossfire_special" and #group.targetIds == 2)
	local single = fight("avdol")
	assert(plan(single).skill.id == "magicians_red_crossfire")
end)

check("heals go to the most hurt ally", function()
	local state = fight("speedwagon")
	local player = state.actors.player.view
	player.hp = math.floor(player.maxHp * 0.3)
	local heal = plan(state)
	assert(heal.skill.id == "speedwagon_cool_aid" and heal.targetIds[1] == "player")
	local before = player.hp
	strike(state, "a")
	assert(player.hp > before, "Speedwagon patches the player up")
	-- Support heals earlier.
	local support = fight("speedwagon")
	support.tactic = "Support"
	support.actors.player.view.hp = math.floor(support.actors.player.view.maxHp * 0.6)
	assert(plan(support).skill.id == "speedwagon_cool_aid")
	support.tactic = "Aggressive"
	assert(plan(support).skill.id ~= "speedwagon_cool_aid")
end)

check("freeze skills cancel the foe's next attack", function()
	local state = fight("avdol")
	state.actors.companion.readyTurnByMove.magicians_red_crossfire = 99
	assert(plan(state).skill.id == "magicians_red_red_bind")
	local snapshot = strike(state, "a")
	local frozen = false
	for _, event in snapshot.log do
		if event.kind == "Status" and string.find(event.message, "frozen", 1, true) then frozen = true end
	end
	assert(frozen)
end)

check("The Hand's Erasure ignores defence", function()
	local state = fight("okuyasu")
	state.actors.a.defense = 255
	state.actors.a.view.isDefending = true
	local before = state.actors.a.view.hp
	local snapshot = strike(state, "a")
	local erased = 0
	for _, event in snapshot.log do
		if event.kind == "Damage" and event.moveId == "the_hand_erasure" then erased = event.amount or 0 end
	end
	assert(erased > 0 and before > state.actors.a.view.hp)
	local guarded = fight("okuyasu")
	guarded.actors.companion.readyTurnByMove.the_hand_erasure = 99
	guarded.actors.companion.readyTurnByMove.the_hand_space_pull = 99
	guarded.actors.a.defense = 255
	guarded.actors.a.view.isDefending = true
	local plain = strike(guarded, "a")
	local strikeDamage = 0
	for _, event in plain.log do
		if event.kind == "Damage" and event.moveId == "CompanionStrike" then strikeDamage = event.amount or 0 end
	end
	assert(erased > strikeDamage, `erasure {erased} should beat a guarded strike {strikeDamage}`)
end)

print("Companion skills and AI passed")
