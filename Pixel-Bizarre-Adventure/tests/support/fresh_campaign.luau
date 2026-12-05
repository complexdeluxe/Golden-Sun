--!strict

local Campaign = require("../../src/shared/Core/CampaignSession")
local Appearance = require("../../src/shared/Contracts/CharacterAppearanceTypes")
local Combat = require("../../src/shared/Contracts/CombatTypes")
local Remote = require("../../src/shared/Contracts/RemoteContract")
local Save = require("../../src/shared/Contracts/SaveTypes")
local Progress = require("../../src/shared/Core/TutorialProgress")
local Tutorial = require("../../src/shared/Core/TutorialSession")

local function enter(store: Campaign.Store, campaign: typeof(Campaign.new(nil :: any, nil :: any, nil :: any)),
	userId: number, origin: Save.Origin, makeId: () -> string
)
	local tutorial = Tutorial.new({
		load = function(id)
			local raw, available = store.load(id)
			return if available then Progress.decode(raw) else nil
		end,
		update = function(id, transform)
			local rejection: Remote.ErrorCode? = nil
			local raw, available = store.update(id, function(previous)
				local updated, reason = transform(assert(Progress.decode(previous)))
				rejection = reason
				if not updated then return nil end
				local row = if type(previous) == "table" then table.clone(previous :: { [string]: unknown }) else {}
				row.version, row.tutorialCompleted, row.origin = updated.version, updated.tutorialCompleted, updated.origin
				return row
			end)
			if not available then return nil, "SaveUnavailable" end
			if raw == nil then return nil, rejection end
			return Progress.decode(raw), nil
		end,
	}, makeId)
	local opening = campaign.get(userId)
	assert(opening.ok and opening.snapshot.scene.kind == "Creator")
	local look: Appearance.Appearance = { skinToneId = "Tan", hairStyleId = "bald" }
	local appearance = campaign.submit(userId, {
		kind = "CommitAppearance", appearance = look,
		sessionId = opening.snapshot.sessionId, expectedRevision = opening.snapshot.revision,
	})
	assert(appearance.ok and appearance.snapshot.scene.kind == "Tutorial")
	local battle = tutorial.start(userId)
	assert(battle.ok)
	local view = battle.snapshot
	for _, move in ({ "HeavyStrike", "QuickStrike", "QuickStrike", "HeavyStrike" } :: { Combat.MoveId }) do
		local reply = tutorial.submit(userId, { battleId = view.battleId, expectedRevision = view.revision, moveId = move, targetId = "dario" })
		assert(reply.ok)
		view = reply.snapshot
	end
	assert(view.outcome == "Victory")
	assert(tutorial.choose(userId, { origin = origin }).ok)
	local hub = campaign.get(userId)
	assert(hub.ok and hub.snapshot.scene.kind == "Hub")
	return hub.snapshot
end

return enter
