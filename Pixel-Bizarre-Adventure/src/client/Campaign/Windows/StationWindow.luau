--!strict
-- Hosts an older 320 x 180 station screen (Blacksmith, Clinic, Parlor, Hall
-- of Ancestors, Activities) in an 85% WindowKit window, so it opens like Bag
-- and Party: same veil, pop-in, header and close button.
--
-- The screen is drawn into `holder`, scaled to fit the window body, and its
-- old blue palette is swapped for the purple and gold MenuKit one as it
-- draws. Colours a screen sets later (button states, bars) are swapped too.

local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local CampaignUi = require(script.Parent.Parent.CampaignUi)
local WindowKit = require(script.Parent.WindowKit)

local Old = PixelUi.Colors
local Palette = CampaignUi.Colors
local New = MenuKit.Colors

local function key(color: Color3): string
	return color:ToHex()
end

-- Old fill -> new fill.
local FILLS: { [string]: Color3 } = {
	[key(Palette.Backdrop)] = New.PanelDark,
	[key(Old.Panel)] = New.Row,
	[key(Old.PanelLight)] = New.PanelMid,
	[key(Old.Sky)] = New.PanelMid,
	[key(Old.SkyLow)] = New.Header,
	[key(Palette.PurpleDark)] = New.Header,
	[key(Palette.Purple)] = New.Border,
	[key(Palette.Tile)] = New.Row,
	[key(Palette.TileEmpty)] = New.Input,
	[key(Palette.Locked)] = New.MutedFill,
	[key(Old.Button)] = New.PanelMid,
	[key(Old.ButtonHover)] = New.Header,
	[key(Old.Disabled)] = New.MutedFill,
	[key(Old.Ink)] = New.Border,
}
-- Old text -> new text.
local TEXTS: { [string]: Color3 } = {
	[key(Old.Text)] = New.Text,
	[key(Old.TextDim)] = New.Muted,
}

local function theme(item: Instance): { RBXScriptConnection }
	local hooks: { RBXScriptConnection } = {}
	local function swap(object: GuiObject, property: "BackgroundColor3" | "TextColor3", map: { [string]: Color3 })
		local function apply()
			local current = (object :: any)[property] :: Color3
			local replacement = map[key(current)]
			if replacement then (object :: any)[property] = replacement end
		end
		apply()
		table.insert(hooks, object:GetPropertyChangedSignal(property):Connect(apply))
	end
	local function visit(descendant: Instance)
		if not descendant:IsA("GuiObject") then return end
		-- Flatten hosted legacy screen's duplicate TopBar title so it reads as a clean
		-- balance strip inside the single WindowKit frame rather than a nested window.
		if descendant.Name == "TopBar" and descendant:IsA("Frame") then
			descendant.BackgroundTransparency = 1
			local dupTitle = descendant:FindFirstChild("Title")
			if dupTitle and dupTitle:IsA("TextLabel") then
				dupTitle.Visible = false
			end
			-- Center top stats/currency labels cleanly across all hosted stations.
			local balances = descendant:FindFirstChild("Balances")
			if balances and balances:IsA("TextLabel") then
				balances.Position = UDim2.fromOffset(0, 2)
				balances.Size = UDim2.fromOffset(220, 10)
				balances.TextXAlignment = Enum.TextXAlignment.Center
			end
			local yen = descendant:FindFirstChild("Yen")
			if yen and yen:IsA("TextLabel") then
				yen.Position = UDim2.fromOffset(180, 2)
				yen.Size = UDim2.fromOffset(120, 10)
				yen.TextXAlignment = Enum.TextXAlignment.Center
			end
			local edge = descendant:FindFirstChild("Edge")
			if edge and edge:IsA("Frame") then
				edge.BackgroundColor3 = New.Divider
			end
			return
		end
		swap(descendant, "BackgroundColor3", FILLS)
		if descendant:IsA("TextLabel") or descendant:IsA("TextButton") or descendant:IsA("TextBox") then
			swap(descendant, "TextColor3", TEXTS)
		end
	end
	visit(item)
	for _, descendant in item:GetDescendants() do visit(descendant) end
	table.insert(hooks, item.DescendantAdded:Connect(visit))
	return hooks
end

export type Host = {
	-- A 320 x 180 frame to draw the screen into.
	holder: Frame,
	-- Starts swapping colours on what the screen drew into `holder`.
	theme: () -> (),
	destroy: () -> (),
}

local StationWindow = {}

local STATION_BACKDROPS: { [string]: string } = {
	["BAZAAR"] = "StationBazaarLuxury",
	["SHOP"] = "StationBazaarLuxury",
	["THE BLACKSMITH"] = "StationBlacksmith",
	["BLACKSMITH"] = "StationBlacksmith",
	["EXPEDITION BOARD"] = "StationExpeditionBoard",
	["CYBERWARE CLINIC"] = "StationCatacombs",
}

function StationWindow.open(layer: Frame, name: string, title: string, onClose: () -> ()): Host
	local window = WindowKit.window(layer, name, title, onClose)
	local bgKey = STATION_BACKDROPS[string.upper(title)]
	if bgKey then
		window.setBackdrop(WindowKit.asset(bgKey))
	end
	local bodyW, bodyH = WindowKit.WINDOW_W - 16, WindowKit.WINDOW_H - WindowKit.BODY_Y - 10
	local scale = math.min(bodyW / 320, bodyH / 180)
	local holder = PixelUi.frame(window.body, "Station",
		8 + math.floor((bodyW - 320 * scale) / 2),
		4 + math.floor((bodyH - 180 * scale) / 2),
		320, 180)
	holder.ClipsDescendants = true
	local fit = Instance.new("UIScale")
	fit.Scale = scale
	fit.Parent = holder
	local hooks: { RBXScriptConnection } = {}
	local closed = false
	return {
		holder = holder,
		theme = function()
			hooks = theme(holder)
			if bgKey then
				for _, child in holder:GetChildren() do
					if child:IsA("Frame") then
						child.BackgroundTransparency = 0.55
					end
				end
			end
		end,
		destroy = function()
			if closed then return end
			closed = true
			for _, hook in hooks do hook:Disconnect() end
			window.destroy()
		end,
	}
end

return StationWindow
