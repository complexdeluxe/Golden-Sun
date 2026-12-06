--!strict
-- Studio / Allowlist-only Admin Panel for fast playtesting across all 5 Parts.
-- Toggled via F4 or the small DEV pill in the bottom-right corner.
-- Hidden for unauthorized players in live servers; server also enforces authorization.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local DevAuth = require(ReplicatedStorage.Shared.Core.DevAuth)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.Windows.WindowKit)
local Screen = require(script.Parent.Screen)

local Colors = MenuKit.Colors

local AdminPanel = {}

function AdminPanel.isAllowed(): boolean
	local player = Players.LocalPlayer
	return player ~= nil and DevAuth.isAllowed(player.UserId, RunService:IsStudio())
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

	-- Small unobtrusive DEV toggle pill in the bottom-right corner (clear of Expedition Board).
	local toggle = WindowKit.button(layer, "DevToggle", WindowKit.W - 60, WindowKit.H - 22, 52, 16, "DEV F4", "Gold", MenuKit.TINY)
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
	local keyConn = UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.F4 then
			setOpen(not panel.frame.Visible)
		end
	end)
	layer.Destroying:Once(function()
		keyConn:Disconnect()
	end)

	local function sendAdmin(command: string, value: any?, label: string)
		if actions.submit({ kind = "DevAdmin", command = command, value = value }) then
			actions.toast(`DEV: {label}`)
		end
	end

	-- Progression & Typed Yen / Level Inputs
	WindowKit.label(body, "ProgTitle", 12, 8, 336, 14, "PROGRESSION & RESOURCES", MenuKit.SMALL, Colors.Gold)
	local unlockAll = WindowKit.button(body, "UnlockAll", 12, 24, 165, 24, "UNLOCK PARTS", "Primary", MenuKit.TINY)
	unlockAll.button.Activated:Connect(function()
		sendAdmin("UnlockAll", nil, "Unlocked all Parts & Nodes")
	end)
	local unlockHall = WindowKit.button(body, "UnlockHall", 183, 24, 165, 24, "UNLOCK HALL & ECHOES", "Gold", MenuKit.TINY)
	unlockHall.button.Activated:Connect(function()
		sendAdmin("UnlockHall", true, "Unlocked Hall & Act Milestones")
	end)

	local function makeInput(name: string, x: number, y: number, w: number, placeholder: string): TextBox
		local box = WindowKit.inset(body, name, x, y, w, 22, Colors.Input, Colors.Border)
		local tb = Instance.new("TextBox")
		tb.Name = "Input"
		tb.Position = UDim2.fromOffset(6, 2)
		tb.Size = UDim2.fromOffset(w - 12, 18)
		tb.BackgroundTransparency = 1
		tb.FontFace = PixelUi.FONT
		tb.TextSize = MenuKit.SMALL
		tb.TextColor3 = Colors.GoldHi
		tb.PlaceholderText = placeholder
		tb.PlaceholderColor3 = Colors.Muted
		tb.ClearTextOnFocus = false
		tb.Text = ""
		tb.TextXAlignment = Enum.TextXAlignment.Left
		tb.Parent = box
		return tb
	end

	-- Custom Yen input (type any number)
	WindowKit.label(body, "YenTitle", 12, 54, 160, 12, "SET / ADD YEN", MenuKit.TINY, Colors.Gold)
	local yenInput = makeInput("YenBox", 12, 68, 120, "e.g. 50000")
	local setYenBtn = WindowKit.button(body, "SetYen", 138, 68, 100, 22, "SET YEN", "Gold", MenuKit.TINY)
	local addYenBtn = WindowKit.button(body, "AddYen", 244, 68, 104, 22, "+ ADD YEN", "Normal", MenuKit.TINY)
	setYenBtn.button.Activated:Connect(function()
		local n = tonumber(yenInput.Text) or 10000
		sendAdmin("SetYen", n, `Yen set to {math.floor(n)}`)
	end)
	addYenBtn.button.Activated:Connect(function()
		local n = tonumber(yenInput.Text) or 1000
		sendAdmin("AddYen", n, `+{math.floor(n)} Yen`)
	end)

	-- Custom Level input (1..100 to test every Level Frame milestone up to Lv 100 Joestar Star)
	WindowKit.label(body, "LvTitle", 12, 96, 160, 12, "SET LEVEL (1 - 100)", MenuKit.TINY, Colors.Gold)
	local lvInput = makeInput("LvBox", 12, 110, 120, "1 - 100")
	local setLvBtn = WindowKit.button(body, "SetLv", 138, 110, 100, 22, "SET LEVEL", "Gold", MenuKit.TINY)
	local maxLvBtn = WindowKit.button(body, "MaxLv", 244, 110, 104, 22, "LV 100 STAR", "Normal", MenuKit.TINY)
	setLvBtn.button.Activated:Connect(function()
		local n = math.clamp(math.floor(tonumber(lvInput.Text) or 25), 1, 100)
		sendAdmin("SetLevel", n, `Level set to {n}`)
	end)
	maxLvBtn.button.Activated:Connect(function()
		sendAdmin("SetLevel", 100, "Level set to 100 (Joestar Star Border)")
	end)

	-- Direct Part Jump
	WindowKit.label(body, "JumpTitle", 12, 138, 336, 12, "JUMP DIRECTLY TO PART MAP", MenuKit.TINY, Colors.Gold)
	for part = 1, 5 do
		local btn = WindowKit.button(body, `Part{part}`, 12 + (part - 1) * 68, 152, 62, 24, `PART {part}`, "Normal", MenuKit.TINY)
		btn.button.Activated:Connect(function()
			sendAdmin("JumpPart", part, `Jumped to Part {part}`)
			setOpen(false)
		end)
	end

	-- Quick Clan / Guild test triggers
	WindowKit.label(body, "ClanTitle", 12, 180, 336, 12, "QUICK CLAN / GUILD", MenuKit.TINY, Colors.Gold)
	local bJoe = WindowKit.button(body, "Joe", 12, 194, 78, 20, "JOESTAR", "Normal", MenuKit.TINY)
	local bBra = WindowKit.button(body, "Bra", 96, 194, 78, 20, "BRANDO", "Normal", MenuKit.TINY)
	local bGld = WindowKit.button(body, "Pas", 180, 194, 82, 20, "PASSIONE", "Normal", MenuKit.TINY)
	local bClr = WindowKit.button(body, "Clr", 268, 194, 80, 20, "NO GUILD", "Normal", MenuKit.TINY)
	bJoe.button.Activated:Connect(function() sendAdmin("SetBloodline", "joestar", "Bloodline -> Joestar") end)
	bBra.button.Activated:Connect(function() sendAdmin("SetBloodline", "brando", "Bloodline -> Brando") end)
	bGld.button.Activated:Connect(function() sendAdmin("SetGuild", "PASSIONE", "Guild -> PASSIONE") end)
	bClr.button.Activated:Connect(function() sendAdmin("SetGuild", "", "Cleared Guild") end)

	-- Navigation + 2-click Save Wipe
	local goHub = WindowKit.button(body, "GoHub", 12, 218, 108, 22, "TO HUB", "Normal", MenuKit.TINY)
	goHub.button.Activated:Connect(function()
		actions.submit({ kind = "Navigate", destination = "Hub" })
		setOpen(false)
	end)
	local goMap = WindowKit.button(body, "GoMap", 126, 218, 108, 22, "ACT MAP", "Normal", MenuKit.TINY)
	goMap.button.Activated:Connect(function()
		actions.submit({ kind = "Navigate", destination = "ActMap" })
		setOpen(false)
	end)
	local wipeArmedAt = -math.huge
	local wipeBtn = WindowKit.button(body, "WipeSave", 240, 218, 108, 22, "WIPE SAVE", "Danger", MenuKit.TINY)
	wipeBtn.button.Activated:Connect(function()
		local now = os.clock()
		if now - wipeArmedAt > 3 then
			wipeArmedAt = now
			wipeBtn.setText("CONFIRM WIPE?")
			task.delay(3, function()
				if os.clock() - wipeArmedAt >= 3 then wipeBtn.setText("WIPE SAVE") end
			end)
			return
		end
		wipeArmedAt = -math.huge
		wipeBtn.setText("WIPE SAVE")
		sendAdmin("WipeSave", nil, "Save data wiped cleanly back to Lv 1!")
		setOpen(false)
	end)

	WindowKit.label(body, "Note", 12, 226, 336, 14, "DEV ALLOWLIST & STUDIO  ·  PRESS F4 TO TOGGLE", MenuKit.TINY, Colors.Muted, Enum.TextXAlignment.Center)
end

return AdminPanel
