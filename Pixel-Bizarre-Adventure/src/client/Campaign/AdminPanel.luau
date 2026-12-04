--!strict
-- Studio / Owner-only Admin Panel for fast playtesting across all 5 Parts.
-- Toggled via F4 or the small DEV pill in the bottom-left corner.
-- Hidden for non-owners in live servers; server also enforces authorization.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.Windows.WindowKit)
local Screen = require(script.Parent.Screen)

local Colors = MenuKit.Colors

local AdminPanel = {}

function AdminPanel.isAllowed(): boolean
	if RunService:IsStudio() then
		return true
	end
	local player = Players.LocalPlayer
	return player ~= nil and game.CreatorId ~= 0 and player.UserId == game.CreatorId
end

function AdminPanel.mount(root: Frame, actions: Screen.Actions)
	if not AdminPanel.isAllowed() then
		return
	end

	local layer = WindowKit.frame(root, "AdminLayer", 0, 0, WindowKit.W, WindowKit.H)
	layer.ZIndex = 90
	local scale = Instance.new("UIScale")
	scale.Scale = 0.5
	scale.Parent = layer

	-- Small unobtrusive DEV toggle pill in the bottom-left corner.
	local toggle = WindowKit.button(layer, "DevToggle", 8, WindowKit.H - 28, 54, 20, "DEV F4", "Gold", MenuKit.TINY)
	toggle.frame.ZIndex = 92

	local panel = MenuKit.panel(layer, "AdminWindow", 140, 44, 360, 272, "DEV ADMIN PANEL")
	panel.frame.ZIndex = 95
	panel.frame.Visible = false
	local body = PixelUi.frame(panel.frame, "Body", 0, 24, 360, 248)

	local closeBtn = WindowKit.button(panel.frame, "Close", 332, 3, 22, 16, "X", "Normal", MenuKit.SMALL)
	closeBtn.frame.ZIndex = 96

	local function setOpen(open: boolean)
		panel.frame.Visible = open
	end
	toggle.button.Activated:Connect(function()
		setOpen(not panel.frame.Visible)
	end)
	closeBtn.button.Activated:Connect(function()
		setOpen(false)
	end)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.F4 then
			setOpen(not panel.frame.Visible)
		end
	end)

	local function sendAdmin(command: string, value: any?, label: string)
		actions.submit({ kind = "DevAdmin", command = command, value = value })
		actions.toast(`DEV: {label}`)
	end

	-- Progression & Currency
	WindowKit.label(body, "ProgTitle", 12, 8, 336, 14, "PROGRESSION & RESOURCES", MenuKit.SMALL, Colors.Gold)
	local unlockAll = WindowKit.button(body, "UnlockAll", 12, 26, 212, 26, "UNLOCK ALL PARTS & NODES", "Primary", MenuKit.TINY)
	unlockAll.button.Activated:Connect(function()
		sendAdmin("UnlockAll", nil, "Unlocked all Parts & Nodes")
	end)
	local addYen = WindowKit.button(body, "AddYen", 232, 26, 116, 26, "+1000 YEN", "Gold", MenuKit.TINY)
	addYen.button.Activated:Connect(function()
		sendAdmin("AddYen", 1000, "+1000 Yen")
	end)

	-- Level Presets
	WindowKit.label(body, "LvTitle", 12, 62, 336, 14, "SET CHARACTER LEVEL", MenuKit.SMALL, Colors.Gold)
	local levels = { 1, 10, 25, 50 }
	for i, lv in levels do
		local btn = WindowKit.button(body, `Lv{lv}`, 12 + (i - 1) * 86, 80, 80, 24, `LV {lv}`, "Normal", MenuKit.TINY)
		btn.button.Activated:Connect(function()
			sendAdmin("SetLevel", lv, `Level set to {lv}`)
		end)
	end

	-- Direct Part Jump
	WindowKit.label(body, "JumpTitle", 12, 116, 336, 14, "JUMP DIRECTLY TO PART MAP", MenuKit.SMALL, Colors.Gold)
	for part = 1, 5 do
		local btn = WindowKit.button(body, `Part{part}`, 12 + (part - 1) * 68, 134, 62, 28, `PART {part}`, "Normal", MenuKit.TINY)
		btn.button.Activated:Connect(function()
			sendAdmin("JumpPart", part, `Jumped to Part {part}`)
			setOpen(false)
		end)
	end

	-- Navigation
	WindowKit.label(body, "NavTitle", 12, 174, 336, 14, "NAVIGATION", MenuKit.SMALL, Colors.Gold)
	local goHub = WindowKit.button(body, "GoHub", 12, 192, 164, 26, "RETURN TO HUB", "Normal", MenuKit.TINY)
	goHub.button.Activated:Connect(function()
		actions.submit({ kind = "Navigate", destination = "Hub" })
		setOpen(false)
	end)
	local goMap = WindowKit.button(body, "GoMap", 184, 192, 164, 26, "OPEN ACT MAP", "Normal", MenuKit.TINY)
	goMap.button.Activated:Connect(function()
		actions.submit({ kind = "Navigate", destination = "ActMap" })
		setOpen(false)
	end)

	WindowKit.label(body, "Note", 12, 226, 336, 14, "STUDIO & OWNER ONLY  ·  PRESS F4 TO TOGGLE", MenuKit.TINY, Colors.Muted, Enum.TextXAlignment.Center)
end

return AdminPanel
