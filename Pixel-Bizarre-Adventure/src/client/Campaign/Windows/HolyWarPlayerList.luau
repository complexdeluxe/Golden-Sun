--!strict
-- Top-right custom Morioh Hub Player List (disables Roblox CoreGui PlayerList).
-- Guild emblem/tag renders ONLY for real Guild members; solo / unaffiliated
-- players show ONLY their username cleanly centered along X & Y.

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")

local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.WindowKit)
local LevelFrame = require(script.Parent.LevelFrame)
local PresetAvatar = require(script.Parent.Parent.Parent.Title.PresetAvatar)
local Appearance = require(game:GetService("ReplicatedStorage").Shared.Contracts.CharacterAppearanceTypes)

local HolyWarPlayerList = {}

local W = 148
local HEADER_H = 18
local ROW_H = 26
local MAX_ROWS = 6

export type Handle = {
	destroy: () -> (),
}

function HolyWarPlayerList.mount(
	parent: Frame,
	localLevel: () -> number,
	localName: () -> string,
	onInspectPlayer: ((player: Player) -> ())?
): Handle
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	end)

	local panel = MenuKit.panel(parent, "HolyWarPlayerList", WindowKit.W - W - 8, 52, W, HEADER_H + MAX_ROWS * (ROW_H + 2) + 6, nil, MenuKit.Colors.Gold, MenuKit.Colors.PanelDark)
	local box = panel.frame
	box.ZIndex = 6

	local header = WindowKit.frame(box, "Header", 2, 2, W - 4, HEADER_H - 2, MenuKit.Colors.Header)
	header.ZIndex = 7
	local titleLbl = WindowKit.label(header, "Title", 6, 0, W - 36, HEADER_H - 2, "PLAYERS IN MORIOH", MenuKit.TINY, MenuKit.Colors.GoldHi)
	titleLbl.ZIndex = 8
	local toggleBtn = WindowKit.button(box, "Collapse", W - 22, 3, 18, 13, "-", "Normal", MenuKit.TINY)
	toggleBtn.frame.ZIndex = 9

	local listFrame = WindowKit.frame(box, "Rows", 3, HEADER_H + 2, W - 6, MAX_ROWS * (ROW_H + 2))
	listFrame.ZIndex = 7

	local collapsed = false
	local rowFrames: { GuiObject } = {}
	local connections: { RBXScriptConnection } = {}
	local destroyed = false

	local function rebuild()
		if destroyed then return end
		for _, child in rowFrames do
			child:Destroy()
		end
		table.clear(rowFrames)

		local players = Players:GetPlayers()
		local count = math.min(MAX_ROWS, #players)
		box.Size = UDim2.fromOffset(W, if collapsed then HEADER_H + 4 else (HEADER_H + math.max(1, count) * (ROW_H + 2) + 6))
		listFrame.Visible = not collapsed
		if collapsed then return end

		for idx = 1, count do
			local plr = players[idx]
			local y = (idx - 1) * (ROW_H + 2)
			local isMe = plr == Players.LocalPlayer
			local lvAttr = plr:GetAttribute("PbaLevel")
			local lv = if isMe then localLevel() elseif type(lvAttr) == "number" then lvAttr else 1

			local row = WindowKit.inset(listFrame, `Player_{plr.UserId}`, 0, y, W - 6, ROW_H,
				if isMe then Color3.fromHex("#251942") else MenuKit.Colors.Row,
				if isMe then MenuKit.Colors.Gold else MenuKit.Colors.RowEdge)
			row.ZIndex = 7
			table.insert(rowFrames, row)

			-- Tiny avatar box + progressive LevelFrame
			local av = WindowKit.frame(row, "Avatar", 3, 3, 20, 20, MenuKit.Colors.PanelDark)
			av.ZIndex = 8
			LevelFrame.apply(av, lv, 12)
			local lookAttr = plr:GetAttribute("PBA_HubLook")
			if type(lookAttr) == "string" and lookAttr ~= "" then
				local skin, hair, tint = string.match(lookAttr, "^([^/]+)/([^/]+)/(.*)$")
				if skin and hair then
					local holder = WindowKit.frame(av, "MiniRig", 0, 0, 20, 20)
					holder.ClipsDescendants = true
					holder.ZIndex = 8
					local app: Appearance.Appearance = {
						skinToneId = skin :: Appearance.SkinToneId,
						hairStyleId = hair :: Appearance.HairStyleId,
						hairColorHex = if tint ~= "" then tint else nil,
					}
					PresetAvatar.mount(holder, app, nil, PresetAvatar.BattleFraming)
				end
			else
				local init = string.upper(string.sub(plr.DisplayName, 1, 1))
				WindowKit.label(av, "Initial", 0, 0, 20, 20, init, MenuKit.TINY, MenuKit.Colors.GoldHi, Enum.TextXAlignment.Center).ZIndex = 9
			end

			-- Guild badge strictly for REAL Guild members; hidden completely for solo players!
			local guildAttr = plr:GetAttribute("PbaGuild")
			local guildName = if type(guildAttr) == "string" and guildAttr ~= "" then string.upper(guildAttr) else nil
			local guildTagAttr = plr:GetAttribute("PbaGuildTag")
			local guildTag = if type(guildTagAttr) == "string" and guildTagAttr ~= "" then string.upper(guildTagAttr) else nil

			local rawName = if isMe and localName() ~= "" then localName() else plr.DisplayName
			local disp = string.upper(string.sub(rawName, 1, 13))

			if guildName then
				local emblem = WindowKit.inset(row, "GuildEmblem", 26, 5, 15, 16, MenuKit.Colors.PanelDark, MenuKit.Colors.Gold)
				emblem.ZIndex = 8
				local glbl = WindowKit.label(emblem, "G", 0, 0, 15, 16, guildTag or string.sub(guildName, 1, 1), MenuKit.TINY, MenuKit.Colors.GoldHi, Enum.TextXAlignment.Center)
				glbl.ZIndex = 9
				local gName = WindowKit.label(row, "Guild", 44, 2, 72, 9, guildName, MenuKit.TINY, MenuKit.Colors.Lavender, Enum.TextXAlignment.Center)
				gName.ZIndex = 8
				local nm = WindowKit.label(row, "Name", 44, 12, 72, 11, disp, MenuKit.TINY, if isMe then MenuKit.Colors.GoldHi else MenuKit.Colors.Text, Enum.TextXAlignment.Center)
				nm.ZIndex = 8
			else
				-- Solo player: ONLY centered username along X and Y (zero [H], zero bloodline)!
				local nm = WindowKit.label(row, "Name", 25, 0, 91, ROW_H, disp, MenuKit.SMALL, if isMe then MenuKit.Colors.GoldHi else MenuKit.Colors.Text, Enum.TextXAlignment.Center)
				nm.TextYAlignment = Enum.TextYAlignment.Center
				nm.ZIndex = 8
			end

			local lvLbl = WindowKit.label(row, "Lv", W - 32, 0, 24, ROW_H, `LV{lv}`, MenuKit.TINY, MenuKit.Colors.GoldHi, Enum.TextXAlignment.Right)
			lvLbl.TextYAlignment = Enum.TextYAlignment.Center
			lvLbl.ZIndex = 8

			if onInspectPlayer then
				local click = PixelUi.button(row, "Inspect", 0, 0, W - 6, ROW_H, "")
				click.ZIndex = 10
				click.MouseEnter:Connect(function()
					TweenService:Create(row, TweenInfo.new(0.08), { BackgroundColor3 = Color3.fromHex("#36265d") }):Play()
				end)
				click.MouseLeave:Connect(function()
					TweenService:Create(row, TweenInfo.new(0.08), {
						BackgroundColor3 = if isMe then Color3.fromHex("#251942") else MenuKit.Colors.Row,
					}):Play()
				end)
				click.Activated:Connect(function()
					onInspectPlayer(plr)
				end)
			end
		end
	end

	toggleBtn.button.Activated:Connect(function()
		collapsed = not collapsed
		toggleBtn.setText(if collapsed then "+" else "-")
		rebuild()
	end)

	local function watchPlayer(plr: Player)
		table.insert(connections, plr:GetAttributeChangedSignal("PbaLevel"):Connect(rebuild))
		table.insert(connections, plr:GetAttributeChangedSignal("PbaGuild"):Connect(rebuild))
		table.insert(connections, plr:GetAttributeChangedSignal("PBA_HubLook"):Connect(rebuild))
	end
	for _, p in Players:GetPlayers() do watchPlayer(p) end
	table.insert(connections, Players.PlayerAdded:Connect(function(p)
		watchPlayer(p)
		rebuild()
	end))
	table.insert(connections, Players.PlayerRemoving:Connect(function()
		task.defer(rebuild)
	end))

	rebuild()

	return {
		destroy = function()
			if destroyed then return end
			destroyed = true
			for _, conn in connections do conn:Disconnect() end
			box:Destroy()
		end,
	}
end

return HolyWarPlayerList
