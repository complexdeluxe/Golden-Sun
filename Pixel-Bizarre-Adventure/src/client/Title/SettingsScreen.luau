--!strict
-- Full 4-tab Settings screen:
--   1. COMBAT & QTE  — QTE timing mode, colorblind dashed ring, menacing FX, quick volumes
--   2. AUDIO & OST   — Live-preview Master (default 50%), BGM (JoJo OST), SFX & Stand Cries + Mute toggle
--   3. VIDEO & PIXEL — Title BG Scroll, Star Spin, Menacing FX & Hit Shake, Pixel Crispness
--   4. CONTROLS      — Full keyboard, mouse, and controller reference

local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.MenuKit)
local ClientSettings = require(script.Parent.Parent.Settings.ClientSettings)
local Audio = require(script.Parent.Parent.Audio.Audio)
local MenuMotion = require(script.Parent.MenuMotion)

local Colors = MenuKit.Colors

export type Callbacks = {
	back: () -> (),
	toast: (message: string) -> (),
}

export type Page = { root: Frame, destroy: () -> () }

local SettingsScreen = {}

local QTE_HINT: { [string]: string } = {
	Manual = "Manual = contracting ring (tighter, snappier timing window)",
	AutoGood = "Auto = every timing check lands a Good",
	UntimedCue = "Cue = press when the cue shows, no timing",
}

type TabId = "Combat" | "Audio" | "Video" | "Controls"

function SettingsScreen.new(canvas: Frame, callbacks: Callbacks): Page
	local root = PixelUi.frame(canvas, "Settings", 0, 0, 640, 360)
	root.ZIndex = 10
	local connections: { RBXScriptConnection } = {}
	local closed = false
	local saving = false
	local warnedUnsaved = false
	local activeTab: TabId = "Combat"

	local saved = ClientSettings.get()
	local draft = table.clone(saved)
	local refresh: () -> ()

	MenuKit.veil(root, 0.45)
	MenuKit.banner(root, "SETTINGS", "AUDIO, COMBAT QTE ACCESSIBILITY, PIXEL VISUALS & CONTROLS")

	local categories = MenuKit.panel(root, "Categories", 16, 48, 158, 264, "CATEGORIES").frame
	local tabDefs: { { id: TabId, label: string, heading: string } } = {
		{ id = "Combat", label = "COMBAT & QTE", heading = "COMBAT & QTE  +  QUICK AUDIO" },
		{ id = "Audio", label = "AUDIO & OST", heading = "AUDIO & JOJO OST MIXER" },
		{ id = "Video", label = "VIDEO & PIXEL", heading = "VIDEO, PIXEL & TITLE VISUALS" },
		{ id = "Controls", label = "CONTROLS", heading = "CONTROLS & SHORTCUTS" },
	}
	local tabButtons: { [TabId]: MenuKit.Button } = {}
	for i, tab in tabDefs do
		local button = MenuKit.button(categories, tab.id, 10, 30 + (i - 1) * 36, 138, 28, tab.label, "Normal", MenuKit.SMALL, true)
		tabButtons[tab.id] = button
		table.insert(connections, button.button.Activated:Connect(function()
			activeTab = tab.id
			refresh()
		end))
	end

	local cardPanel = MenuKit.panel(root, "ContentCard", 186, 48, 438, 264, "COMBAT & QTE  +  QUICK AUDIO")
	local card = cardPanel.frame
	local cardHeading = card:FindFirstChild("Title") :: TextLabel?

	local tabPages: { [TabId]: Frame } = {}
	for _, tab in tabDefs do
		local pageFrame = PixelUi.frame(card, `Page_{tab.id}`, 0, 24, 438, 240)
		pageFrame.Visible = tab.id == activeTab
		tabPages[tab.id] = pageFrame
	end

	local function rowTitle(parent: Frame, name: string, y: number, text: string, note: string?): TextLabel?
		MenuKit.label(parent, name, 16, y, 240, 14, text, MenuKit.SMALL, Colors.Text)
		if note then
			return MenuKit.label(parent, `{name}Note`, 16, y + 13, 250, 10, note, MenuKit.TINY, Colors.Muted)
		end
		return nil
	end

	local function previewAudio()
		Audio.setVolumes(draft.masterVolume, draft.musicVolume, draft.sfxVolume)
	end

	-- Shared control collections so all tabs stay in sync with `draft`.
	type Toggle = { on: MenuKit.Button, off: MenuKit.Button, key: string }
	local toggles: { Toggle } = {}
	local sliders: { { key: string, slider: MenuKit.Slider } } = {}

	local function addToggle(parent: Frame, name: string, y: number, key: string)
		local on = MenuKit.button(parent, `{name}On`, 332, y, 44, 21, "ON")
		local off = MenuKit.button(parent, `{name}Off`, 380, y, 44, 21, "OFF")
		table.insert(toggles, { on = on, off = off, key = key })
		table.insert(connections, on.button.Activated:Connect(function()
			(draft :: any)[key] = true
			refresh()
		end))
		table.insert(connections, off.button.Activated:Connect(function()
			(draft :: any)[key] = false
			refresh()
		end))
	end

	local function addVolume(parent: Frame, name: string, y: number, text: string, key: string, color: Color3, note: string?)
		rowTitle(parent, name, y, text, note)
		local slider = MenuKit.slider(parent, `{name}Slider`, 240, y + 1, 146, color, function(percent)
			(draft :: any)[key] = percent
			previewAudio()
			refresh()
		end)
		table.insert(sliders, { key = key, slider = slider })
	end

	-- TAB 1: COMBAT & QTE ----------------------------------------------------
	local combatPage = tabPages.Combat
	local qteNote = rowTitle(combatPage, "Qte", 8, "TIMED RING QTE MODE", "") :: TextLabel
	local modeButtons = {
		{ mode = "Manual", button = MenuKit.button(combatPage, "Manual", 240, 6, 64, 22, "MANUAL") },
		{ mode = "AutoGood", button = MenuKit.button(combatPage, "Auto", 308, 6, 60, 22, "AUTO") },
		{ mode = "UntimedCue", button = MenuKit.button(combatPage, "Cue", 372, 6, 52, 22, "CUE") },
	}
	rowTitle(combatPage, "Colorblind", 44, "COLORBLIND DASHED QTE RING", "High-contrast white dashed overlap ring on gold window")
	addToggle(combatPage, "Colorblind", 43, "colorblindRing")
	rowTitle(combatPage, "Menacing", 80, "MENACING FX & HIT SHAKE", "Menacing glyphs on Bizarre names and heavy strikes")
	addToggle(combatPage, "Menacing", 79, "menacingFx")
	MenuKit.divider(combatPage, 14, 114, 410)
	addVolume(combatPage, "QuickMaster", 124, "MASTER VOLUME", "masterVolume", Colors.Gold)
	addVolume(combatPage, "QuickMusic", 156, "BGM (JOJO OST)", "musicVolume", Colors.Lavender)
	addVolume(combatPage, "QuickSfx", 188, "SFX & STAND CRIES", "sfxVolume", Colors.Pink)

	-- TAB 2: AUDIO & OST -----------------------------------------------------
	local audioPage = tabPages.Audio
	addVolume(audioPage, "Master", 8, "MASTER VOLUME", "masterVolume", Colors.Gold, "Scales Title OST, Morioh Hub radio, Battle OST & SFX (default 50%)")
	addVolume(audioPage, "Music", 48, "BGM (JOJO OST)", "musicVolume", Colors.Lavender, "Opening villain theme, Morioh Day/Night OST, and Battle tracks")
	addVolume(audioPage, "Sfx", 88, "SFX & STAND CRIES", "sfxVolume", Colors.Pink, "Hits, QTE chimes, car booms, train pass & Diamond shatter")
	rowTitle(audioPage, "MuteFocus", 128, "MUTE WHEN WINDOW UNFOCUSED", "Automatically mute audio when tabbed away from Roblox")
	addToggle(audioPage, "MuteFocus", 127, "muteUnfocused")
	MenuKit.divider(audioPage, 14, 162, 410)
	rowTitle(audioPage, "MuteRow", 172, "QUICK AUDIO PRESETS", "Instant live preview — press APPLY & SAVE to keep")
	local muteBtn = MenuKit.button(audioPage, "Mute", 240, 172, 58, 22, "MUTE", "Danger", MenuKit.TINY)
	local softBtn = MenuKit.button(audioPage, "Soft", 302, 172, 58, 22, "50% BASE", "Gold", MenuKit.TINY)
	local fullBtn = MenuKit.button(audioPage, "Full", 364, 172, 58, 22, "100%", nil, MenuKit.TINY)
	table.insert(connections, muteBtn.button.Activated:Connect(function()
		draft.masterVolume = 0
		previewAudio()
		refresh()
	end))
	table.insert(connections, softBtn.button.Activated:Connect(function()
		draft.masterVolume = 50
		draft.musicVolume = 70
		draft.sfxVolume = 90
		previewAudio()
		refresh()
	end))
	table.insert(connections, fullBtn.button.Activated:Connect(function()
		draft.masterVolume = 100
		previewAudio()
		refresh()
	end))

	-- TAB 3: VIDEO & PIXEL ---------------------------------------------------
	local videoPage = tabPages.Video
	rowTitle(videoPage, "TitleScroll", 10, "TITLE BACKGROUND SCROLL", "Drifting pixel star backdrop behind the Title Screen")
	addToggle(videoPage, "TitleScroll", 9, "titleScroll")
	rowTitle(videoPage, "TitleSpin", 46, "TITLE LOGO STAR SPIN", "Off: logo star rocks gently; On: continuous full spin")
	addToggle(videoPage, "TitleSpin", 45, "titleSpin")
	rowTitle(videoPage, "VideoMenacing", 82, "MENACING GLYPHS & HIT SHAKE", "Floating menacing katakana and camera impact shake")
	addToggle(videoPage, "VideoMenacing", 81, "menacingFx")
	rowTitle(videoPage, "VideoColorblind", 118, "HIGH-CONTRAST QTE RING", "Dashed white ring over gold timing target")
	addToggle(videoPage, "VideoColorblind", 117, "colorblindRing")
	rowTitle(videoPage, "ViewportFill", 154, "FILL VIEWPORT SMOOTHLY", "On: fill edge-to-edge smoothly; Off: lock to integer pixel steps")
	addToggle(videoPage, "ViewportFill", 153, "viewportFill")
	MenuKit.divider(videoPage, 14, 190, 410)
	MenuKit.label(videoPage, "PixelNote", 16, 196, 406, 26, "PIXEL SCALING: NEAREST-NEIGHBOR CRISP FILTERING ENABLED.", MenuKit.TINY, Colors.Muted)

	-- TAB 4: CONTROLS --------------------------------------------------------
	local controlsPage = tabPages.Controls
	local bindings = {
		{ key = "CLICK / SPACE", action = "Trigger Timing Ring QTE, Defend QTE & Advance Dialogue" },
		{ key = "W A S D / ARROWS", action = "Walk around Morioh Hub & navigate menus" },
		{ key = "CLICK BUILDING", action = "Open Station (Bazaar, Blacksmith, Clinic, Parlor, Hall)" },
		{ key = "CLICK FIGHTER", action = "Inspect Fighter stats, skills & status durations" },
		{ key = "1X / 2X / 4X", action = "Cycle battle animation & turn speed" },
		{ key = "F4 (DEV)", action = "Toggle Developer Admin Panel (Level, Unlock, Yen, Bloodlines)" },
		{ key = "ESC", action = "Close active popup / return to Hub" },
	}
	for i, b in bindings do
		local yy = 10 + (i - 1) * 30
		local keyPill = MenuKit.panel(controlsPage, `Key{i}`, 14, yy, 118, 22, nil, Colors.Gold, Colors.Header).frame
		MenuKit.label(keyPill, "KeyTxt", 4, 0, 110, 22, b.key, MenuKit.TINY, Colors.GoldHi, Enum.TextXAlignment.Center)
		MenuKit.label(controlsPage, `Act{i}`, 142, yy + 3, 282, 18, b.action, MenuKit.TINY, Colors.Text)
	end

	local back = MenuKit.button(root, "Back", 16, 322, 96, 26, "< BACK", nil, MenuKit.TEXT)
	local status = MenuKit.label(root, "Status", 120, 322, 250, 26, "", MenuKit.TINY, Colors.Muted, Enum.TextXAlignment.Center)
	local reset = MenuKit.button(root, "Reset", 376, 322, 120, 26, "RESET DEFAULTS")
	local apply = MenuKit.button(root, "Apply", 506, 322, 118, 26, "APPLY & SAVE", "Primary", MenuKit.TEXT)
	local stopBackHover = MenuMotion.hover(back.frame, { trigger = back.button :: GuiObject })

	MenuMotion.slideIn({ categories, card }, MenuMotion.CONFIG.slideDistance, 0.05, 0.1)
	for _, item in { back.frame, reset.frame, apply.frame, status } :: { GuiObject } do
		MenuMotion.fadeIn(item, nil, 0.15)
	end

	local function differs(): boolean
		for key, value in draft :: any do
			if (saved :: any)[key] ~= value then
				return true
			end
		end
		return false
	end

	function refresh()
		if closed then
			return
		end
		for _, tab in tabDefs do
			tabButtons[tab.id].setStyle(if activeTab == tab.id then "Gold" else "Normal")
			tabPages[tab.id].Visible = activeTab == tab.id
			if activeTab == tab.id and cardHeading then
				cardHeading.Text = tab.heading
			end
		end
		for _, entry in modeButtons do
			entry.button.setStyle(if draft.qteMode == entry.mode then "Gold" else "Normal")
		end
		qteNote.Text = QTE_HINT[draft.qteMode] or ""
		for _, t in toggles do
			local value = (draft :: any)[t.key]
			t.on.setStyle(if value then "Gold" else "Normal")
			t.off.setStyle(if value then "Normal" else "Gold")
		end
		for _, entry in sliders do
			entry.slider.set((draft :: any)[entry.key])
		end
		PixelUi.setIntegerLock(not draft.viewportFill)
		Audio.setMuteWhenUnfocused(draft.muteUnfocused)
		local dirty = differs()
		apply.setStyle(if saving then "Muted" elseif dirty then "Primary" else "Normal")
		apply.setText(if saving then "SAVING..." else "APPLY & SAVE")
		status.Text = if dirty then "UNSAVED CHANGES" else ""
		status.TextColor3 = Colors.Gold
	end

	for _, entry in modeButtons do
		table.insert(connections, entry.button.button.Activated:Connect(function()
			draft.qteMode = entry.mode :: any
			refresh()
		end))
	end
	table.insert(connections, reset.button.Activated:Connect(function()
		draft = table.clone(ClientSettings.DEFAULTS)
		previewAudio()
		refresh()
		callbacks.toast("Defaults filled in (Master 50%). Apply & Save to keep them.")
	end))
	table.insert(connections, apply.button.Activated:Connect(function()
		if saving then
			return
		end
		if not differs() then
			callbacks.toast("Nothing to save.")
			return
		end
		saving = true
		refresh()
		local ok, message = ClientSettings.save(draft)
		saving = false
		if closed then
			return
		end
		if ok then
			saved = ClientSettings.get()
			draft = table.clone(saved)
			previewAudio()
			warnedUnsaved = false
			callbacks.toast("Settings saved.")
		else
			callbacks.toast(message or "Couldn't save settings.")
		end
		refresh()
	end))
	table.insert(connections, back.button.Activated:Connect(function()
		if saving then
			return
		end
		if differs() and not warnedUnsaved then
			warnedUnsaved = true
			callbacks.toast("Unsaved changes. Press BACK again to discard.")
			return
		end
		-- Revert audio preview if discarded.
		Audio.setVolumes(saved.masterVolume, saved.musicVolume, saved.sfxVolume)
		callbacks.back()
	end))

	refresh()

	return {
		root = root,
		destroy = function()
			closed = true
			stopBackHover()
			for _, connection in connections do
				connection:Disconnect()
			end
			root:Destroy()
		end,
	}
end

return SettingsScreen
