--!strict
-- Multiplayer Party HUD: subscribes to ReplicatedStorage.Shared.PartyRemotes,
-- displays incoming invite Accept/Decline toasts, an active party strip (up to 4),
-- and Flag lobby Host / Join / Launch actions.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remote = require(ReplicatedStorage.Shared.Contracts.RemoteContract)
local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.WindowKit)

local Colors = MenuKit.Colors

export type Invite = Remote.PartyInvite
export type Lobby = Remote.PartyLobby
export type Snapshot = Remote.PartySnapshot

export type Options = {
	topY: number?,
	toast: (message: string) -> (),
	onLaunchFlagLobby: ((lobby: Lobby) -> ())?,
}

export type Handle = {
	getState: () -> Snapshot?,
	activeLobbyId: () -> string?,
	isInParty: () -> boolean,
	isHost: () -> boolean,
	setTopY: (y: number) -> (),
	hostLobby: (nodeId: string, playOptionId: string) -> boolean,
	joinLobby: (lobbyId: string) -> boolean,
	launchLobby: () -> boolean,
	destroy: () -> (),
}

local PartyHud = {}

local function displayNameFor(userId: number): string
	local plr = Players:GetPlayerByUserId(userId)
	return if plr then string.upper(plr.DisplayName) else `USER #{userId}`
end

function PartyHud.mount(parent: Instance, options: Options): Handle
	local layer = PixelUi.frame(parent, "PartyHud", 0, 0, WindowKit.W, WindowKit.H)
	layer.ZIndex = 80
	local scale = Instance.new("UIScale")
	scale.Scale = 0.5
	scale.Parent = layer

	local currentTopY = options.topY or 36

	-- Incoming Party Invite Toast (top-center)
	local toastPanel = MenuKit.panel(layer, "InviteToast", (WindowKit.W - 268) // 2, currentTopY, 268, 48, "PARTY INVITE", Colors.Gold).frame
	toastPanel.ZIndex = 82
	toastPanel.Visible = false
	local toastMsg = WindowKit.label(toastPanel, "Msg", 8, 22, 138, 20, "", MenuKit.TINY, Colors.Text)
	toastMsg.TextTruncate = Enum.TextTruncate.AtEnd
	toastMsg.ZIndex = 83
	local acceptBtn = WindowKit.button(toastPanel, "Accept", 150, 23, 54, 18, "ACCEPT", "Primary", MenuKit.TINY)
	acceptBtn.frame.ZIndex = 83
	local declineBtn = WindowKit.button(toastPanel, "Decline", 208, 23, 52, 18, "DECLINE", "Danger", MenuKit.TINY)
	declineBtn.frame.ZIndex = 83

	-- Active Flag Fight Lobby Banner (top-center, makes joining / launching a party fight obvious)
	local lobbyBanner = MenuKit.panel(layer, "LobbyBanner", (WindowKit.W - 310) // 2, currentTopY, 310, 48, "PARTY FIGHT LOBBY", Colors.Gold).frame
	lobbyBanner.ZIndex = 82
	lobbyBanner.Visible = false
	local bannerMsg = WindowKit.label(lobbyBanner, "Msg", 8, 22, 198, 20, "", MenuKit.TINY, Colors.Text)
	bannerMsg.TextTruncate = Enum.TextTruncate.AtEnd
	bannerMsg.ZIndex = 83
	local bannerBtn = WindowKit.button(lobbyBanner, "Action", 210, 22, 92, 18, "JOIN FIGHT", "Gold", MenuKit.TINY)
	bannerBtn.frame.ZIndex = 83

	-- Compact Active Party Strip (bottom-left above Hub dock; clear of BottomDock x=130..510)
	local strip = MenuKit.panel(layer, "PartyStrip", 6, WindowKit.H - 96, 120, 90, "PARTY (1/4)", Colors.Lavender).frame
	strip.ZIndex = 81
	strip.Visible = false
	local membersLbl = WindowKit.paragraph(strip, "Members", 6, 22, 108, 36, "", MenuKit.TINY, Colors.Text)
	membersLbl.ZIndex = 82
	local lobbyBtn = WindowKit.button(strip, "LobbyAct", 6, 58, 56, 16, "JOIN", "Gold", MenuKit.TINY)
	lobbyBtn.frame.ZIndex = 82
	lobbyBtn.frame.Visible = false
	local leaveBtn = WindowKit.button(strip, "Leave", 64, 58, 50, 16, "LEAVE", "Danger", MenuKit.TINY)
	leaveBtn.frame.ZIndex = 82

	local state: Snapshot? = nil
	local alive = true
	local conns: { RBXScriptConnection } = {}
	local remoteFn: RemoteFunction? = nil
	local lastLaunchedId: string? = nil

	local function layoutTopBanners()
		toastPanel.Position = UDim2.fromOffset((WindowKit.W - 268) // 2, currentTopY)
		local bannerY = if toastPanel.Visible then currentTopY + 52 else currentTopY
		lobbyBanner.Position = UDim2.fromOffset((WindowKit.W - 310) // 2, bannerY)
	end

	local function render()
		if not alive then return end
		local current = state
		local invites = if current then current.invites else {}
		if #invites > 0 then
			local first = invites[1]
			toastMsg.Text = `{displayNameFor(first.hostId)} INVITED YOU`
			toastPanel.Visible = true
		else
			toastPanel.Visible = false
		end

		local members = if current then current.members else {}
		local lobby = if current then current.lobby else nil
		if #members > 1 or lobby ~= nil then
			strip.Visible = true
			local lines: { string } = {}
			for i, uid in members do
				if i <= 4 then
					local prefix = if current and current.hostId == uid then "★ " else "• "
					table.insert(lines, prefix .. string.sub(displayNameFor(uid), 1, 14))
				end
			end
			membersLbl.Text = table.concat(lines, "\n")
			local title = strip:FindFirstChild("Title", true)
			if title and title:IsA("TextLabel") then
				title.Text = `PARTY ({#members}/4)`
			end
			local lp = Players.LocalPlayer
			local myId = if lp then lp.UserId else 0
			local isHost = current ~= nil and current.hostId == myId
			if lobby and not lobby.launched then
				local inLobby = table.find(lobby.members, myId) ~= nil
				lobbyBanner.Visible = true
				local bannerTitle = lobbyBanner:FindFirstChild("Title", true)
				if bannerTitle and bannerTitle:IsA("TextLabel") then
					bannerTitle.Text = `PARTY FIGHT  ·  {string.upper(lobby.nodeId)}`
				end
				local readyCount = #lobby.members
				local partyCount = math.max(readyCount, #members)
				local hostName = if current and current.hostId then displayNameFor(current.hostId) else "HOST"
				if isHost then
					lobbyBtn.setText("LAUNCH")
					lobbyBtn.setStyle("Primary")
					lobbyBtn.frame.Visible = true
					if readyCount >= 2 then
						bannerMsg.Text = `{readyCount}/{partyCount} READY — PRESS LAUNCH FIGHT!`
						bannerBtn.setText("LAUNCH FIGHT")
						bannerBtn.setStyle("Primary")
					else
						bannerMsg.Text = `{readyCount}/{partyCount} READY — WAIT FOR MEMBERS`
						bannerBtn.setText("WAIT (1+)")
						bannerBtn.setStyle("Normal")
					end
				elseif not inLobby then
					lobbyBtn.setText("JOIN")
					lobbyBtn.setStyle("Gold")
					lobbyBtn.frame.Visible = true
					bannerMsg.Text = `{hostName} OPENED {string.upper(lobby.nodeId)} ({readyCount}/{partyCount})`
					bannerBtn.setText("JOIN FIGHT")
					bannerBtn.setStyle("Gold")
				else
					lobbyBtn.frame.Visible = false
					bannerMsg.Text = `JOINED! WAITING FOR {hostName} ({readyCount}/{partyCount})`
					bannerBtn.setText("READY ✓")
					bannerBtn.setStyle("Normal")
				end
			else
				lobbyBtn.frame.Visible = false
				lobbyBanner.Visible = false
			end
		else
			strip.Visible = false
			lobbyBanner.Visible = false
		end
		layoutTopBanners()
	end

	local function applyState(nextState: Snapshot?)
		if not nextState then return end
		state = nextState
		render()
		local lobby = nextState.lobby
		if lobby and lobby.launched and lobby.id ~= lastLaunchedId then
			local lp = Players.LocalPlayer
			local myId = if lp then lp.UserId else 0
			if table.find(lobby.members, myId) ~= nil then
				lastLaunchedId = lobby.id
				if options.onLaunchFlagLobby then
					options.onLaunchFlagLobby(lobby)
				end
			end
		end
	end

	local function send(payload: { [string]: unknown }): boolean
		local rf = remoteFn
		if not rf then return false end
		local ok, reply = pcall(function()
			return rf:InvokeServer(payload)
		end)
		if not alive or not ok or type(reply) ~= "table" then
			return false
		end
		local res = reply :: Remote.PartyResponse
		if res.snapshot then
			applyState(res.snapshot)
		end
		if not res.ok and res.message then
			options.toast(res.message)
		end
		return res.ok == true
	end

	local function bindFolder(folder: Instance)
		local evt = folder:FindFirstChild(Remote.Party.PartyChanged.name)
		if evt and evt:IsA("RemoteEvent") then
			table.insert(conns, evt.OnClientEvent:Connect(function(incoming: Snapshot)
				applyState(incoming)
			end))
		end
		local rf = folder:FindFirstChild(Remote.Party.SubmitPartyAction.name)
		if rf and rf:IsA("RemoteFunction") then
			remoteFn = rf
			task.spawn(function()
				send({ kind = "Get" })
			end)
		end
	end

	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local existingFolder = (if shared then shared:FindFirstChild(Remote.Party.FolderName) else nil)
		or ReplicatedStorage:FindFirstChild(Remote.Party.FolderName)
	if existingFolder then
		bindFolder(existingFolder)
	elseif shared then
		table.insert(conns, shared.ChildAdded:Connect(function(child)
			if child.Name == Remote.Party.FolderName and not remoteFn then
				bindFolder(child)
			end
		end))
	end

	acceptBtn.button.Activated:Connect(function()
		local current = state
		local inv = if current and #current.invites > 0 then current.invites[1] else nil
		if inv then
			task.spawn(function() send({ kind = "Accept", inviteId = inv.id }) end)
		end
	end)
	declineBtn.button.Activated:Connect(function()
		local current = state
		local inv = if current and #current.invites > 0 then current.invites[1] else nil
		if inv then
			task.spawn(function() send({ kind = "Decline", inviteId = inv.id }) end)
		end
	end)
	leaveBtn.button.Activated:Connect(function()
		task.spawn(function() send({ kind = "Leave" }) end)
	end)
	local function triggerLobbyAction()
		local current = state
		local lobby = if current then current.lobby else nil
		local lp = Players.LocalPlayer
		if not current or not lobby or not lp then return end
		if current.hostId == lp.UserId then
			task.spawn(function() send({ kind = "Launch" }) end)
		elseif table.find(lobby.members, lp.UserId) == nil then
			task.spawn(function() send({ kind = "Join", lobbyId = lobby.id }) end)
		end
	end
	lobbyBtn.button.Activated:Connect(triggerLobbyAction)
	bannerBtn.button.Activated:Connect(triggerLobbyAction)

	return {
		getState = function(): Snapshot? return state end,
		activeLobbyId = function(): string?
			local lobby = if state then state.lobby else nil
			return if lobby and lobby.launched then lobby.id else nil
		end,
		isInParty = function(): boolean
			return state ~= nil and #state.members > 1
		end,
		isHost = function(): boolean
			local lp = Players.LocalPlayer
			return state ~= nil and lp ~= nil and state.hostId == lp.UserId
		end,
		setTopY = function(y: number)
			currentTopY = y
			layoutTopBanners()
		end,
		hostLobby = function(nodeId: string, playOptionId: string): boolean
			return send({ kind = "Host", nodeId = nodeId, playOptionId = playOptionId })
		end,
		joinLobby = function(lobbyId: string): boolean
			return send({ kind = "Join", lobbyId = lobbyId })
		end,
		launchLobby = function(): boolean
			return send({ kind = "Launch" })
		end,
		destroy = function()
			alive = false
			for _, c in conns do c:Disconnect() end
			layer:Destroy()
		end,
	}
end

return PartyHud
