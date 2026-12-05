--!strict
-- Holy War X-inspired custom top-right Player List replacing Roblox's default CoreGui leaderboard.
-- Shows each player in the server as a compact dark-gold ornate card:
--   - Avatar thumbnail inside their tiered LevelFrame
--   - Guild/Gang crest (or clean muted "X" emblem when unaffiliated)
--   - Affiliation / Bloodline line + Player Name + Level pill
--   - Quick Friend / Party invite mini-buttons (and click-to-inspect!)

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local LevelFrame = require(script.Parent.LevelFrame)

local Colors = MenuKit.Colors

local HolyWarPlayerList = {}

export type Options = {
	getLocalLevel: () -> number,
	getLocalClan: () -> string?,
	toast: (message: string) -> (),
	onInspect: ((player: Player) -> ())?,
}

export type Handle = {
	refresh: () -> (),
	destroy: () -> (),
}

function HolyWarPlayerList.mount(parent: Instance, options: Options): Handle
	-- Permanently hide the default Roblox top-right PlayerList.
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	end)

	local layer = PixelUi.frame(parent, "HolyWarPlayerList", 0, 0, 640, 360)
	layer.ZIndex = 45
	local scale = Instance.new("UIScale")
	scale.Scale = 0.5
	scale.Parent = layer

	-- Compact top-right stack below the small Server Age header (y = 32).
	local container = PixelUi.frame(layer, "Cards", 640 - 154, 34, 148, 220)
	container.ZIndex = 45
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 4)
	list.HorizontalAlignment = Enum.HorizontalAlignment.Right
	list.Parent = container

	local cards: { [Player]: Frame } = {}
	local conns: { RBXScriptConnection } = {}
	local destroyed = false

	local function buildCard(player: Player, order: number): Frame
		local isLocal = player == Players.LocalPlayer
		local lv = if isLocal then options.getLocalLevel() else (player:GetAttribute("PbaLevel") :: number? or 1)
		local clan = if isLocal then options.getLocalClan() else (player:GetAttribute("PbaClan") :: string?)

		-- Dark ornate metallic bar (Holy War X profile card silhouette)
		local card = PixelUi.frame(container, `Plr_{player.UserId}`, 0, 0, 148, 26, Color3.fromRGB(22, 16, 36))
		card.LayoutOrder = order
		card.ZIndex = 46
		local stroke = Instance.new("UIStroke")
		stroke.Color = if isLocal then Colors.Gold else Colors.Border
		stroke.Thickness = 1.5
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = card

		-- Subtle gold left/right corner accents (Holy War X beveled trim)
		PixelUi.frame(card, "TrimTop", 0, 0, 148, 1, Color3.fromRGB(168, 128, 62)).ZIndex = 47
		PixelUi.frame(card, "TrimBot", 0, 25, 148, 1, Color3.fromRGB(84, 58, 118)).ZIndex = 47

		-- Avatar box with LevelFrame border!
		local avatarBox = PixelUi.frame(card, "Avatar", 3, 2, 22, 22, Colors.Input)
		avatarBox.ZIndex = 48
		local avatarImg = Instance.new("ImageLabel")
		avatarImg.Name = "Thumb"
		avatarImg.BackgroundTransparency = 1
		avatarImg.Size = UDim2.fromScale(1, 1)
		avatarImg.ZIndex = 48
		avatarImg.Parent = avatarBox
		task.spawn(function()
			local ok, thumb = pcall(function()
				return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
			end)
			if ok and thumb and avatarImg.Parent then
				avatarImg.Image = thumb
			end
		end)
		LevelFrame.apply(avatarBox, lv, 50)

		-- Clan/Guild emblem pill (shows muted "X" if unaffiliated, per design!)
		local emblem = PixelUi.frame(card, "ClanEmblem", 28, 5, 14, 16, Color3.fromRGB(34, 24, 54))
		emblem.ZIndex = 48
		local emblemStroke = Instance.new("UIStroke")
		emblemStroke.Color = if clan and clan ~= "" then Colors.Gold else Color3.fromRGB(92, 74, 122)
		emblemStroke.Thickness = 1
		emblemStroke.Parent = emblem
		local emblemTxt = MenuKit.label(emblem, "Icon", 0, 0, 14, 16, if clan and clan ~= "" then string.sub(string.upper(clan), 1, 1) else "X", 8, if clan and clan ~= "" then Colors.GoldHi else Colors.Muted, Enum.TextXAlignment.Center)
		emblemTxt.ZIndex = 49

		-- Clan / Affiliation top line + Display Name bottom line
		local topLine = MenuKit.label(card, "Clan", 45, 2, 76, 10, if clan and clan ~= "" then string.upper(clan) else "NO AFFILIATION", 7, Colors.Muted)
		topLine.ZIndex = 48
		local nameLine = MenuKit.label(card, "Name", 45, 12, 76, 12, string.upper(player.DisplayName), 8, if isLocal then Colors.GoldHi else Colors.Text)
		nameLine.ZIndex = 48

		-- Level pill on right + mini action icons for other players
		local lvTag = MenuKit.label(card, "Lv", 120, 2, 25, 10, `LV{lv}`, 7, Colors.Gold, Enum.TextXAlignment.Right)
		lvTag.ZIndex = 48

		if not isLocal then
			local partyBtn = PixelUi.button(card, "Invite", 126, 13, 18, 10, "+P")
			partyBtn.FontFace = PixelUi.FONT
			partyBtn.TextSize = 7
			partyBtn.TextColor3 = Colors.GoldHi
			partyBtn.BackgroundColor3 = Color3.fromRGB(48, 32, 82)
			partyBtn.BackgroundTransparency = 0
			partyBtn.ZIndex = 51
			partyBtn.Activated:Connect(function()
				options.toast(`Party invite sent to {player.DisplayName}!`)
			end)
		end

		local inspectHit = PixelUi.button(card, "InspectHit", 0, 0, 122, 26, "")
		inspectHit.ZIndex = 49
		inspectHit.Activated:Connect(function()
			if options.onInspect then
				options.onInspect(player)
			else
				options.toast(`{player.DisplayName}  ·  LV {lv}  ·  {if clan and clan ~= "" then clan else "No Affiliation"}`)
			end
		end)

		return card
	end

	local function rebuild()
		if destroyed then return end
		for _, frame in cards do
			frame:Destroy()
		end
		table.clear(cards)
		local listPlayers = Players:GetPlayers()
		table.sort(listPlayers, function(a, b)
			if a == Players.LocalPlayer then return true end
			if b == Players.LocalPlayer then return false end
			return a.DisplayName < b.DisplayName
		end)
		for i, player in listPlayers do
			cards[player] = buildCard(player, i)
		end
	end

	table.insert(conns, Players.PlayerAdded:Connect(rebuild))
	table.insert(conns, Players.PlayerRemoving:Connect(function()
		task.defer(rebuild)
	end))
	rebuild()

	return {
		refresh = rebuild,
		destroy = function()
			destroyed = true
			for _, c in conns do
				c:Disconnect()
			end
			layer:Destroy()
		end,
	}
end

return HolyWarPlayerList
