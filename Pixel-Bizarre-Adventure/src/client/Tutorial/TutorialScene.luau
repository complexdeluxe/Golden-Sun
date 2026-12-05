--!strict
-- The tutorial's cutscene layer: the Raining Carriage Crash stage, rain,
-- lightning, fighter sprites that can walk off, and dialogue boxes in the
-- menus' purple and gold style (MenuKit, Arcade font).
--
-- It is its own ScreenGui drawn over the battle screen on the same 320 x 180
-- integer-scaled rectangle (PixelUi.layeredRoot), and the stage sits exactly
-- where the combat HUD draws it (top 126 rows, fighters' feet on row 118). So
-- the scene can drop its backdrop to show the live fight underneath, or lay it
-- back over the fight, without anything jumping.
--
-- Every timing and sound is in CONFIG. A sound left at rbxassetid://0 is
-- skipped.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AssetManifest = require(ReplicatedStorage.Shared.Contracts.AssetManifest)
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local FighterSprite = require(script.Parent.Parent.Battle.FighterSprite)
local PresetAvatar = require(script.Parent.Parent.Title.PresetAvatar)
local BattleGround = require(script.Parent.Parent.Battle.BattleGround)
local MenuKit = require(script.Parent.Parent.Title.MenuKit)
local Audio = require(script.Parent.Parent.Audio.Audio)

local TutorialScene = {}

TutorialScene.CONFIG = {
	-- Free Creator Store sounds. Swap for the game's own uploads any time.
	rainSound = "rbxassetid://13039198193", -- heavy rain loop
	rainVolume = 0.55,
	thunderSounds = {
		"rbxassetid://112528158781772", -- strong close thunder
		"rbxassetid://95410087861011", -- heavy thunder
	},
	thunderVolume = 0.9,
	-- Lightning: a white flash that flickers, then fades.
	flashHold = 0.08,
	flashFlicker = 0.06,
	flashFade = 0.7,
	-- Rain streaks over the stage.
	rainDrops = 90,
	rainSpeed = 260, -- world pixels per second
	rainSlant = 0.28, -- sideways pixels per pixel fallen
	rainColor = Color3.fromRGB(150, 168, 214),
	-- Dialogue: letters per second while typing.
	typeSpeed = 45,
	-- Black fades.
	fadeSeconds = 0.8,
}

-- Where the combat HUD draws its stage and fighters (CombatHudV2).
TutorialScene.ARENA_H = 126
TutorialScene.GROUND_Y = 108
TutorialScene.FEET_Y = 116
TutorialScene.PLAYER_X = 72
TutorialScene.FOE_X = 160

local CONFIG = TutorialScene.CONFIG
local Colors = MenuKit.Colors
local W, H = PixelUi.NATIVE_WIDTH, PixelUi.NATIVE_HEIGHT

export type Scene = {
	gui: ScreenGui,
	startRain: () -> (),
	stopRain: (seconds: number?) -> (),
	-- Rain streaks on screen (the sound keeps going).
	showRainStreaks: (visible: boolean) -> (),
	-- Flash + thunder. `underFlash` runs while the screen is white. Yields
	-- until the flash has faded.
	lightning: (thunderIndex: number?, underFlash: (() -> ())?) -> (),
	-- The black curtain over everything (1 = clear, 0 = black).
	fade: (to: number, seconds: number) -> (),
	-- Shows a dramatic year / location card over black (e.g. "1868 — ENGLAND").
	titleCard: (heading: string, subtitle: string, seconds: number) -> (),
	-- Stage art, black under it, and the sprites: on, or off to show the fight.
	setBackdrop: (visible: boolean) -> (),
	fadeStageIn: (seconds: number) -> (),
	addSprite: (id: string, spriteKey: string?, x: number, facingLeft: boolean,
		appearance: AppearanceTypes.Appearance?, sprites: AppearanceTypes.AppearanceSprites?) -> (),
	-- Slides a sprite to `x` (world pixels) over `seconds`, bobbing as it runs.
	run: (id: string, x: number, seconds: number, steady: boolean?) -> (),
	walk: (id: string, x: number, seconds: number) -> (),
	-- Types the line in the dialogue box and waits for a click, tap or key.
	-- Optional `portrait` shows a speaker portrait (in silhouette if `hidden`).
	say: (speaker: string, text: string, color: Color3?, portrait: { spriteKey: string?, hidden: boolean?, appearance: AppearanceTypes.Appearance?, sprites: AppearanceTypes.AppearanceSprites? }?) -> (),
	hideDialogue: () -> (),
	destroy: () -> (),
}

local function sound(id: string, volume: number, looped: boolean): Sound?
	if id == "" or id == PixelUi.UNSET_ASSET then
		return nil
	end
	local made = Instance.new("Sound")
	made.Name = "TutorialSfx"
	made.SoundId = id
	made.Volume = volume
	made.Looped = looped
	made.SoundGroup = Audio.groupFor("Sfx")
	made.Parent = SoundService
	return made
end

function TutorialScene.new(displayOrder: number?): Scene
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "TutorialScene"
	gui.DisplayOrder = displayOrder or 20
	gui.ResetOnSpawn = false
	gui.Parent = playerGui
	local world, overlay = PixelUi.layeredRoot(gui)
	-- The letterbox and root start black; they clear when the backdrop drops.
	world.BackgroundColor3 = Color3.new(0, 0, 0)
	local letterbox = world.Parent :: Frame
	local backdrop = gui:FindFirstChild("Backdrop") :: Frame
	-- Edge-to-edge Cover-scaled stage image behind the 16:9 root so ultrawide viewports have zero harsh seams.
	local coverArt = Instance.new("ImageLabel")
	coverArt.Name = "CoverStage"
	coverArt.BackgroundTransparency = 1
	coverArt.BorderSizePixel = 0
	coverArt.Size = UDim2.fromScale(1, 1)
	coverArt.ScaleType = Enum.ScaleType.Crop
	coverArt.ResampleMode = Enum.ResamplerMode.Pixelated
	coverArt.Image = (AssetManifest :: any).TutorialStage or ""
	coverArt.ImageColor3 = Color3.fromRGB(120, 114, 146)
	coverArt.ImageTransparency = 1
	coverArt.ZIndex = 1
	coverArt.Parent = backdrop
	-- Preload tutorial speaker sprites so Dario's Wife / Dario never pop in late.
	task.spawn(function()
		local warm: { string } = {}
		for _, key in { "TutorialStage", "DarioIdle", "DarioWifeIdle" } do
			local id = (AssetManifest :: any)[key]
			if type(id) == "string" and id ~= "" and id ~= PixelUi.UNSET_ASSET then
				table.insert(warm, id)
			end
		end
		if #warm > 0 then
			pcall(function() ContentProvider:PreloadAsync(warm) end)
		end
	end)

	local stage = PixelUi.frame(world, "Stage", 0, 0, W, H, Color3.new(0, 0, 0))
	stage.ClipsDescendants = true
	local stageId = (AssetManifest :: any).TutorialStage
	local stageImage = PixelUi.image(stage, "Art", 0, 0, W, TutorialScene.ARENA_H, stageId)
	local stageGround = BattleGround.draw(stage, "TutorialStage", "WaterRain", TutorialScene.GROUND_Y)
	-- Black cover over BOTH stage art and ground so they fade in together seamlessly.
	local stageCover = PixelUi.frame(stage, "StageCover", 0, 0, W, H, Color3.new(0, 0, 0))
	stageCover.BackgroundTransparency = 0
	stageCover.ZIndex = 10
	local actors = PixelUi.frame(world, "Actors", 0, 0, W, H)
	actors.ClipsDescendants = true
	actors.ZIndex = 2
	local rain = PixelUi.frame(world, "Rain", 0, 0, W, H)
	rain.ZIndex = 3
	rain.ClipsDescendants = true

	-- Overlay (640 x 360): dialogue with drop shadow + borderless enlarged bust portrait, then flash & curtain.
	local dialogueGroup = PixelUi.frame(overlay, "DialogueGroup", 320, 294, 608, 88)
	dialogueGroup.AnchorPoint = Vector2.new(0.5, 0.5)
	dialogueGroup.ZIndex = 5
	dialogueGroup.Visible = false
	local dialogueScale = Instance.new("UIScale")
	dialogueScale.Parent = dialogueGroup
	-- Soft drop shadow cast onto the ground below the dialogue box.
	local dialogueShadow = PixelUi.frame(dialogueGroup, "Shadow", 4, 86, 600, 8, Color3.fromRGB(6, 4, 12))
	dialogueShadow.BackgroundTransparency = 0.45
	dialogueShadow.ZIndex = 4
	local dialogue = MenuKit.panel(dialogueGroup, "Dialogue", 0, 0, 608, 88, nil)
	dialogue.frame.ZIndex = 5
	-- Auto-sizing nameplate (plain Frame + UIStroke so resizing always matches border & fill cleanly).
	local nameplateFrame = PixelUi.frame(dialogueGroup, "Nameplate", 12, -18, 140, 24, Colors.Header)
	nameplateFrame.ZIndex = 7
	local nameplateStroke = Instance.new("UIStroke")
	nameplateStroke.Color = Colors.Gold
	nameplateStroke.Thickness = 2
	nameplateStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	nameplateStroke.Parent = nameplateFrame
	local speakerLabel = MenuKit.label(nameplateFrame, "Speaker", 10, 2, 120, 20, "", MenuKit.TEXT, Colors.GoldHi)
	local line = MenuKit.label(dialogue.frame, "Line", 18, 14, 572, 60, "", 14, Colors.Text)
	line.TextWrapped = true
	line.TextYAlignment = Enum.TextYAlignment.Top
	line.TextXAlignment = Enum.TextXAlignment.Left
	local nextMark = MenuKit.label(dialogue.frame, "Next", 576, 64, 20, 16, ">", MenuKit.TEXT, Colors.Gold, Enum.TextXAlignment.Right)
	nextMark.Visible = false

	-- Large borderless upper-body speaker bust clipped STRICTLY above the dialogue box.
	-- CRITICAL: Never rotate dialogueGroup or portraitClip, because Roblox disables ClipsDescendants on any rotated ancestor!
	local portraitClip = PixelUi.frame(dialogueGroup, "PortraitClip", 360, -158, 240, 160)
	portraitClip.ClipsDescendants = true
	portraitClip.ZIndex = 4
	portraitClip.Visible = false
	local portraitScaler = PixelUi.frame(portraitClip, "Scaler", 120, 134, 96, 96)
	portraitScaler.AnchorPoint = Vector2.new(0.5, 0.5)
	local portraitScale = Instance.new("UIScale")
	portraitScale.Scale = 4.2
	portraitScale.Parent = portraitScaler
	local portraitContent = PixelUi.frame(portraitScaler, "Content", 0, 0, 96, 96)

	local flash = PixelUi.frame(gui, "Flash", 0, 0, 0, 0, Color3.new(1, 1, 1))
	flash.Size = UDim2.fromScale(1, 1)
	flash.BackgroundTransparency = 1
	flash.ZIndex = 20
	-- Full-screen black curtain directly on `gui` so it covers 100% edge-to-edge on any aspect ratio.
	local curtain = PixelUi.frame(gui, "Curtain", 0, 0, 0, 0, Color3.new(0, 0, 0))
	curtain.Size = UDim2.fromScale(1, 1)
	curtain.BackgroundTransparency = 0
	curtain.ZIndex = 21
	local card = PixelUi.frame(curtain, "YearCard", 0, 0, PixelUi.HUD_WIDTH, PixelUi.HUD_HEIGHT)
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	local cardScale = Instance.new("UIScale")
	cardScale.Parent = card
	local overlayScale = overlay:FindFirstChildOfClass("UIScale") :: UIScale
	local function syncCardScale()
		cardScale.Scale = overlayScale.Scale
	end
	overlayScale:GetPropertyChangedSignal("Scale"):Connect(syncCardScale)
	syncCardScale()
	local cardHeading = MenuKit.label(card, "CardHeading", 0, 146, PixelUi.HUD_WIDTH, 28, "", 24, Colors.GoldHi, Enum.TextXAlignment.Center)
	cardHeading.TextTransparency = 1
	cardHeading.TextStrokeTransparency = 1
	cardHeading.Visible = false
	cardHeading.ZIndex = 25
	local cardSub = MenuKit.label(card, "CardSub", 0, 178, PixelUi.HUD_WIDTH, 18, "", 12, Colors.Text, Enum.TextXAlignment.Center)
	cardSub.TextTransparency = 1
	cardSub.TextStrokeTransparency = 1
	cardSub.Visible = false
	cardSub.ZIndex = 25

	-- Rain streaks: 1 x 4 world pixel drops falling on a slant.
	type Drop = { frame: Frame, x: number, y: number, speed: number }
	local drops: { Drop } = {}
	for i = 1, CONFIG.rainDrops do
		local length = math.random(3, 6)
		local frame = PixelUi.frame(rain, `Drop{i}`, 0, 0, 1, length, CONFIG.rainColor)
		frame.BackgroundTransparency = math.random(30, 60) / 100
		table.insert(drops, { frame = frame, x = math.random(-40, W), y = math.random(-H, H), speed = CONFIG.rainSpeed * math.random(85, 115) / 100 })
	end
	rain.Visible = false
	local rainStep = RunService.RenderStepped:Connect(function(dt)
		if not rain.Visible then
			return
		end
		for _, drop in drops do
			drop.y += drop.speed * dt
			drop.x += drop.speed * dt * CONFIG.rainSlant
			if drop.y > H then
				drop.y = -math.random(4, 40)
				drop.x = math.random(-60, W)
			end
			drop.frame.Position = UDim2.fromOffset(math.round(drop.x), math.round(drop.y))
		end
	end)

	local rainLoop: Sound? = nil
	local ambientThunderThread: thread? = nil
	local wobbleStep: RBXScriptConnection? = nil
	type SpriteEntry = {
		holder: Frame,
		spriteKey: string?,
		facingLeft: boolean,
		appearance: AppearanceTypes.Appearance?,
		layers: AppearanceTypes.AppearanceSprites?,
		avatar: PresetAvatar.View?,
	}
	local sprites: { [string]: SpriteEntry } = {}
	local typing = false
	local skipTyping = false
	local advance: BindableEvent = Instance.new("BindableEvent")

	-- Any click, tap or Space / Enter / E moves the dialogue on.
	local press = PixelUi.button(overlay, "Press", 0, 0, PixelUi.HUD_WIDTH, PixelUi.HUD_HEIGHT, "")
	press.ZIndex = 19
	press.Visible = false
	local function pressed()
		if typing then
			skipTyping = true
		else
			advance:Fire()
		end
	end
	press.Activated:Connect(pressed)
	local keys = UserInputService.InputBegan:Connect(function(input, processed)
		if processed or not press.Visible then
			return
		end
		local key = input.KeyCode
		if key == Enum.KeyCode.Space or key == Enum.KeyCode.Return or key == Enum.KeyCode.E or key == Enum.KeyCode.ButtonA then
			pressed()
		end
	end)

	local scene = {} :: Scene
	scene.gui = gui

	function scene.startRain()
		rain.Visible = true
		if not rainLoop then
			rainLoop = sound(CONFIG.rainSound, CONFIG.rainVolume, true)
			local loop = rainLoop
			if loop then
				loop:Play()
			end
		end
		if not ambientThunderThread then
			ambientThunderThread = task.spawn(function()
				while gui.Parent do
					task.wait(math.random(7, 12))
					if not rain.Visible or not gui.Parent then
						continue
					end
					local list = CONFIG.thunderSounds
					local id = list[math.random(1, #list)]
					local rumble = if id then sound(id, CONFIG.thunderVolume * 0.42, false) else nil
					if rumble then
						rumble.Ended:Once(function() rumble:Destroy() end)
						rumble:Play()
					end
				end
			end)
		end
	end

	function scene.stopRain(seconds: number?)
		rain.Visible = false
		if ambientThunderThread then
			task.cancel(ambientThunderThread)
			ambientThunderThread = nil
		end
		local loop = rainLoop
		rainLoop = nil
		if loop then
			local tween = TweenService:Create(loop, TweenInfo.new(seconds or 1), { Volume = 0 })
			tween.Completed:Connect(function()
				loop:Destroy()
			end)
			tween:Play()
		end
	end

	function scene.titleCard(heading: string, subtitle: string, seconds: number)
		curtain.BackgroundTransparency = 0
		cardHeading.Text = string.upper(heading)
		cardSub.Text = string.upper(subtitle)
		cardHeading.TextTransparency = 1
		cardHeading.TextStrokeTransparency = 1
		cardSub.TextTransparency = 1
		cardSub.TextStrokeTransparency = 1
		cardHeading.Visible = true
		cardSub.Visible = true
		TweenService:Create(cardHeading, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { TextTransparency = 0, TextStrokeTransparency = 0 }):Play()
		TweenService:Create(cardSub, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { TextTransparency = 0, TextStrokeTransparency = 0 }):Play()
		task.wait(seconds)
		local out1 = TweenService:Create(cardHeading, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 })
		local out2 = TweenService:Create(cardSub, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 })
		out1:Play()
		out2:Play()
		out1.Completed:Wait()
		cardHeading.Visible = false
		cardSub.Visible = false
		cardHeading.Text = ""
		cardSub.Text = ""
	end

	function scene.showRainStreaks(visible: boolean)
		rain.Visible = visible
	end

	function scene.lightning(thunderIndex: number?, underFlash: (() -> ())?)
		local list = CONFIG.thunderSounds
		local id = list[math.clamp(thunderIndex or 1, 1, #list)]
		local thunder = if id then sound(id, CONFIG.thunderVolume, false) else nil
		if thunder then
			thunder.Ended:Once(function()
				thunder:Destroy()
			end)
			thunder:Play()
		end
		flash.BackgroundTransparency = 0
		task.wait(CONFIG.flashHold)
		flash.BackgroundTransparency = 0.6
		task.wait(CONFIG.flashFlicker)
		flash.BackgroundTransparency = 0
		if underFlash then
			underFlash()
		end
		task.wait(CONFIG.flashHold)
		local tween = TweenService:Create(flash, TweenInfo.new(CONFIG.flashFade, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
		tween:Play()
		tween.Completed:Wait()
	end

	function scene.fade(to: number, seconds: number)
		if seconds <= 0 then
			curtain.BackgroundTransparency = to
			return
		end
		local tween = TweenService:Create(curtain, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { BackgroundTransparency = to })
		tween:Play()
		tween.Completed:Wait()
	end

	function scene.setBackdrop(visible: boolean)
		stage.Visible = visible
		actors.Visible = visible
		world.BackgroundTransparency = if visible then 0 else 1
		letterbox.BackgroundTransparency = if visible then 0 else 1
		if backdrop then
			backdrop.BackgroundTransparency = if visible then 0 else 1
			coverArt.Visible = visible
		end
		if visible then
			stageCover.BackgroundTransparency = 1
			stageGround.Visible = true
		end
	end

	function scene.fadeStageIn(seconds: number)
		stageGround.Visible = true
		stageCover.BackgroundTransparency = 0
		coverArt.ImageTransparency = 1
		coverArt.Visible = true
		TweenService:Create(coverArt, TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { ImageTransparency = 0 }):Play()
		local tween = TweenService:Create(stageCover, TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { BackgroundTransparency = 1 })
		tween:Play()
		tween.Completed:Wait()
	end

	function scene.addSprite(id, spriteKey, x, facingLeft, appearance, layers)
		local old = sprites[id]
		if old then
			old.holder:Destroy()
		end
		local holder = PixelUi.frame(actors, id, x, TutorialScene.FEET_Y - FighterSprite.FEET_ROW, FighterSprite.CANVAS, FighterSprite.CANVAS)
		BattleGround.shadow(holder, FighterSprite.FEET_ROW, false)
		local sprite = FighterSprite.create(holder, spriteKey :: any, facingLeft, appearance, layers)
		local avatar: PresetAvatar.View? = nil
		if id == "player" and appearance then
			local viewport = PixelUi.frame(holder, "PlayerR6", 0, 0, FighterSprite.CANVAS, FighterSprite.CANVAS)
			viewport.Visible = false
			avatar = PresetAvatar.mount(viewport, appearance, function()
				viewport.Visible = true
				sprite.Visible = false
			end, PresetAvatar.BattleFraming)
			avatar.pose("Idle", 0, facingLeft)
		end
		sprites[id] = {
			holder = holder,
			spriteKey = spriteKey,
			facingLeft = facingLeft,
			appearance = appearance,
			layers = layers,
			avatar = avatar,
		}
	end

	-- An even walk (no speed-up), same bob.
	function scene.walk(id, x, seconds)
		scene.run(id, x, seconds, true)
	end

	function scene.run(id, x, seconds, steady)
		local entry = sprites[id]
		if not entry then
			return
		end
		local holder = entry.holder
		local startX = holder.Position.X.Offset
		-- Auto-flip facing direction so retreating characters never run backwards!
		if x ~= startX then
			local shouldFaceLeft = x < startX
			if shouldFaceLeft ~= entry.facingLeft then
				entry.facingLeft = shouldFaceLeft
				if not entry.avatar then
					holder:ClearAllChildren()
					BattleGround.shadow(holder, FighterSprite.FEET_ROW, false)
					FighterSprite.create(holder, entry.spriteKey :: any, shouldFaceLeft, entry.appearance, entry.layers)
				end
			end
		end
		local baseY = TutorialScene.FEET_Y - FighterSprite.FEET_ROW
		local started = os.clock()
		local dt = 0
		task.spawn(function()
			while holder.Parent do
				local t = math.min(1, (os.clock() - started) / seconds)
				local eased = if steady then t else t * t
				local bob = if t < 1 then -math.abs(math.round(math.sin(t * seconds * 14) * 2)) else 0
				holder.Position = UDim2.fromOffset(math.round(startX + (x - startX) * eased), baseY + bob)
				if entry.avatar then entry.avatar.pose(if t < 1 then "Walk" else "Idle", dt, entry.facingLeft) end
				if t >= 1 then break end
				dt = RunService.RenderStepped:Wait()
			end
		end)
	end

	function scene.say(speaker: string, text: string, color: Color3?, portrait)
		local wasVisible = dialogueGroup.Visible
		dialogueGroup.Visible = true
		press.Visible = true
		local upperSpeaker = string.upper(speaker)
		local isAlly = portrait ~= nil and (portrait.spriteKey == "PlayerIdle" or portrait.appearance ~= nil)
		-- Auto-fit nameplate width to exact rendered text width; enemies align left, player/allies align right.
		local measuredW = TextService:GetTextSize(upperSpeaker, MenuKit.TEXT, Enum.Font.Arcade, Vector2.new(420, 24)).X
		local plateW = math.clamp(math.ceil(measuredW) + 22, 68, 340)
		nameplateFrame.Size = UDim2.fromOffset(plateW, 24)
		nameplateFrame.Position = UDim2.fromOffset(if isAlly then 608 - plateW - 12 else 12, -18)
		speakerLabel.Size = UDim2.fromOffset(plateW - 20, 20)
		speakerLabel.TextXAlignment = if isAlly then Enum.TextXAlignment.Right else Enum.TextXAlignment.Left
		speakerLabel.Text = upperSpeaker
		speakerLabel.TextColor3 = color or Colors.GoldHi
		line.Text = text
		line.MaxVisibleGraphemes = 0
		nextMark.Visible = false

		-- Bounce in ONLY when the dialogue box first opens, not on every Next click.
		if not wasVisible then
			dialogueScale.Scale = 0.86
			TweenService:Create(dialogueScale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end
		-- Subtle smooth rock ONLY on dialogue.frame (never dialogueGroup!) so portraitClip.ClipsDescendants stays active!
		if not wobbleStep then
			local t0 = os.clock()
			wobbleStep = RunService.RenderStepped:Connect(function()
				if not dialogueGroup.Visible then
					dialogue.frame.Rotation = 0
					return
				end
				local t = os.clock() - t0
				dialogue.frame.Rotation = math.sin(t * 1.4) * 0.45
			end)
		end

		-- Large borderless upper-body speaker bust (allies on left, enemies on right) with smooth slide/fade in.
		portraitContent:ClearAllChildren()
		if portrait and (portrait.spriteKey or portrait.appearance) then
			portraitClip.Visible = true
			portraitClip.Position = UDim2.fromOffset(if isAlly then 8 else 608 - 248, -158)
			portraitScaler.Position = UDim2.fromOffset(120, 146)
			if portrait.appearance then
				local avatar: PresetAvatar.View
				avatar = PresetAvatar.mount(portraitContent, portrait.appearance, function()
					avatar.pose("Idle", 0, not isAlly)
				end, PresetAvatar.BattleFraming)
			else
				FighterSprite.create(portraitContent, portrait.spriteKey :: any, not isAlly, portrait.appearance, portrait.sprites, portrait.hidden)
			end
			TweenService:Create(portraitScaler, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = UDim2.fromOffset(120, 134),
			}):Play()
		else
			portraitClip.Visible = false
		end

		typing = true
		skipTyping = false
		local length = utf8.len(text) or #text
		local shown = 0
		local started = os.clock()
		while shown < length and not skipTyping and gui.Parent do
			shown = math.min(length, math.floor((os.clock() - started) * CONFIG.typeSpeed))
			line.MaxVisibleGraphemes = shown
			RunService.RenderStepped:Wait()
		end
		line.MaxVisibleGraphemes = -1
		typing = false
		nextMark.Visible = true
		local blink = true
		local blinking = task.spawn(function()
			while true do
				task.wait(0.4)
				blink = not blink
				nextMark.Visible = blink
			end
		end)
		advance.Event:Wait()
		task.cancel(blinking)
		nextMark.Visible = false
	end

	function scene.hideDialogue()
		if dialogueGroup.Visible then
			local shrink = TweenService:Create(dialogueScale, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.86 })
			shrink:Play()
			shrink.Completed:Wait()
		end
		dialogueGroup.Visible = false
		dialogue.frame.Rotation = 0
		portraitClip.Visible = false
		press.Visible = false
	end

	function scene.destroy()
		rainStep:Disconnect()
		keys:Disconnect()
		if wobbleStep then
			wobbleStep:Disconnect()
			wobbleStep = nil
		end
		if ambientThunderThread then
			task.cancel(ambientThunderThread)
			ambientThunderThread = nil
		end
		local loop = rainLoop
		rainLoop = nil
		if loop then
			loop:Destroy()
		end
		advance:Destroy()
		gui:Destroy()
	end

	return scene
end

return TutorialScene
