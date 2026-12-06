--!strict

local Party = require("../src/server/PartyService")
local Remote = require("../src/shared/Contracts/RemoteContract")
local Attributes = require("../src/shared/Contracts/PlayerAttributes")

local now, sequence = 10, 0
local function makeId()
	sequence += 1
	return "id-" .. sequence
end
local party = Party.new(function() return now end, makeId, function(id) return id >= 1 and id <= 4 end)
assert(Attributes.Level == "PbaLevel" and Attributes.Guild == "PbaGuild")
assert(Remote.Party.SubmitPartyAction.name == "SubmitPartyAction" and Remote.Party.GetWorldBoss.name == "GetWorldBoss")
assert(party.apply(1, { kind = "Invite", targetId = 1 }))
assert(party.apply(1, { kind = "Invite", targetId = 5 }))
assert(not party.apply(1, { kind = "Invite", targetId = 2 }))
local invite = party.view(2).invites[1].id
assert(party.apply(3, { kind = "Accept", inviteId = invite }))
assert(not party.apply(2, { kind = "Decline", inviteId = invite }))
assert(party.apply(2, { kind = "Accept", inviteId = invite }))
now += 2
assert(not party.apply(1, { kind = "Invite", targetId = 2 }))
invite = party.view(2).invites[1].id
assert(not party.apply(2, { kind = "Accept", inviteId = invite }))
assert(party.view(2).hostId == 1 and #party.view(1).members == 2)
assert(party.apply(2, { kind = "Host", act = 1, nodeId = "F1", playOptionId = "F1:first" }))
assert(not party.apply(1, { kind = "Host", act = 1, nodeId = "F1", playOptionId = "F1:first" }))
local lobby = assert(party.view(1).lobby).id
assert(party.apply(3, { kind = "Join", lobbyId = lobby }))
assert(party.apply(1, { kind = "Launch" }))
assert(not party.apply(2, { kind = "Join", lobbyId = lobby }))
assert(not party.canEnter(2, lobby, 1, "F1", "F1:first"))
assert(not party.apply(1, { kind = "Launch" }))
assert(party.canEnter(2, lobby, 1, "F1", "F1:first"))
assert(not party.canEnter(2, lobby, 2, "F1", "F1:first"))
assert(not party.canEnter(2, lobby, 1, "F2", "F2:first"))
assert(not party.apply(2, { kind = "Leave" }))
assert(not party.canEnter(2, lobby, 1, "F1", "F1:first"))
party.disconnect(1)
assert(party.view(1).hostId == nil and party.view(2).hostId == nil)
assert(not party.apply(3, { kind = "Invite", targetId = 4 }))
now += 46
assert(#party.view(4).invites == 0)

local boss = Party.newWorldBoss(makeId, 1000, function() return 0.1 end)
local bossId = boss.view(1).id
boss.hit(1, 200)
boss.hit(2, 50)
boss.hit(3, 10)
boss.hit(4, 0)
assert(boss.view(2).hp == 740 and boss.view(2).damage == 50 and not boss.reward(1, bossId))
boss.hit(1, 900)
assert(boss.view(1).hp == 0 and boss.view(1).damage == 940)
assert(boss.reward(1, bossId) == "stand-disc:3" and boss.reward(2, bossId) == "stand-disc:3")
assert(boss.reward(3, bossId) == "hamon-catalyst" and not boss.reward(4, bossId))
assert(not boss.reward(1, "other-encounter"))
boss.hit(2, 1000)
assert(boss.view(2).damage == 50)
boss.acknowledge(2, bossId)
assert(not boss.reward(2, bossId) and boss.view(2).rewardItemId == nil)

print("PASS: server party invites, lobby authorization, and World Boss contribution tiers")
