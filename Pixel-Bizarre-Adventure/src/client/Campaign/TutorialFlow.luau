--!strict
-- The campaign's Tutorial and OriginSelect scenes.
--
-- Tutorial, the Raining Carriage Crash, on the current combat rules:
--   1. Rain on black. Lightning, a flash, and the crashed carriage fades in
--      with nobody in sight.
--   2. Dialogue: Dario Brando loots the carriage, the player calls out, his
--      wife spots the player, Dario says he'll handle it.
--   3. A second lightning strike reveals the fight (the combat HUD's stage and
--      fighters), then the HUD slides in like the title's slot cards.
--   4. The fight: Dario, then his wife as wave 2 (TutorialBattle).
--   5. After the win the Brandos run off. George Joestar thanks the player and
--      invites them to his mansion. Fade to black.
--   6. Danny joins (the recruit card), the Origin is saved, and the hub fades
--      in on Morioh Cho Radio.
--
-- run() yields until the Origin is saved, then returns it. A profile that
-- already finished the tutorial skips straight to the Origin step. The
-- campaign controller fetches a fresh campaign snapshot afterwards.

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RemoteContract = require(ReplicatedStorage.Shared.Contracts.RemoteContract)
local SaveTypes = require(ReplicatedStorage.Shared.Contracts.SaveTypes)
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local CompanionCatalog = require(ReplicatedStorage.Shared.Data.CompanionCatalog)
local TutorialConnection = require(script.Parent.Parent.Tutorial.TutorialConnection)
local TutorialBattle = require(script.Parent.Parent.Tutorial.TutorialBattle)
local TutorialScene = require(script.Parent.Parent.Tutorial.TutorialScene)
local OriginSelect = require(script.Parent.Parent.Battle.OriginSelect)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Title.MenuKit)
local Audio = require(script.Parent.Parent.Audio.Audio)
local RecruitCard = require(script.Parent.RecruitCard)
local MoriohHubScene = require(script.Parent.MoriohHubScene)

type Origin = SaveTypes.Origin

local START_RETRY_SECONDS = 2
local START_ATTEMPTS = 5

-- Speaker colours on the nameplate.
local DARIO = Color3.fromRGB(214, 150, 96)
local WIFE = Color3.fromRGB(226, 150, 190)
local GEORGE = Color3.fromRGB(120, 196, 255)

local TutorialFlow = {}

-- Set when RECRUIT is pressed on Danny's card. The campaign controller puts
-- him in the party once the hub's snapshot arrives (takeDannyRecruit).
TutorialFlow.dannyRecruited = false

function TutorialFlow.takeDannyRecruit(): boolean
	local value = TutorialFlow.dannyRecruited
	TutorialFlow.dannyRecruited = false
	return value
end

export type Story = {
	playerName: string?,
	appearance: AppearanceTypes.Appearance?,
	sprites: AppearanceTypes.AppearanceSprites?,
	-- The Origin picked in the title's Character Creator: saved without asking.
	preferred: Origin?,
}

local function firstName(story: Story): string
	local name = story.playerName
	if not name or name == "" then
		return "You"
	end
	return name
end

-- Saves the Origin: the Creator's pick, or the picker on a black screen.
local function saveOrigin(screenGui: ScreenGui, connection: TutorialConnection.Connection, preferred: Origin?): Origin?
	if preferred then
		for _ = 1, START_ATTEMPTS do
			local response = connection.chooseOrigin(preferred)
			if response.ok == true then
				return preferred
			elseif (response :: any).code == "OriginAlreadyChosen" then
				return nil
			end
			task.wait(START_RETRY_SECONDS)
		end
	end
	local thread = coroutine.running()
	local root = PixelUi.integerScaledRoot(screenGui)
	local status = PixelUi.label(root, "Status", 0, 156, 320, 10, "", PixelUi.Colors.TextDim, Enum.TextXAlignment.Center)
	local picker: OriginSelect.OriginSelect
	picker = OriginSelect.new(root, function(origin)
		picker:setBusy(true)
		status.Text = ""
		local response = connection.chooseOrigin(origin)
		if response.ok == true then
			screenGui:ClearAllChildren()
			task.spawn(thread, origin)
		elseif (response :: any).code == "OriginAlreadyChosen" then
			-- Saved in an earlier session: let the campaign snapshot catch up.
			screenGui:ClearAllChildren()
			task.spawn(thread, nil)
		else
			picker:setBusy(false)
			status.Text = (response :: RemoteContract.Rejected).message
		end
	end)
	picker:show()
	return coroutine.yield()
end

-- Danny's card on black. Yields until RECRUIT is pressed.
local function recruitDanny(scene: TutorialScene.Scene)
	local danny = CompanionCatalog.ById.danny
	local layer = PixelUi.frame(scene.gui, "RecruitLayer", 0, 0, 640, 360)
	layer.AnchorPoint = Vector2.new(0.5, 0.5)
	layer.Position = UDim2.fromScale(0.5, 0.5)
	layer.ZIndex = 30
	-- Match the scene's integer scale (half of it, on the 640 x 360 layer).
	local overlay = scene.gui:FindFirstChild("HudOverlay", true)
	local overlayScale = if overlay then overlay:FindFirstChildOfClass("UIScale") else nil
	local scale = Instance.new("UIScale")
	scale.Scale = if overlayScale then overlayScale.Scale else 1
	scale.Parent = layer
	if overlayScale then
		overlayScale:GetPropertyChangedSignal("Scale"):Connect(function()
			scale.Scale = overlayScale.Scale
		end)
	end
	local thread = coroutine.running()
	local done = false
	-- Only a fresh press on RECRUIT counts: nothing carried over from the
	-- dialogue, and no keyboard or gamepad selection firing it.
	GuiService.SelectedObject = nil
	local armedAt = os.clock() + 0.8
	local pressStartedAt: number? = nil
	local card: RecruitCard.Card
	card = RecruitCard.new(layer, (640 - RecruitCard.W) // 2, 92, function()
		local started = pressStartedAt
		pressStartedAt = nil
		if done or not started or started < armedAt then
			return
		end
		done = true
		TutorialFlow.dannyRecruited = true
		Audio.sfx("Victory")
		task.spawn(thread)
	end)
	card.set({
		companionId = "danny",
		label = if danny then danny.label else "Danny",
		description = "The Joestars' loyal dog took a liking to you on the way to the mansion. Add him to your party.",
		spriteKey = if danny then danny.spriteKey else nil,
	}, "Offered")
	card.button.button.Selectable = false
	card.button.button.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			pressStartedAt = os.clock()
		end
	end)
	MenuKit.label(layer, "Lead", 0, 52, 640, 20, "DANNY WANTS TO JOIN YOU!", MenuKit.TITLE, MenuKit.Colors.GoldHi, Enum.TextXAlignment.Center)
	coroutine.yield()
	task.wait(0.35)
	layer:Destroy()
end

-- The whole story, from the rain to the hub.
local function runStory(battleGui: ScreenGui, connection: TutorialConnection.Connection, story: Story): Origin?
	local name = firstName(story)
	Audio.stopMusic()
	local scene = TutorialScene.new(battleGui.DisplayOrder + 10)
	-- The fight loads underneath while the intro plays.
	battleGui.Enabled = true
	local battle = TutorialBattle.open(battleGui, connection, {
		appearance = story.appearance,
		appearanceSprites = story.sprites,
	})

	-- 1. Year card on black, then rain, lightning, and the empty crash site.
	scene.startRain()
	scene.titleCard("1868 — ENGLAND", "THE RAINING CARRIAGE CRASH", 1.8)
	scene.fade(1, 0.8)
	task.wait(0.6)
	scene.lightning(1)
	task.wait(0.3)
	scene.fadeStageIn(2.2)
	task.wait(0.5)

	-- 2. Dario at the carriage, unseen (portraits shown in silhouette before reveal).
	local darioHidden = { spriteKey = "DarioIdle", hidden = true }
	local wifeHidden = { spriteKey = "DarioWifeIdle", hidden = true }
	local playerPortrait = { spriteKey = "PlayerIdle", hidden = false, appearance = story.appearance, sprites = story.sprites }
	scene.say("Dario Brando", "Ohh... what a fine ring these rich folks had on.", DARIO, darioHidden)
	scene.say("Dario Brando", "And a gold pocket watch too! Heh heh... what a lucky day!", DARIO, darioHidden)
	scene.say(name, "Hey! What are you doing over there?!", nil, playerPortrait)
	scene.say("Dario Brando", "Huh?", DARIO, darioHidden)
	scene.say("Dario's Wife", "Dario! Over there, someone saw us!", WIFE, wifeHidden)
	scene.say("Dario Brando", "Stay back, dear. I'll handle this.", DARIO, darioHidden)
	scene.hideDialogue()

	-- 3. Lightning reveals the standoff, then the HUD comes in.
	battle.waitUntilReady()
	scene.lightning(2, function()
		scene.setBackdrop(false)
		scene.showRainStreaks(false)
	end)
	battle.introduceChrome()

	-- 4. The fight.
	Audio.music("Battle")
	battle.waitForWin()
	task.wait(1.6)

	-- 5. The Brandos run; George thanks the player.
	battle.hideChrome(true)
	scene.addSprite("player", "PlayerIdle", TutorialScene.PLAYER_X, false, story.appearance, story.sprites)
	scene.addSprite("wife", "DarioWifeIdle", TutorialScene.FOE_X, true)
	scene.addSprite("dario", "DarioIdle", TutorialScene.FOE_X + 46, true)
	scene.setBackdrop(true)
	scene.showRainStreaks(true)
	Audio.stopMusic()
	local darioRevealed = { spriteKey = "DarioIdle", hidden = false }
	scene.say("Dario Brando", "Tch... this one's more trouble than a few trinkets are worth!", DARIO, darioRevealed)
	scene.say("Dario Brando", "Come on, woman, we're leaving!", DARIO, darioRevealed)
	scene.hideDialogue()
	scene.run("dario", PixelUi.NATIVE_WIDTH + 20, 1.1)
	task.wait(0.25)
	scene.run("wife", PixelUi.NATIVE_WIDTH + 20, 1.3)
	task.wait(1.2)
	-- George comes over from the wrecked carriage.
	scene.addSprite("george", nil, PixelUi.NATIVE_WIDTH + 10, true)
	scene.walk("george", TutorialScene.FOE_X - 30, 1.6)
	task.wait(1.8)
	scene.say("George Joestar", "You there... thank you. You saved my life.", GEORGE)
	scene.say("George Joestar", "I am George Joestar. Please, come back to my mansion. I insist.", GEORGE)
	scene.say("George Joestar", "My family owes you a debt, and the night is no place to stay.", GEORGE)
	scene.hideDialogue()
	scene.stopRain(2)
	scene.fade(0, TutorialScene.CONFIG.fadeSeconds)
	battle.destroy()
	battleGui:ClearAllChildren()
	task.wait(0.6)

	-- 6. Danny joins, the Origin is saved.
	recruitDanny(scene)
	-- Drop the cutscene backdrop before fading out so it never shows behind the Hub.
	scene.setBackdrop(false)
	if not story.preferred then
		scene.fade(1, 0)
	end
	local origin = saveOrigin(battleGui, connection, story.preferred)

	-- Fade into the hub on Morioh Cho Radio once the controller draws it.
	MoriohHubScene.playDayTrackNext()
	task.delay(0.4, function()
		scene.fade(1, 1.0)
		scene.destroy()
	end)
	return origin
end

-- `mode` comes from the campaign scene. `story` carries the player's name and
-- look and the Creator's Origin.
function TutorialFlow.run(battleGui: ScreenGui, mode: "Tutorial" | "OriginSelect", story: Story): Origin?
	local connection = TutorialConnection.connect()
	if mode == "Tutorial" then
		local profile: SaveTypes.Profile? = nil
		for attempt = 1, START_ATTEMPTS do
			local response = connection.startTutorial()
			if response.ok == true then
				profile = response.profile
				break
			end
			if attempt < START_ATTEMPTS then
				task.wait(START_RETRY_SECONDS)
			end
		end
		if profile and profile.tutorialCompleted and profile.origin ~= nil then
			return profile.origin
		end
		if not profile or not profile.tutorialCompleted then
			return runStory(battleGui, connection, story)
		end
	end
	-- Between the clear and the Origin (or the tutorial was already won).
	battleGui.Enabled = true
	return saveOrigin(battleGui, connection, story.preferred)
end

return TutorialFlow
