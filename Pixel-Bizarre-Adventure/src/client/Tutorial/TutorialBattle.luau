--!strict
-- Runs the tutorial fight on the compact combat HUD (CombatHudV2), the same
-- screen as every Act fight, over the tutorial's fight routes.
--
--   * The HUD opens with its chrome hidden: only the stage and fighters show,
--     so the intro cutscene can reveal them. introduceChrome() brings the
--     dock, plates and corners in.
--   * Newest revision wins; a lost reply resyncs with GetTutorialFightSnapshot.
--   * A defeat shows RETRY, which starts a fresh fight.
--   * waitForWin() yields until the last wave falls and the server has saved
--     the clear (tutorialCompleted).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MapTypes = require(ReplicatedStorage.Shared.Contracts.MapTypes)
local RemoteContract = require(ReplicatedStorage.Shared.Contracts.RemoteContract)
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local CombatHudV2 = require(script.Parent.Parent.Battle.CombatHudV2)
local ClientSettings = require(script.Parent.Parent.Settings.ClientSettings)
local TutorialConnection = require(script.Parent.TutorialConnection)

type Snapshot = MapTypes.ActBattleSnapshot
type Response = RemoteContract.TutorialFightResponse

local START_ATTEMPTS = 5
local START_RETRY_SECONDS = 2
local SAVE_RETRY_SECONDS = 2

export type Options = {
	appearance: AppearanceTypes.Appearance?,
	appearanceSprites: AppearanceTypes.AppearanceSprites?,
}

export type TutorialBattle = {
	-- Yields until the first snapshot is on screen.
	waitUntilReady: () -> (),
	introduceChrome: () -> (),
	hideChrome: (animated: boolean?) -> (),
	waitForWin: () -> (),
	destroy: () -> (),
}

local TutorialBattle = {}

function TutorialBattle.open(screenGui: ScreenGui, connection: TutorialConnection.Connection, options: Options): TutorialBattle
	local snapshot: Snapshot? = nil
	local busy = false
	local closed = false
	local won = false
	local ready = Instance.new("BindableEvent")
	local winEvent = Instance.new("BindableEvent")
	local isReady = false
	local savingWin = false
	local view: CombatHudV2.CombatHudV2

	local function actingId(current: Snapshot): string
		return current.activeActorId or current.playerActorId
	end

	local apply: (response: Response) -> ()

	local function accept(incoming: Snapshot)
		if closed then
			return
		end
		local current = snapshot
		if current and current.battleId == incoming.battleId and incoming.revision < current.revision then
			return
		end
		snapshot = incoming
		view:render(incoming :: any)
		if incoming.outcome == "Victory" then
			view:setOutcomeNote("The Brandos back off.", nil)
		elseif incoming.outcome == "Defeat" then
			view:setOutcomeNote("Dario laughs. Get back up!", "RETRY")
		else
			view:setOutcomeNote(nil, nil)
		end
		if not isReady then
			isReady = true
			ready:Fire()
		end
	end

	-- The final Victory must be saved before the story moves on.
	local function settleWin(profileSaved: boolean)
		if won or closed then
			return
		end
		if profileSaved then
			won = true
			winEvent:Fire()
			return
		end
		if savingWin then
			return
		end
		savingWin = true
		task.delay(SAVE_RETRY_SECONDS, function()
			savingWin = false
			if not closed and not won then
				apply(connection.startFight())
			end
		end)
	end

	local function resync()
		local current = snapshot
		if not current or closed then
			return
		end
		apply(connection.getFight(current.battleId))
	end

	function apply(response: Response)
		if closed then
			return
		end
		local raw = response :: any
		if raw.lost then
			view:toast(raw.message)
			task.delay(1, resync)
			return
		end
		if response.ok == true then
			accept(response.snapshot)
			if response.snapshot.outcome == "Victory" then
				settleWin(response.profile.tutorialCompleted)
			end
		else
			view:toast(raw.message)
			if raw.snapshot then
				accept(raw.snapshot)
				if raw.snapshot.outcome == "Victory" then
					settleWin(false)
				end
			end
		end
	end

	local function request(work: (current: Snapshot) -> Response)
		local current = snapshot
		if busy or closed or not current then
			return
		end
		busy = true
		view:setBusy(true)
		local response = work(current)
		busy = false
		if not closed then
			view:setBusy(false)
		end
		apply(response)
	end

	view = CombatHudV2.new(screenGui, {
		onPrimary = function(option, targetId)
			request(function(current)
				return connection.submitPrimary({
					battleId = current.battleId, expectedRevision = current.revision, actorId = actingId(current),
					slot = option.slot, moveId = option.moveId, targetId = targetId,
				})
			end)
		end,
		onBeltItem = function(itemId, targetId)
			request(function(current)
				return connection.submitSecondary({
					battleId = current.battleId, expectedRevision = current.revision, kind = "UseBeltItem",
					actorId = actingId(current), itemId = itemId, targetId = targetId,
				})
			end)
		end,
		onTactic = function(_mode)
			-- No companion in the tutorial.
		end,
		onRedirect = function(_intentId, _recipientId)
			-- No companion in the tutorial.
		end,
		onEndTurn = function()
			request(function(current)
				return connection.submitSecondary({
					battleId = current.battleId, expectedRevision = current.revision, kind = "EndTurn", actorId = actingId(current),
				})
			end)
		end,
		onQteMode = function(mode)
			request(function(current)
				return connection.setQteMode({ battleId = current.battleId, expectedRevision = current.revision, qteMode = mode })
			end)
		end,
		onQteInput = function(challengeId, checkIndex, input)
			request(function(current)
				return connection.submitQteCheck({
					battleId = current.battleId, challengeId = challengeId, checkIndex = checkIndex, input = input,
				})
			end)
		end,
		onRestart = function()
			-- RETRY after a defeat: a fresh fight.
			request(function(current)
				return connection.restartFight(current.battleId, current.revision)
			end)
		end,
		playerAppearance = options.appearance,
		playerSprites = options.appearanceSprites,
	})
	view:setMock(connection.isMock)
	view:hideChrome(false)
	local stopListening = connection.onFightChanged(accept)

	task.spawn(function()
		local attempt = 0
		while not closed and not isReady do
			attempt += 1
			local response = connection.startFight()
			if closed then
				return
			end
			if response.ok == true or (response :: any).snapshot then
				apply(response)
				-- Switch a fresh fight to the player's saved QTE mode once.
				local current = snapshot
				local preferred = ClientSettings.get().qteMode
				if current and current.qteMode ~= preferred and current.outcome == "InProgress" and not current.qtePrompt then
					request(function(live)
						return connection.setQteMode({ battleId = live.battleId, expectedRevision = live.revision, qteMode = preferred })
					end)
				end
				return
			end
			if attempt == START_ATTEMPTS then
				warn("[PBA] The tutorial fight could not start. Retrying...")
				view:toast("Reconnecting to tutorial fight...")
			end
			task.wait(if attempt < START_ATTEMPTS then START_RETRY_SECONDS else 3)
		end
	end)

	return {
		waitUntilReady = function()
			if not isReady then
				ready.Event:Wait()
			end
		end,
		introduceChrome = function()
			view:introduceChrome()
		end,
		hideChrome = function(animated: boolean?)
			view:hideChrome(animated)
		end,
		waitForWin = function()
			if not won then
				winEvent.Event:Wait()
			end
		end,
		destroy = function()
			if closed then
				return
			end
			closed = true
			stopListening()
			view:destroy()
			ready:Destroy()
			winEvent:Destroy()
		end,
	}
end

return TutorialBattle
