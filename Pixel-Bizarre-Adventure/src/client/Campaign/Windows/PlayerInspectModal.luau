--!strict
-- In-depth Player Inspect modal opened from HolyWarPlayerList or clicking a Hub walker.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local PlayerAttributes = require(ReplicatedStorage.Shared.Contracts.PlayerAttributes)
local Remote = require(ReplicatedStorage.Shared.Contracts.RemoteContract)
local Catalog = require(ReplicatedStorage.Shared.Data.BuildCatalogData)
local Bloodlines = require(script.Parent.Parent.Parent.Title.Bloodlines)
local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.WindowKit)
local LevelFrame = require(script.Parent.LevelFrame)

local Colors = MenuKit.Colors

export type IdentityHint = {
	name: string?,
	bloodlineId: string?,
	race: string?,
}

export type Options = {
	player: Player,
	snapshot: HubTypes.CampaignSnapshot?,
	identity: IdentityHint?,
	toast: (message: string) -> (),
	onClose: () -> (),
}

export type Handle = {
	destroy: () -> (),
}

local PlayerInspectModal = {}

local function sendPartyInvite(target: Player): (boolean, string?)
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local folder = (if shared then shared:FindFirstChild(Remote.Party.FolderName) else nil)
		or ReplicatedStorage:FindFirstChild(Remote.Party.FolderName)
	local rf = if folder then folder:FindFirstChild(Remote.Party.SubmitPartyAction.name) else nil
	if not rf or not rf:IsA("RemoteFunction") then
		return false, nil
	end
	local ok, res = pcall(function()
		return rf:InvokeServer({ kind = "Invite", targetId = target.UserId })
	end)
	if ok and type(res) == "table" then
		return (res :: any).ok == true, (res :: any).message
	end
	return false, nil
end

local function fetchRemoteInspect(userId: number): Remote.InspectBuild?
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local folder = (if shared then shared:FindFirstChild(Remote.Campaign.FolderName) else nil)
		or ReplicatedStorage:FindFirstChild(Remote.Campaign.FolderName)
	local rf = if folder then folder:FindFirstChild(Remote.Campaign.InspectPlayer.name) else nil
	if not rf or not rf:IsA("RemoteFunction") then
		return nil
	end
	local ok, res = pcall(function()
		return rf:InvokeServer({ targetUserId = userId })
	end)
	if ok and type(res) == "table" and (res :: Remote.InspectResponse).ok and (res :: Remote.InspectResponse).build then
		return (res :: Remote.InspectResponse).build
	end
	return nil
end

function PlayerInspectModal.open(parent: Instance, options: Options): Handle
	local player = options.player
	local isLocal = player == Players.LocalPlayer
	local alive = true

	local layer = PixelUi.frame(parent, "PlayerInspectModal", 0, 0, WindowKit.W, WindowKit.H)
	layer.ZIndex = 60
	MenuKit.veil(layer, 0.5)
	local blocker = PixelUi.button(layer, "Blocker", -200, -200, WindowKit.W + 400, WindowKit.H + 400, "")
	blocker.AutoButtonColor = false
	blocker.ZIndex = 60

	local w, h = 360, 238
	local box = MenuKit.panel(layer, "Box", (WindowKit.W - w) // 2, (WindowKit.H - h) // 2, w, h, "PLAYER INSPECT", Colors.Gold).frame
	box.ZIndex = 61

	local closeX = WindowKit.button(box, "CloseX", w - 22, 2, 18, 16, "X", "Danger", MenuKit.TINY)
	closeX.frame.ZIndex = 62

	local avatarBox = WindowKit.frame(box, "Avatar", 12, 28, 56, 56, Colors.Input)
	avatarBox.ZIndex = 62
	local avatarImg = Instance.new("ImageLabel")
	avatarImg.BackgroundTransparency = 1
	avatarImg.Size = UDim2.fromScale(1, 1)
	avatarImg.ZIndex = 62
	avatarImg.Parent = avatarBox
	task.spawn(function()
		local ok, thumb = pcall(function()
			return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
		end)
		if alive and ok and thumb and avatarImg.Parent then
			avatarImg.Image = thumb
		end
	end)

	local lvAttr = player:GetAttribute(PlayerAttributes.Level)
	local baseLv = if isLocal and options.snapshot then options.snapshot.character.level
		elseif type(lvAttr) == "number" then lvAttr
		else 1
	local guildAttr = player:GetAttribute(PlayerAttributes.Guild)
	local guildName = if type(guildAttr) == "string" and guildAttr ~= "" then string.upper(guildAttr) else nil

	local displayName = if isLocal and options.identity and options.identity.name
		then string.upper(options.identity.name)
		else string.upper(player.DisplayName)

	local nameLbl = WindowKit.label(box, "Name", 78, 28, w - 90, 16, displayName, MenuKit.TEXT, Colors.GoldHi)
	nameLbl.ZIndex = 62
	local handleLbl = WindowKit.label(box, "Handle", 78, 44, w - 90, 12, `@{player.Name}`, MenuKit.TINY, Colors.Muted)
	handleLbl.ZIndex = 62
	local levelLbl = WindowKit.label(box, "Level", 78, 58, w - 90, 12, "", MenuKit.SMALL, Colors.Emerald)
	levelLbl.ZIndex = 62
	local guildLbl = WindowKit.label(box, "Guild", 78, 72, w - 90, 12, "", MenuKit.TINY, Colors.Lavender)
	guildLbl.ZIndex = 62

	local detailBox = WindowKit.inset(box, "Details", 12, 92, w - 24, 108, Colors.Row, Colors.RowEdge)
	detailBox.ZIndex = 62
	local standLbl = WindowKit.label(detailBox, "Stand", 8, 6, w - 40, 14, "", MenuKit.SMALL, Colors.GoldHi)
	standLbl.ZIndex = 63
	local lineageLbl = WindowKit.label(detailBox, "Lineage", 8, 22, w - 40, 12, "", MenuKit.TINY, Colors.Text)
	lineageLbl.ZIndex = 63
	local statsLbl = WindowKit.label(detailBox, "Stats", 8, 38, w - 40, 14, "", MenuKit.SMALL, Colors.Cyan)
	statsLbl.ZIndex = 63
	local gearLbl = WindowKit.paragraph(detailBox, "Gear", 8, 56, w - 40, 44, "", MenuKit.TINY, Colors.Muted)
	gearLbl.ZIndex = 63

	local function applyView(data: {
		level: number,
		guild: string?,
		bloodline: string?,
		race: string?,
		stand: string?,
		technique: string?,
		stats: { hp: number, pow: number, def: number, spd: number }?,
		gearSummary: string?,
	})
		LevelFrame.apply(avatarBox, data.level, 64)
		local tierName = string.upper(LevelFrame.specFor(data.level).name)
		levelLbl.Text = `LV {data.level}  ·  {tierName}`
		guildLbl.Text = if data.guild and data.guild ~= "" then `GUILD: {string.upper(data.guild)}` else "GUILD: NONE"
		standLbl.Text = `STAND: {string.upper(data.stand or "NONE")}   ·   TECH: {string.upper(data.technique or "NONE")}`
		lineageLbl.Text = `BLOODLINE: {string.upper(data.bloodline or "NONE")}   ·   RACE: {string.upper(data.race or "HUMAN")}`
		if data.stats then
			statsLbl.Text = `HP {data.stats.hp}   POW {data.stats.pow}   DEF {data.stats.def}   SPD {data.stats.spd}`
		else
			statsLbl.Text = "STATS: INSPECTING SERVER..."
		end
		gearLbl.Text = data.gearSummary or "GEAR: NO EQUIPPED ITEMS REPORTED"
	end

	if isLocal and options.snapshot then
		local snap = options.snapshot
		local loadout = snap.loadout
		local standName = "NONE"
		if loadout and loadout.starterStandId and Catalog.StandsById[loadout.starterStandId] then
			standName = Catalog.StandsById[loadout.starterStandId].name
		end
		local line = if options.identity and options.identity.bloodlineId then Bloodlines.byId(options.identity.bloodlineId) else nil
		local techName = if loadout and loadout.techniqueId and Catalog.Techniques[loadout.techniqueId]
			then Catalog.Techniques[loadout.techniqueId]
			else "NONE"
		local gearParts: { string } = {}
		if snap.scene.kind == "Hub" then
			local inv = snap.scene.inventory
			for _, g in inv.gear do
				if g.entryId then
					for _, e in inv.entries do
						if e.entryId == g.entryId then
							table.insert(gearParts, `{string.upper(g.slot)}: {e.item.label}`)
							break
						end
					end
				end
			end
		end
		applyView({
			level = baseLv,
			guild = guildName,
			bloodline = if line then line.name else "NONE",
			race = if options.identity and options.identity.race then options.identity.race else "HUMAN",
			stand = standName,
			technique = techName,
			stats = if snap.stats then {
				hp = snap.stats.fight.maxHp,
				pow = snap.stats.fight.power,
				def = snap.stats.fight.defense,
				spd = snap.stats.fight.speed,
			} else nil,
			gearSummary = if #gearParts > 0 then `GEAR: {table.concat(gearParts, " · ")}` else "GEAR: NONE EQUIPPED",
		})
	else
		applyView({
			level = baseLv,
			guild = guildName,
			bloodline = "SYNCING...",
			race = "SYNCING...",
			stand = "SYNCING...",
			technique = "SYNCING...",
			stats = nil,
			gearSummary = "Requesting build details from server...",
		})
		task.spawn(function()
			local remoteData = fetchRemoteInspect(player.UserId)
			if not alive then return end
			if remoteData then
				if remoteData.name then
					nameLbl.Text = string.upper(remoteData.name)
				end
				local standDisp = if remoteData.stand and Catalog.StandsById[remoteData.stand]
					then Catalog.StandsById[remoteData.stand].name
					else (remoteData.stand or "NONE")
				local techDisp = if remoteData.technique and Catalog.Techniques[remoteData.technique]
					then Catalog.Techniques[remoteData.technique]
					else (remoteData.technique or "NONE")
				local lineObj = if remoteData.bloodline then Bloodlines.byId(remoteData.bloodline) else nil
				local lineDisp = if lineObj then lineObj.name else (remoteData.bloodline or "NONE")
				if not remoteData.bloodlineVerified and lineDisp ~= "NONE" then
					lineDisp = lineDisp .. " (LEGACY)"
				end
				local gearParts: { string } = {}
				for _, g in remoteData.equippedGear or {} do
					table.insert(gearParts, `{string.upper(g.slot)}: {g.label}`)
				end
				applyView({
					level = remoteData.level,
					guild = remoteData.guild or guildName,
					bloodline = lineDisp,
					race = remoteData.race,
					stand = standDisp,
					technique = techDisp,
					stats = if remoteData.stats and remoteData.stats.fight then {
						hp = remoteData.stats.fight.maxHp,
						pow = remoteData.stats.fight.power,
						def = remoteData.stats.fight.defense,
						spd = remoteData.stats.fight.speed,
					} else nil,
					gearSummary = if #gearParts > 0 then `GEAR: {table.concat(gearParts, " · ")}` else "GEAR: NONE EQUIPPED",
				})
			else
				applyView({
					level = baseLv,
					guild = guildName,
					bloodline = "PRIVATE",
					race = "HUMAN",
					stand = "INSPECT IN BATTLE",
					technique = "-",
					stats = nil,
					gearSummary = "Detailed remote stats will appear once server inspect is active.",
				})
			end
		end)
	end

	local function close()
		if not alive then return end
		alive = false
		layer:Destroy()
		options.onClose()
	end

	if not isLocal then
		local inviteBtn = WindowKit.button(box, "Invite", 12, h - 30, 160, 22, "+ INVITE TO PARTY", "Primary", MenuKit.SMALL)
		inviteBtn.frame.ZIndex = 62
		inviteBtn.button.Activated:Connect(function()
			task.spawn(function()
				local ok, msg = sendPartyInvite(player)
				options.toast(msg or (if ok then `Party invite sent to {player.DisplayName}!` else `Invite requested for {player.DisplayName}.`))
			end)
		end)
	end
	local closeBtn = WindowKit.button(box, "Close", w - 108, h - 30, 96, 22, "CLOSE", "Normal", MenuKit.SMALL)
	closeBtn.frame.ZIndex = 62
	closeBtn.button.Activated:Connect(close)
	closeX.button.Activated:Connect(close)

	return {
		destroy = function()
			if alive then
				alive = false
				layer:Destroy()
			end
		end,
	}
end

return PlayerInspectModal
