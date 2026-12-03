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

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AssetManifest = require(ReplicatedStorage.Shared.Contracts.AssetManifest)
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local FighterSprite = require(script.Parent.Parent.Battle.FighterSprite)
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
TutorialScene.FEET_Y = 118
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
	-- Stage art, black under it, and the sprites: on, or off to show the fight.
	setBackdrop: (visible: boolean) -> (),
	fadeStageIn: (seconds: number) -> (),
	addSprite: (id: string, spriteKey: string?, x: number, facingLeft: boolean,
		appearance: AppearanceTypes.Appearance?, sprites: AppearanceTypes.AppearanceSprites?) -> (),
	-- Slides a sprite to `x` (world pixels) over `seconds`, bobbing as it runs.
	run: (id: string, x: number, seconds: number, steady: boolean?) -> (),
	walk: (id: string, x: number, seconds: number) -> (),
	-- Types the line in the dialogue box and waits for a click, tap or key.
	say: (speaker: string, text: string, color: Color3?) -> (),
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

	local stage = PixelUi.frame(world, "Stage", 0, 0, W, H, Color3.new(0, 0, 0))
	stage.ClipsDescendants = true
	local stageId = (AssetManifest :: any).TutorialStage
	local stageImage = PixelUi.image(stage, "Art", 0, 0, W, TutorialScene.ARENA_H, stageId)
	stageImage.ImageTransparency = 1
	local stageGround = BattleGround.draw(stage, "TutorialStage", "WaterRain", TutorialScene.GROUND_Y)
	stageGround.Visible = false
	local actors = PixelUi.frame(world, "Actors", 0, 0, W, H)
	actors.ClipsDescendants = true
	actors.ZIndex = 2
	local rain = PixelUi.frame(world, "Rain", 0, 0, W, H)
	rain.ZIndex = 3
	rain.ClipsDescendants = true

	-- Overlay (640 x 360): dialogue, then the flash and black curtain on top.
	local dialogue = MenuKit.panel(overlay, "Dialogue", 16, 262, 608, 90, nil)
	dialogue.frame.Visible = false
	dialogue.frame.ZIndex = 5
	local nameplate = MenuKit.panel(overlay, "Nameplate", 28, 244, 200, 26, nil, Colors.Gold, Colors.Header)
	nameplate.frame.Visible = false
	nameplate.frame.ZIndex = 6
	local speakerLabel = MenuKit.label(nameplate.frame, "Speaker", 10, 3, 180, 20, "", MenuKit.TEXT, Colors.GoldHi)
	local line = MenuKit.label(dialogue.frame, "Line", 18, 14, 572, 62, "", 14, Colors.Text)
	line.TextWrapped = true
	line.TextYAlignment = Enum.TextYAlignment.Top
	line.TextXAlignment = Enum.TextXAlignment.Left
	local nextMark = MenuKit.label(dialogue.frame, "Next", 576, 66, 20, 16, ">", MenuKit.TEXT, Colors.Gold, Enum.TextXAlignment.Right)
	nextMark.Visible = false

	local flash = PixelUi.frame(overlay, "Flash", 0, 0, PixelUi.HUD_WIDTH, PixelUi.HUD_HEIGHT, Color3.new(1, 1, 1))
	flash.BackgroundTransparency = 1
	flash.ZIndex = 20
	local curtain = PixelUi.frame(overlay, "Curtain", 0, 0, PixelUi.HUD_WIDTH, PixelUi.HUD_HEIGHT, Color3.new(0, 0, 0))
	curtain.BackgroundTransparency = 1
	curtain.ZIndex = 21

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
	local sprites: { [string]: Frame } = {}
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
	end

	function scene.stopRain(seconds: number?)
		rain.Visible = false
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
		end
		if visible then
			stageImage.ImageTransparency = 0
			stageGround.Visible = true
		end
	end

	function scene.fadeStageIn(seconds: number)
		stageGround.Visible = true
		local tween = TweenService:Create(stageImage, TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { ImageTransparency = 0 })
		tween:Play()
		tween.Completed:Wait()
	end

	function scene.addSprite(id, spriteKey, x, facingLeft, appearance, layers)
		local old = sprites[id]
		if old then
			old:Destroy()
		end
		local holder = PixelUi.frame(actors, id, x, TutorialScene.FEET_Y - FighterSprite.FEET_ROW, FighterSprite.CANVAS, FighterSprite.CANVAS)
		BattleGround.shadow(holder, FighterSprite.FEET_ROW, false)
		FighterSprite.create(holder, spriteKey :: any, facingLeft, appearance, layers)
		sprites[id] = holder
	end

	-- An even walk (no speed-up), same bob.
	function scene.walk(id, x, seconds)
		scene.run(id, x, seconds, true)
	end

	function scene.run(id, x, seconds, steady)
		local holder = sprites[id]
		if not holder then
			return
		end
		local startX = holder.Position.X.Offset
		local baseY = TutorialScene.FEET_Y - FighterSprite.FEET_ROW
		local started = os.clock()
		task.spawn(function()
			while holder.Parent do
				local t = math.min(1, (os.clock() - started) / seconds)
				local eased = if steady then t else t * t
				local bob = if t < 1 then -math.abs(math.round(math.sin(t * seconds * 14) * 2)) else 0
				holder.Position = UDim2.fromOffset(math.round(startX + (x - startX) * eased), baseY + bob)
				if t >= 1 then
					break
				end
				RunService.RenderStepped:Wait()
			end
		end)
	end

	function scene.say(speaker: string, text: string, color: Color3?)
		dialogue.frame.Visible = true
		nameplate.frame.Visible = true
		press.Visible = true
		speakerLabel.Text = string.upper(speaker)
		speakerLabel.TextColor3 = color or Colors.GoldHi
		line.Text = text
		line.MaxVisibleGraphemes = 0
		nextMark.Visible = false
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
		dialogue.frame.Visible = false
		nameplate.frame.Visible = false
		press.Visible = false
	end

	function scene.destroy()
		rainStep:Disconnect()
		keys:Disconnect()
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
