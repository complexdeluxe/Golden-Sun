--!strict
-- The Raining Carriage Crash tutorial on the current combat rules.
--
-- It is an Act fight in all but name: BlackSabbathBattle's act encounter
-- (the compact HUD's turn order, Primary / Secondary slots, QTE rings, belt,
-- Resolve and Finisher) at level 1, with two waves: Dario Brando, then his
-- wife. There is no companion and no Retreat. The snapshot is an
-- ActBattleSnapshot, so the client draws it with CombatHudV2 like any Act
-- fight.
--
-- TutorialSession runs it on the server; the client's mock tutorial server
-- runs the same module offline.

local Battle = require("./BlackSabbathBattle")
local Combat = require("../Contracts/CombatTypes")
local Map = require("../Contracts/MapTypes")
local Remote = require("../Contracts/RemoteContract")
local Encounter = require("../Data/TutorialEncounter")

export type Fight = {
	id: string,
	battle: Battle.State,
	waves: { Battle.ActOpponent },
	waveIndex: number,
	wifeJoined: boolean,
	sprites: { [string]: string },
}

export type Command =
	{ kind: "Get", request: Remote.GetActBattleSnapshotRequest }
	| { kind: "Primary", request: Remote.ActBattlePrimaryRequest }
	| { kind: "Secondary", request: Remote.ActBattleSecondaryRequest }
	| { kind: "Check", request: Remote.ActBattleQteCheckRequest }
	| { kind: "Mode", request: Remote.ActBattleQteModeRequest }

local NO_RETREAT: Combat.ActionLegality = { canUse = false, disabledReason = "There's no running from this one." }

local TutorialFight = {}

function TutorialFight.new(id: string, random: () -> number, clock: () -> number): Fight
	local setup = Encounter.Fight
	local waves: { Battle.ActOpponent } = {}
	local sprites: { [string]: string } = {}
	for _, wave in setup.waves do
		table.insert(waves, {
			id = wave.id, label = wave.label, jabLabel = wave.jabLabel, heavyLabel = wave.heavyLabel,
			hp = wave.hp, jabPower = wave.jabPower, heavyPower = wave.heavyPower,
		})
		sprites[wave.id] = wave.spriteKey
	end
	local stock: { [Combat.BeltItemId]: number } = {}
	for item, count in setup.stock do
		stock[item :: Combat.BeltItemId] = count
	end
	return {
		id = id,
		waves = waves,
		waveIndex = 1,
		wifeJoined = false,
		sprites = sprites,
		battle = Battle.newActEncounter(id, {
			level = setup.level, act = 1, opponent = waves[1], stock = stock, physicalBonus = 0, focus = 0,
		}, random, clock),
	}
end

function TutorialFight.snapshot(fight: Fight): Map.ActBattleSnapshot
	local snapshot = Battle.hudSnapshot(fight.battle) :: Map.ActBattleSnapshot
	for _, actor in snapshot.actors do
		local key = fight.sprites[actor.id]
		if key then
			actor.spriteKey = key :: any
		end
	end
	snapshot.encounterId = fight.id .. ":Tutorial"
	snapshot.stageTag = "Neutral"
	snapshot.stageAssetKey = Encounter.Fight.stageAssetKey
	snapshot.waveIndex, snapshot.waveCount = 1, 1
	snapshot.outcome = fight.battle.outcome
	snapshot.retreatLegality = NO_RETREAT
	return snapshot
end

local function checkReinforcement(fight: Fight)
	if fight.wifeJoined or #fight.waves < 2 then return end
	local battle = fight.battle
	local dario = battle.actors["dario"]
	if not dario then return end
	-- When Dario drops to <= 50% HP (or falls), his wife jumps into the front rank
	-- and pushes Dario to the back rank.
	if dario.view.hp <= math.floor(dario.view.maxHp * 0.5) then
		fight.wifeJoined = true
		Battle.addReinforcement(battle, fight.waves[2], true)
	end
end

function TutorialFight.apply(fight: Fight, command: Command): Remote.ActBattleResponse
	local battle = fight.battle
	local reply: Remote.SandboxResponse? = nil
	if battle.outcome == "InProgress" then
		if command.kind == "Primary" then
			reply = Battle.submitPrimary(battle, command.request)
		elseif command.kind == "Secondary" then
			local request = command.request
			if request.kind == "Retreat" then
				return { ok = false, code = "IllegalAction", message = NO_RETREAT.disabledReason :: string, snapshot = TutorialFight.snapshot(fight) }
			end
			reply = Battle.submitSecondary(battle, request)
		elseif command.kind == "Check" then
			reply = Battle.submitCheck(battle, command.request)
		elseif command.kind == "Mode" then
			reply = Battle.setQteMode(battle, command.request)
		end
	end
	checkReinforcement(fight)
	local snapshot = TutorialFight.snapshot(fight)
	if reply and not reply.ok and snapshot.outcome == "InProgress" then
		return { ok = false, code = reply.code, message = reply.message, snapshot = snapshot }
	end
	return { ok = true, snapshot = snapshot }
end

function TutorialFight.nextDeadline(fight: Fight): number?
	return Battle.nextDeadline(fight.battle)
end

function TutorialFight.expireChecks(fight: Fight): boolean
	local changed = Battle.expireChecks(fight.battle)
	if changed then
		checkReinforcement(fight)
	end
	return changed
end

return table.freeze(TutorialFight)
