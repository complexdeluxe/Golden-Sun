--!strict
-- Settings, laid out like the Settings concept (build_menu_ui_concepts.py,
-- screen 2). COMBAT & QTE is the working tab: QTE mode, the colorblind
-- dashed ring, menacing FX, the title's scroll and star spin, and the
-- three volumes. AUDIO & OST, VIDEO & PIXEL and CONTROLS are coming soon.
--
-- Changes are a draft until APPLY & SAVE, which saves them to the player's
-- profile on the server. RESET DEFAULTS fills the draft with the defaults.
-- BACK with unsaved changes asks once, then leaves without saving.

local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.MenuKit)
local ClientSettings = require(script.Parent.Parent.Settings.ClientSettings)
local MenuMotion = require(script.Parent.MenuMotion)

local Colors = MenuKit.Colors

export type Callbacks = {
	back: () -> (),
	toast: (message: string) -> (),
}

export type Page = { root: Frame, destroy: () -> () }

local SettingsScreen = {}

local QTE_HINT: { [string]: string } = {
	Manual = "Manual = contracting ring (1.15s / 0.75s window)",
	AutoGood = "Auto = every timing check lands a Good",
	UntimedCue = "Cue = press when the cue shows, no timing",
}

function SettingsScreen.new(canvas: Frame, callbacks: Callbacks): Page
	local root = PixelUi.frame(canvas, "Settings", 0, 0, 640, 360)
	root.ZIndex = 10
	local connections: { RBXScriptConnection } = {}
	local closed = false
	local saving = false
	local warnedUnsaved = false

	local saved = ClientSettings.get()
	local draft = table.clone(saved)
	local refresh: () -> ()

	MenuKit.veil(root, 0.45)
	MenuKit.banner(root, "SETTINGS", "AUDIO, COMBAT QTE ACCESSIBILITY, PIXEL VISUALS & CONTROLS")

	local categories = MenuKit.panel(root, "Categories", 16, 48, 158, 264, "CATEGORIES").frame
	local tabs = {
		{ id = "Combat", label = "COMBAT & QTE", live = true },
		{ id = "Audio", label = "AUDIO & OST", live = false },
		{ id = "Video", label = "VIDEO & PIXEL", live = false },
		{ id = "Controls", label = "CONTROLS", live = false },
	}
	for i, tab in tabs do
		local button = MenuKit.button(categories, tab.id, 10, 30 + (i - 1) * 36, 138, 28, tab.label, if tab.live then "Gold" else "Normal", MenuKit.SMALL, tab.live)
		if not tab.live then
			table.insert(connections, button.button.Activated:Connect(function()
				callbacks.toast(`{tab.label} settings are coming soon.`)
			end))
		end
	end

	local card = MenuKit.panel(root, "Combat", 186, 48, 438, 264, "COMBAT & QTE  +  QUICK AUDIO / PIXEL").frame
	local function rowTitle(name: string, y: number, text: string, note: string?): TextLabel?
		MenuKit.label(card, name, 16, y, 240, 14, text, MenuKit.SMALL, Colors.Text)
		if note then
			return MenuKit.label(card, `{name}Note`, 16, y + 13, 250, 10, note, MenuKit.TINY, Colors.Muted)
		end
		return nil
	end

	-- Row 1: QTE mode.
	local qteNote = rowTitle("Qte", 32, "TIMED RING QTE MODE", "") :: TextLabel
	local modeButtons = {
		{ mode = "Manual", button = MenuKit.button(card, "Manual", 240, 30, 64, 22, "MANUAL") },
		{ mode = "AutoGood", button = MenuKit.button(card, "Auto", 308, 30, 60, 22, "AUTO") },
		{ mode = "UntimedCue", button = MenuKit.button(card, "Cue", 372, 30, 52, 22, "CUE") },
	}

	-- On / off pairs.
	type Toggle = { on: MenuKit.Button, off: MenuKit.Button, key: string }
	local toggles: { Toggle } = {}
	local function toggle(name: string, y: number, key: string)
		local on = MenuKit.button(card, `{name}On`, 332, y, 44, 21, "ON")
		local off = MenuKit.button(card, `{name}Off`, 380, y, 44, 21, "OFF")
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
	rowTitle("Colorblind", 68, "COLORBLIND DASHED QTE RING", "High-contrast white dashed overlap ring on gold window")
	toggle("Colorblind", 67, "colorblindRing")
	rowTitle("Menacing", 104, "MENACING FX & HIT SHAKE", "Menacing glyphs on Bizarre names and big hits")
	toggle("Menacing", 103, "menacingFx")

	-- Title layers.
	rowTitle("Title", 140, "TITLE BG SCROLL & STAR SPIN", "Off: the logo star rocks gently")
	local scroll = MenuKit.button(card, "Scroll", 280, 137, 70, 21, "", nil, MenuKit.TINY)
	local spin = MenuKit.button(card, "Spin", 354, 137, 70, 21, "", nil, MenuKit.TINY)
	MenuKit.divider(card, 14, 170, 410)

	-- Volumes.
	local sliders: { { key: string, slider: MenuKit.Slider } } = {}
	local function volume(name: string, y: number, text: string, key: string, color: Color3)
		rowTitle(name, y, text)
		local slider = MenuKit.slider(card, `{name}Slider`, 240, y + 1, 146, color, function(percent)
			(draft :: any)[key] = percent
			refresh()
		end)
		table.insert(sliders, { key = key, slider = slider })
	end
	volume("Master", 180, "MASTER VOLUME", "masterVolume", Colors.Gold)
	volume("Music", 208, "BGM (JOJO OST)", "musicVolume", Colors.Lavender)
	volume("Sfx", 236, "SFX & STAND CRIES", "sfxVolume", Colors.Pink)

	local back = MenuKit.button(root, "Back", 16, 322, 96, 26, "< BACK", nil, MenuKit.TEXT)
	local status = MenuKit.label(root, "Status", 120, 322, 250, 26, "", MenuKit.TINY, Colors.Muted, Enum.TextXAlignment.Center)
	local reset = MenuKit.button(root, "Reset", 376, 322, 120, 26, "RESET DEFAULTS")
	local apply = MenuKit.button(root, "Apply", 506, 322, 118, 26, "APPLY & SAVE", "Primary", MenuKit.TEXT)
	local stopBackHover = MenuMotion.hover(back.frame, { trigger = back.button :: GuiObject })

	-- Opening: both panels rise from the bottom; BACK, RESET and APPLY fade in.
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
		for _, entry in modeButtons do
			entry.button.setStyle(if draft.qteMode == entry.mode then "Gold" else "Normal")
		end
		qteNote.Text = QTE_HINT[draft.qteMode] or ""
		for _, t in toggles do
			local value = (draft :: any)[t.key]
			t.on.setStyle(if value then "Gold" else "Normal")
			t.off.setStyle(if value then "Normal" else "Gold")
		end
		scroll.setText(if draft.titleScroll then "SCROLL: ON" else "SCROLL: OFF")
		scroll.setStyle(if draft.titleScroll then "Gold" else "Normal")
		spin.setText(if draft.titleSpin then "SPIN: ON" else "SPIN: OFF")
		spin.setStyle(if draft.titleSpin then "Gold" else "Normal")
		for _, entry in sliders do
			entry.slider.set((draft :: any)[entry.key])
		end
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
	table.insert(connections, scroll.button.Activated:Connect(function()
		draft.titleScroll = not draft.titleScroll
		refresh()
	end))
	table.insert(connections, spin.button.Activated:Connect(function()
		draft.titleSpin = not draft.titleSpin
		refresh()
	end))
	table.insert(connections, reset.button.Activated:Connect(function()
		draft = table.clone(ClientSettings.DEFAULTS)
		refresh()
		callbacks.toast("Defaults filled in. Apply & Save to keep them.")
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
			callbacks.toast("Unsaved changes. Press BACK again to leave without saving.")
			return
		end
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
