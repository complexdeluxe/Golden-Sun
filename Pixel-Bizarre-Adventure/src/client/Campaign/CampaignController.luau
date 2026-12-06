--!strict
-- Runs the Phase 3 campaign client: fetch the campaign snapshot, draw the
-- screen for its scene, send each choice to the server, redraw from the reply.
--
--   Creator      -> CreatorScreen, or, when the title's Character Creator
--                   already chose a look (options.appearance), that look is
--                   committed straight away instead
--   Tutorial     -> the rain cutscene, the tutorial fight on the compact
--                   combat HUD, George's thanks and Danny (TutorialFlow),
--                   then refresh
--   OriginSelect -> the Origin picker (TutorialFlow), then refresh
--   Hub          -> HubScreen (Shop, Bag, Party, Set Out)
--   ActMap       -> ActMapScreen
--   ActEncounter -> the compact combat HUD over ActBattleRemotes (ActBattle).
--                   The offline mock keeps the EncounterScreen placeholder.
--   ActResults   -> ResultsScreen
--
-- Snapshot rules from the contract: a call's reply is always taken (it may
-- carry a new session after a reconnect). A CampaignSnapshotChanged event from
-- another session is ignored. Within a session only the newest revision draws.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local RemoteContract = require(ReplicatedStorage.Shared.Contracts.RemoteContract)
local SaveTypes = require(ReplicatedStorage.Shared.Contracts.SaveTypes)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local CampaignConnection = require(script.Parent.CampaignConnection)
local CampaignUi = require(script.Parent.CampaignUi)
local Screen = require(script.Parent.Screen)
local TutorialFlow = require(script.Parent.TutorialFlow)
local CreatorScreen = require(script.Parent.CreatorScreen)
local HubScreen = require(script.Parent.HubScreen)
local AdminPanel = require(script.Parent.AdminPanel)
local ActMapScreen = require(script.Parent.ActMapScreen)
local EncounterScreen = require(script.Parent.EncounterScreen)
local ResultsScreen = require(script.Parent.ResultsScreen)
local ActBattle = require(script.Parent.ActBattle)
local ActBattleConnection = require(script.Parent.ActBattleConnection)
local Phase4Client = require(script.Parent.Parent.Phase4.Phase4Client)
local Phase4Connection = require(script.Parent.Parent.Phase4.Phase4Connection)
local ActionClient = require(script.Parent.Parent.Net.ActionClient)
local LineageConnection = require(script.Parent.Parent.Lineage.LineageConnection)
local ActivityConnection = require(script.Parent.Parent.Activities.ActivityConnection)
local Audio = require(script.Parent.Parent.Audio.Audio)

type Snapshot = HubTypes.CampaignSnapshot
type Response = RemoteContract.CampaignResponse
type SceneKind = "Creator" | "Tutorial" | "OriginSelect" | "Hub" | "ActMap" | "ActEncounter" | "ActResults"

local Colors = PixelUi.Colors

local START_ATTEMPTS = 5
local START_RETRY_SECONDS = 2
local TOAST_SECONDS = 2.5

local SCREENS: { [string]: (root: Frame, actions: Screen.Actions) -> Screen.Screen } = {
	Creator = CreatorScreen.new,
	Hub = HubScreen.new,
	ActMap = ActMapScreen.new,
	ActEncounter = EncounterScreen.new,
	ActResults = ResultsScreen.new,
}

local CampaignController = {}

export type Options = {
	-- The look picked in the title screen's Character Creator. Committed once
	-- if the server asks for the Creator, so the player isn't asked twice.
	appearance: AppearanceTypes.Appearance?,
	-- The save slot's name, bloodline and gender, shown in the Bag.
	identity: Screen.Identity?,
	-- The Origin picked in that Creator, saved after the tutorial instead of
	-- asking for it again.
	origin: SaveTypes.Origin?,
}

function CampaignController.run(playerGui: Instance, options: Options?)
	local pendingAppearance = if options then options.appearance else nil
	local campaignGui = Instance.new("ScreenGui")
	campaignGui.Name = "PixelCampaign"
	campaignGui.Parent = playerGui
	local root = PixelUi.integerScaledRoot(campaignGui)
	root.BackgroundColor3 = CampaignUi.Colors.Backdrop
	-- The tutorial keeps its own ScreenGui so the battle screen works unchanged.
	local battleGui = Instance.new("ScreenGui")
	battleGui.Name = "PixelBattle"
	battleGui.Enabled = false
	battleGui.ResetOnSpawn = false
	battleGui.Parent = playerGui

	local screens = PixelUi.frame(root, "Screens", 0, 0, 320, 180)
	local loading = PixelUi.label(root, "Loading", 8, 76, 304, 16, "LOADING...", Colors.TextDim, Enum.TextXAlignment.Center)
	loading.TextWrapped = true
	local retryButton = CampaignUi.button(root, "RetryLoad", 118, 98, 84, 16, "RETRY")
	retryButton.outline.ZIndex = 12
	retryButton.outline.Visible = false

	-- Server-wide Rare Drop Top Ticker.
	local TweenService = game:GetService("TweenService")
	local rareBannerOutline, rareBannerFill = PixelUi.box(root, "RareDropBanner", 24, -18, 272, 13, Color3.fromRGB(22, 14, 38))
	rareBannerOutline.BackgroundColor3 = CampaignUi.Colors.Gold
	rareBannerOutline.ZIndex = 48
	rareBannerOutline.Visible = false
	local rareBannerLabel = PixelUi.label(rareBannerFill, "Text", 4, 1, 262, 10, "", CampaignUi.Colors.Gold, Enum.TextXAlignment.Center)
	local rareToken = 0
	local function announceRareDrop(who: string, itemName: string)
		rareToken += 1
		local token = rareToken
		rareBannerLabel.Text = `★ {string.upper(who)} HAS OBTAINED {string.upper(itemName)} ★`
		rareBannerOutline.Position = UDim2.fromOffset(24, -16)
		rareBannerOutline.Visible = true
		TweenService:Create(rareBannerOutline, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(24, 2),
		}):Play()
		task.delay(4.2, function()
			if rareToken == token and rareBannerOutline.Parent then
				local out = TweenService:Create(rareBannerOutline, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
					Position = UDim2.fromOffset(24, -18),
				})
				out.Completed:Once(function()
					if rareToken == token then rareBannerOutline.Visible = false end
				end)
				out:Play()
			end
		end)
	end

	-- Compact fading toast pill.
	local toastOutline, toastFill = PixelUi.box(root, "Toast", 84, 162, 152, 11, Color3.fromRGB(22, 16, 38))
	toastOutline.BackgroundColor3 = CampaignUi.Colors.Gold
	toastOutline.ZIndex = 46
	toastOutline.Visible = false
	local toastLabel = PixelUi.label(toastFill, "Text", 3, 0, 144, 9, "", Colors.Text, Enum.TextXAlignment.Center)
	local toastToken = 0
	local mockBadge = PixelUi.label(root, "ServerBadge", 160, 2, 62, 10, "", Colors.Mock, Enum.TextXAlignment.Right)
	mockBadge.ZIndex = 10

	local function toast(message: string)
		if message == "" then
			return
		end
		toastToken += 1
		local token = toastToken
		toastLabel.Text = message
		toastOutline.BackgroundTransparency = 1
		toastFill.BackgroundTransparency = 1
		toastLabel.TextTransparency = 1
		toastOutline.Visible = true
		TweenService:Create(toastOutline, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 0.1 }):Play()
		TweenService:Create(toastFill, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 0.1 }):Play()
		TweenService:Create(toastLabel, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { TextTransparency = 0 }):Play()
		task.delay(TOAST_SECONDS, function()
			if toastToken == token and toastOutline.Parent then
				local f1 = TweenService:Create(toastOutline, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 })
				TweenService:Create(toastFill, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 }):Play()
				TweenService:Create(toastLabel, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1 }):Play()
				f1.Completed:Once(function()
					if toastToken == token then
						toastOutline.Visible = false
					end
				end)
				f1:Play()
			end
		end)
	end

	local connection = CampaignConnection.connect()
	mockBadge.Text = if connection.isMock then "MOCK SERVER" else ""

	local snapshot: Snapshot? = nil
	local busy = false
	local screen: Screen.Screen? = nil
	local screenKind: SceneKind? = nil
	local tutorialRunning = false
	local battle: ActBattle.ActBattle? = nil
	local actConnection: ActBattleConnection.Connection? = nil
	local actConnecting = false
	local phase4: Phase4Client.Client? = nil
	local phase4Connecting = false
	local lineage: ActionClient.Client? = nil
	local lineageConnecting = false
	local activity: ActionClient.Client? = nil
	local activityConnecting = false
	local actions: Screen.Actions
	local accept: (incoming: Snapshot, fromEvent: boolean) -> ()
	local show: (current: Snapshot) -> ()

	local function apply(response: Response)
		if response.ok == true then
			accept(response.snapshot, false)
		else
			local rejected = response :: any
			toast(rejected.message)
			if rejected.snapshot then
				accept(rejected.snapshot, false)
			end
		end
	end

	local refreshingSnapshot = false
	local function refresh()
		if refreshingSnapshot then
			return
		end
		refreshingSnapshot = true
		retryButton.outline.Visible = false
		for attempt = 1, START_ATTEMPTS do
			local response = connection.getSnapshot()
			apply(response)
			if response.ok == true then
				retryButton.outline.Visible = false
				refreshingSnapshot = false
				return
			end
			local rejected = response :: any
			if snapshot == nil and type(rejected.message) == "string" and rejected.message ~= "" then
				loading.Text = rejected.message
			end
			if attempt < START_ATTEMPTS then
				task.wait(START_RETRY_SECONDS)
			end
		end
		refreshingSnapshot = false
		if snapshot == nil then
			retryButton.outline.Visible = true
			task.delay(3, function()
				if snapshot == nil then
					refresh()
				end
			end)
		end
	end
	retryButton.button.Activated:Connect(function()
		loading.Text = "RECONNECTING..."
		task.spawn(refresh)
	end)

	local function setBusy(value: boolean)
		busy = value
		local current = screen
		if current then
			current:setBusy(value)
		end
	end

	local function runTutorial(mode: "Tutorial" | "OriginSelect")
		if tutorialRunning then
			return
		end
		tutorialRunning = true
		campaignGui.Enabled = false
		battleGui.Enabled = true
		local current = snapshot
		local appearance = if current then current.character.appearance else nil
		local sprites = if current then current.character.appearanceSprites else nil
		local identity = if options then options.identity else nil
		local origin = TutorialFlow.run(battleGui, mode, {
			playerName = if identity then identity.name else nil,
			appearance = appearance,
			sprites = sprites,
			preferred = if options then options.origin else nil,
		})
		battleGui:ClearAllChildren()
		battleGui.Enabled = false
		campaignGui.Enabled = true
		tutorialRunning = false
		local note = connection.noteOrigin
		if note and origin then
			note(origin)
		end
		refresh()
		-- Danny was recruited at the end of the tutorial: put him in the party.
		local latest = snapshot
		local party = if latest then latest.party else nil
		if TutorialFlow.takeDannyRecruit() and party and not table.find(party.members, "danny") then
			local members = table.clone(party.members)
			if #members < party.maxMembers then
				table.insert(members, 1, "danny")
				actions.submit({ kind = "SetParty", companionIds = members })
			end
		end
	end

	-- Leaves the fight: the HUD keeps its outcome banner for a moment, then the
	-- campaign screen underneath (already drawn) comes back.
	local function closeBattle()
		local open = battle
		if not open then
			return
		end
		battle = nil
		task.spawn(function()
			open:close()
			if battle == nil then
				battleGui:ClearAllChildren()
				battleGui.Enabled = false
				campaignGui.Enabled = true
			end
		end)
	end

	local function openBattle(current: Snapshot): boolean
		local scene = current.scene
		if scene.kind ~= "ActEncounter" then
			return false
		end
		local encounter = scene.encounter
		local open = battle
		if open and open.battleId == encounter.battleId then
			return true
		end
		local act = actConnection
		if not act then
			if not actConnecting then
				actConnecting = true
				task.spawn(function()
					actConnection = ActBattleConnection.connect()
					actConnecting = false
					if not actConnection then
						toast("The fight server is not ready.")
					end
					local latest = snapshot
					if latest and actConnection then
						show(latest)
					end
				end)
			end
			return true
		end
		if open then
			open:close()
			battleGui:ClearAllChildren()
		end
		campaignGui.Enabled = false
		battleGui.Enabled = true
		battle = ActBattle.open(battleGui, act, encounter, {
			appearance = current.character.appearance,
			appearanceSprites = current.character.appearanceSprites,
			acceptCampaign = function(incoming)
				accept(incoming, false)
			end,
			refreshCampaign = function()
				apply(connection.getSnapshot())
			end,
		})
		return true
	end

	-- One track per scene. Asking again for the same track keeps it playing.
	local function playMusicFor(current: Snapshot)
		local scene = current.scene
		if scene.kind == "ActEncounter" then
			Audio.music(if scene.encounter.nodeId == "Castle" then "Boss" else "Battle")
		elseif scene.kind == "Tutorial" or scene.kind == "OriginSelect" then
			Audio.music("Battle")
		elseif scene.kind == "Hub" and not connection.isMock then
			-- MoriohHubScene manages its own Day/Night Hub playlist.
			Audio.stopMusic()
		else
			Audio.music("Hub")
		end
	end

	function show(current: Snapshot)
		retryButton.outline.Visible = false
		local kind = current.scene.kind :: SceneKind
		local look = pendingAppearance
		if kind == "Creator" and look then
			pendingAppearance = nil
			loading.Visible = true
			task.defer(function()
				local ok = actions.submit({
					kind = "CommitAppearance",
					appearance = { skinToneId = look.skinToneId, hairStyleId = look.hairStyleId, hairColorHex = look.hairColorHex },
				})
				if not ok then
					pendingAppearance = look
					task.delay(2, refresh)
				end
			end)
			return
		end
		playMusicFor(current)
		if kind == "ActEncounter" and not connection.isMock then
			if openBattle(current) then
				loading.Visible = false
				return
			end
		elseif battle then
			closeBattle()
		end
		if kind ~= screenKind then
			local old = screen
			if old then
				old:destroy()
			end
			screen = nil
			screenKind = kind
			local make = SCREENS[kind]
			if make then
				screen = make(screens, actions)
			end
		end
		loading.Visible = screen == nil
		local active = screen
		if active then
			active:setBusy(busy)
			active:render(current)
			if current.scene.kind == "ActResults" and current.scene.result.outcome == "Clear" then
				local drops = current.scene.result.rewards.items
				if #drops > 0 and current.scene.result.nodeId == "Castle" then
					local who = if options and options.identity and options.identity.name then options.identity.name else "A STAND USER"
					announceRareDrop(who, drops[1].item.label)
				end
			end
		elseif kind == "Tutorial" or kind == "OriginSelect" then
			loading.Text = "STARTING THE TUTORIAL..."
			task.defer(runTutorial, kind)
		end
	end

	function accept(incoming: Snapshot, fromEvent: boolean)
		local current = snapshot
		if current then
			if incoming.sessionId ~= current.sessionId then
				if fromEvent then
					return -- An event from an older session.
				end
			elseif incoming.revision < current.revision then
				return -- Already drew something newer.
			end
		end
		snapshot = incoming
		show(incoming)
	end

	actions = {
		submit = function(fields: { [string]: any }): boolean
			local current = snapshot
			if busy or not current then
				return false
			end
			local request = table.clone(fields)
			request.sessionId = current.sessionId
			request.expectedRevision = current.revision
			setBusy(true)
			local response = connection.submit(request :: any)
			apply(response)
			-- A rejection with no snapshot means the server dropped this session
			-- (lease expired, or it was never opened). Reconnect so the next tap works.
			local rejected = response :: any
			if response.ok ~= true and rejected.snapshot == nil and (rejected.code == "ProfileLocked" or rejected.code == "NotReady") then
				refresh()
			end
			setBusy(false)
			return response.ok == true
		end,
		toast = toast,
		isMock = connection.isMock,
		identity = if options then options.identity else nil,
		resolveEncounter = connection.resolveEncounter,
		phase4 = function(): Phase4Client.Client?
			if phase4 or connection.isMock or phase4Connecting then
				return phase4
			end
			phase4Connecting = true
			phase4 = Phase4Connection.connect()
			phase4Connecting = false
			return phase4
		end,
		lineage = function(): ActionClient.Client?
			if lineage or connection.isMock or lineageConnecting then
				return lineage
			end
			lineageConnecting = true
			lineage = LineageConnection.connect()
			lineageConnecting = false
			return lineage
		end,
		activity = function(): ActionClient.Client?
			if activity or connection.isMock or activityConnecting then
				return activity
			end
			activityConnecting = true
			activity = ActivityConnection.connect()
			activityConnecting = false
			return activity
		end,
		refreshCampaign = function()
			if busy then
				return
			end
			setBusy(true)
			local response = connection.getSnapshot()
			apply(response)
			if response.ok ~= true then
				refresh()
			end
			setBusy(false)
		end,
	}

	AdminPanel.mount(root, actions)

	connection.onSnapshotChanged(function(incoming)
		accept(incoming, true)
	end)

	refresh()
end

return CampaignController
