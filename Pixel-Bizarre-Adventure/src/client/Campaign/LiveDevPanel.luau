--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local DevAuth = require(ReplicatedStorage.Shared.Core.DevAuth)
local Catalog = require(ReplicatedStorage.Shared.Data.BuildCatalogData)
local Bloodline = require(ReplicatedStorage.Shared.Data.BloodlineTreeData)
local Starter = require(ReplicatedStorage.Shared.Data.CampaignStarter)
local Remote = require(ReplicatedStorage.Shared.Contracts.RemoteContract)
local Sprite = require(script.Parent.Parent.Battle.FighterSprite)

local GOLD, INK, VIOLET, ROW = Color3.fromHex("#F4CA4C"), Color3.fromHex("#170D29"), Color3.fromHex("#844AD6"), Color3.fromHex("#342052")
local TEXT, MUTED = Color3.fromHex("#F7F4FF"), Color3.fromHex("#C1ACD8")
local pages = { "Build", "Stats", "Life", "Bag", "Moves" }

local function start(playerGui: Instance)
	local localPlayer = Players.LocalPlayer
	if not localPlayer or not DevAuth.isAllowed(localPlayer.UserId, RunService:IsStudio()) then return end
	local remote = ReplicatedStorage.Shared:WaitForChild("LocalDevWorkbench")
	if not remote:IsA("RemoteFunction") then return end

	local gui = Instance.new("ScreenGui")
	gui.Name = "LiveDevPanel"
	gui.DisplayOrder = 100
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	gui.Parent = playerGui

	local function line(parent: Instance, class: string, name: string, title: string, height: number)
		local element = Instance.new(class) :: TextButton
		element.Name = name
		element.Size = UDim2.new(1, 0, 0, height)
		element.BackgroundColor3 = ROW
		element.BorderSizePixel = 0
		element.TextColor3 = TEXT
		element.Font = Enum.Font.GothamMedium
		element.TextSize = 13
		element.Text = title
		element.Parent = parent
		return element
	end

	local panel = Instance.new("Frame")
	panel.Name = "Workbench"
	panel.AnchorPoint = Vector2.new(0, 0.5)
	panel.Position = UDim2.new(0, 6, 0.54, 0)
	panel.Size = UDim2.new(0.42, -8, 0.68, 0)
	panel.BackgroundColor3 = INK
	panel.Visible = false
	panel.Parent = gui
	local limit = Instance.new("UISizeConstraint")
	limit.MinSize = Vector2.new(152, 150)
	limit.MaxSize = Vector2.new(268, 448)
	limit.Parent = panel
	local edge = Instance.new("UIStroke")
	edge.Color = VIOLET
	edge.Thickness = 1
	edge.Parent = panel

	local toggle = line(gui, "TextButton", "Toggle", "Test tools", 26)
	toggle.Size = UDim2.fromOffset(82, 26)
	toggle.Position = UDim2.new(0, 6, 0.5, -13)
	toggle.TextColor3 = GOLD
	local title = line(panel, "TextLabel", "Title", "Test workbench", 33)
	title.TextColor3 = GOLD
	local close = line(panel, "TextButton", "Close", "×", 30)
	close.Size = UDim2.fromOffset(32, 29)
	close.Position = UDim2.new(1, -33, 0, 2)

	local tabs = Instance.new("Frame")
	tabs.Size = UDim2.new(1, -12, 0, 27)
	tabs.Position = UDim2.fromOffset(6, 38)
	tabs.BackgroundTransparency = 1
	tabs.Parent = panel
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Padding = UDim.new(0, 2)
	tabLayout.Parent = tabs

	local status = line(panel, "TextLabel", "Status", "", 39)
	status.BackgroundTransparency = 1
	status.TextWrapped = true
	status.TextColor3 = MUTED
	status.Size = UDim2.new(1, -63, 0, 42)
	status.Position = UDim2.new(0, 6, 1, -44)
	local reload = line(panel, "TextButton", "Refresh", "Refresh", 23)
	reload.TextSize = 10
	reload.Size = UDim2.fromOffset(55, 23)
	reload.Position = UDim2.new(1, -57, 1, -33)
	local list = Instance.new("ScrollingFrame")
	list.Name = "Controls"
	list.Position = UDim2.fromOffset(6, 70)
	list.Size = UDim2.new(1, -12, 1, -116)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 4
	list.CanvasSize = UDim2.new()
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.ScrollingDirection = Enum.ScrollingDirection.Y
	list.Parent = panel
	local order = Instance.new("UIListLayout")
	order.SortOrder = Enum.SortOrder.LayoutOrder
	order.Padding = UDim.new(0, 4)
	order.Parent = list

	local tab = pages[1]
	local selected: { [string]: any }? = nil
	local busy = false
	local buttons: { [string]: TextButton } = {}
	local render: () -> ()
	local function sendCampaignAdmin(command: string, value: unknown?, confirmation: string?): boolean
		if busy then return false end
		local campaignFolder = ReplicatedStorage.Shared:FindFirstChild(Remote.Campaign.FolderName)
		local rf = if campaignFolder then campaignFolder:FindFirstChild(Remote.Campaign.SubmitCampaignAction.name) else nil
		if not rf or not rf:IsA("RemoteFunction") then
			status.Text = "Campaign server unavailable."
			return false
		end
		busy = true
		local ok, reply = pcall(function()
			return rf:InvokeServer({ kind = "DevAdmin", command = command, value = value })
		end)
		busy = false
		if ok and type(reply) == "table" and (reply :: any).ok then
			status.Text = confirmation or ("Applied • " .. command)
			if selected then
				if command == "SetBloodline" then (selected :: any).bloodlineId = value
				elseif command == "SetGuild" then (selected :: any).guild = value end
			end
			render()
			return true
		else
			status.Text = if ok and type(reply) == "table" then (reply :: any).message or "Admin action failed." else "Server unavailable."
			return false
		end
	end
	local function request(key: string, value: unknown?, confirmation: string?): boolean
		if busy then return false end
		busy = true
		local ok, reply = pcall(function() return remote:InvokeServer(key, value) end)
		busy = false
		if ok and type(reply) == "table" and reply.ok then
			selected = reply.state
			status.Text = confirmation or "Test profile ready"
			render()
			return true
		else
			status.Text = if ok and type(reply) == "table" then reply.message or "Action unavailable." else "Server unavailable."
			if key == "read" then selected = nil; render() end
			return false
		end
	end

	local index = 0
	local function row(class: string, name: string, caption: string, height: number)
		index += 1
		local node = line(list, class, name, caption, height)
		node.LayoutOrder = index
		return node
	end
	local function note(caption: string)
		local node = row("TextLabel", "Note", caption, 35)
		node.TextWrapped = true
		node.BackgroundTransparency = 1
		node.TextColor3 = MUTED
	end
	local function campaignAction(name: string, titleText: string, command: string, value: unknown?, isCurrent: boolean?)
		local button = row("TextButton", name, if isCurrent then "✓ " .. titleText else titleText, 28)
		if isCurrent then
			button.BackgroundColor3 = VIOLET
			button.TextColor3 = GOLD
		end
		button.Activated:Connect(function() sendCampaignAdmin(command, value, "Applied • " .. titleText) end)
	end
	local function action(name: string, titleText: string, key: string, value: unknown, isCurrent: boolean?)
		local button = row("TextButton", name, if isCurrent then "✓ " .. titleText else titleText, 28)
		if isCurrent then
			button.BackgroundColor3 = VIOLET
			button.TextColor3 = GOLD
		end
		button.Activated:Connect(function() request(key, value, "Applied • " .. titleText) end)
	end
	local function number(key: string, label: string, display: string, current: number)
		local node = row("TextBox", key, tostring(current), 29) :: any
		node.PlaceholderText = display
		node.ClearTextOnFocus = false
		node.FocusLost:Connect(function()
			if node.Text == tostring(current) then return end
			local value = tonumber(node.Text)
			if not value then
				status.Text = "Enter a whole number."
				node.Text = tostring(current)
				return
			end
			if not request(key, value, ("Saved • %s %s"):format(label, tostring(value))) then node.Text = tostring(current) end
		end)
	end
	local function heading(text: string)
		row("TextLabel", "Heading", text, 22).TextColor3 = GOLD
	end

	render = function()
		for _, item in list:GetChildren() do if item ~= order then item:Destroy() end end
		index = 0
		for name, b in buttons do b.BackgroundColor3 = if name == tab then VIOLET else ROW end
		local s = selected
		if not s then note("Finish the tutorial and enter Morioh, then refresh."); return end
		if tab == "Build" then
			local stand = Catalog.StandsById[s.stand or ""]
			local technique = Catalog.Techniques[s.technique]
			note(("Active Stand: %s\nActive Technique: %s"):format(if stand then stand.name else "None", technique or "None"))
			heading("Race • " .. Catalog.Races[s.race].label)
			for _, race in Catalog.RaceOrder do action(race, Catalog.Races[race].label, "race", race, s.race == race) end
			heading("Bloodline / Clan")
			campaignAction("ClanNone", "No Bloodline (common)", "SetBloodline", "common", (s.bloodlineId or "") == "common")
			for _, clan in {
				{ id = "joestar", label = "Joestar" },
				{ id = "brando", label = "Brando" },
				{ id = "zeppeli", label = "Zeppeli" },
				{ id = "kujo", label = "Kujo" },
				{ id = "higashikata", label = "Higashikata" },
				{ id = "giovanna", label = "Giovanna" },
				{ id = "kishibe", label = "Kishibe" },
				{ id = "bucciarati", label = "Bucciarati" },
			} do
				campaignAction("Clan_" .. clan.id, clan.label, "SetBloodline", clan.id, s.bloodlineId == clan.id)
			end
			heading("Guild / Gang")
			for _, g in {
				{ id = "", label = "Unaffiliated" },
				{ id = "PASSIONE", label = "Passione" },
				{ id = "SPEEDWAGON", label = "Speedwagon" },
			} do
				campaignAction("Guild_" .. (if g.id == "" then "None" else g.id), g.label, "SetGuild", g.id, (s.guild or "") == g.id)
			end
			heading("Stand")
			note("Pick a Stand to equip its combat kit & sprite immediately.")
			action("ClearStand", "No Stand", "stand", "", not stand)
			for _, entry in Catalog.PlayableStands do
				local tag = if entry.sheetKey then (if string.find(entry.sheetKey, "Idle") then " [Idle]" else " [Anim]") else " [Moves]"
				action(entry.id, entry.name .. tag, "stand", entry.id, s.stand == entry.id)
			end
			heading("Technique")
			action("ClearTechnique", "No technique", "technique", "", not technique)
			for _, key in Catalog.TechniqueOrder do action(key, Catalog.Techniques[key], "technique", key, s.technique == key) end
			note("Selecting Hamon when no Stand is equipped grants Hamon moves.")
			heading("Appearance")
			local appearance = s.appearance or {}
			for _, skin in Starter.Catalog.skinTones do action(skin.id, skin.label, "skin", skin.id, appearance.skinToneId == skin.id) end
			for _, hair in Starter.Catalog.hairStyles do
				if hair.legality.canUse then action(hair.id, hair.label, "hair", hair.id, appearance.hairStyleId == hair.id) end
			end
			for _, swatch in Starter.HairColors do action(swatch.hex, swatch.label, "hairColor", swatch.hex, appearance.hairColorHex == swatch.hex) end
		elseif tab == "Stats" then
			heading("Level " .. tostring(s.level) .. " • from story clears")
			heading("Origin mastery marks"); number("marks", "Mastery marks", "0–8", s.marks)
			heading("Bonus physical"); number("physical", "Bonus physical", "0–20", s.physical)
			heading("Bonus focus"); number("focus", "Bonus focus", "0–20", s.focus)
			note("Physical and focus apply at the start of the next fight.")
		elseif tab == "Life" then
			heading("Open Act"); number("act", "Act", "1–5", s.act)
			heading("Age"); number("age", "Age", "18–74", s.age)
			heading("Castle recoveries"); number("recoveries", "Castle recoveries", "0–5", s.recoveries)
			note("Changing Acts rebuilds this test life's story clears.")
			campaignAction("UnlockHall", "Unlock Hall & Act Milestones", "UnlockHall", true)
			heading("Echoes"); number("echoes", "Echoes", "Echoes", s.echoes)
			heading("Heirlooms")
			for _, heirloom in Bloodline.Heirlooms do
				if heirloom.id ~= Bloodline.StarterHeirloomId then
					local verb = if s.unlockedHeirlooms[heirloom.id] then "Remove " else "Unlock "
					action(heirloom.id, verb .. heirloom.label, "toggleHeirloom", heirloom.id, s.unlockedHeirlooms[heirloom.id] == true)
				end
			end
		elseif tab == "Bag" then
			for _, pair in { {"yen","Yen"}, {"shards","Salvage shards"}, {"materials","Materials"}, {"holyWater","Holy Water"} } do
				heading(pair[2]); number(pair[1], pair[2], pair[2], s[pair[1]])
			end
			heading("Grant a weapon at current tier")
			for _, rarity in { "Common", "Rare", "Epic", "Legendary" } do action("Grant" .. rarity, "Grant " .. rarity, "grant", rarity) end
			heading("Remove gear")
			for _, item in s.gear do action(item.uuid, "Remove " .. item.label, "remove", item.uuid) end
		else
			local stand = if s.stand then Catalog.StandsById[s.stand] else nil
			if not stand then note("Pick a Stand in Build first."); return end
			heading(stand.name)
			local holder = row("TextLabel", "Preview", "", 110)
			local canvas = Sprite.create(holder, stand.sheetKey, false, nil, nil)
			canvas.Position = UDim2.new(0.5, -48, 0, 5)
			if not Sprite.current(canvas) then note("An animated sheet isn't wired for this Stand."); return end
			for _, clip in { "idle", "basic", "heavy", "guard", "hit", "skill", "finisher" } do
				row("TextButton", clip, clip, 28).Activated:Connect(function()
					Sprite.play(canvas, clip :: any)
					status.Text = "Preview • " .. stand.name .. " / " .. clip
				end)
			end
		end
	end
	for position, name in pages do
		local b = line(tabs, "TextButton", name, name, 27)
		b.LayoutOrder = position
		b.TextSize = 11
		b.Size = UDim2.new(0.2, -2, 1, 0)
		buttons[name] = b
		b.Activated:Connect(function()
			tab = name
			list.CanvasPosition = Vector2.zero
			render()
		end)
	end
	reload.Activated:Connect(function() request("read") end)
	toggle.Activated:Connect(function()
		toggle.Visible = false
		panel.Visible = true
		request("read")
	end)
	close.Activated:Connect(function()
		panel.Visible = false
		toggle.Visible = true
	end)
	render()
end

return table.freeze({ start = start })
