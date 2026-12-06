--!strict

type Invite = { id: string, hostId: number, expiresAt: number }
type Lobby = { id: string, act: number, nodeId: string, playOptionId: string, members: { number }, launched: boolean }
type Party = { hostId: number, members: { number }, lobby: Lobby? }
type Request =
	{ kind: "Get" | "Leave" | "Launch" }
	| { kind: "Invite", targetId: number }
	| { kind: "Accept" | "Decline", inviteId: string }
	| { kind: "Host", act: number, nodeId: string, playOptionId: string }
	| { kind: "Join", lobbyId: string }

local LIMIT = 4

local function new(clock: () -> number, makeId: () -> string, online: (number) -> boolean)
	local parties: { [number]: Party } = {}
	local invites: { [number]: { [string]: Invite } } = {}
	local lastInvite: { [number]: number } = {}

	local function inbox(userId: number): { [string]: Invite }
		local list = invites[userId] or {}
		invites[userId] = list
		for id, invite in list do
			if invite.expiresAt <= clock() or not online(invite.hostId) then list[id] = nil end
		end
		return list
	end

	local function view(userId: number)
		local party = parties[userId]
		local lobby = if party then party.lobby else nil
		local received: { Invite } = {}
		for _, invite in inbox(userId) do table.insert(received, table.clone(invite)) end
		table.sort(received, function(a: Invite, b: Invite) return a.expiresAt < b.expiresAt end)
		local lobbyView = if lobby then table.clone(lobby) else nil
		if lobbyView then lobbyView.members = table.clone(lobbyView.members) end
		return {
			hostId = if party then party.hostId else nil, members = if party then table.clone(party.members) else {},
			invites = received, lobby = lobbyView,
		}
	end

	local function remove(list: { number }, userId: number)
		local i = table.find(list, userId)
		if i then table.remove(list, i) end
	end

	local function leave(userId: number)
		local party = parties[userId]
		if not party then return end
		if party.hostId == userId then
			for _, member in party.members do parties[member] = nil end
			for _, list in invites do
				for id, invite in list do
					if invite.hostId == userId then list[id] = nil end
				end
			end
		else
			parties[userId] = nil
			remove(party.members, userId)
			if party.lobby then remove(party.lobby.members, userId) end
		end
	end

	local function owned(userId: number): Party?
		local party = parties[userId]
		if party then return if party.hostId == userId then party else nil end
		local created: Party = { hostId = userId, members = { userId } }
		parties[userId] = created
		return created
	end

	local function apply(userId: number, request: Request): string?
		local party = parties[userId]
		if request.kind == "Get" then return nil end
		if request.kind == "Leave" then leave(userId); return nil end
		if request.kind == "Invite" then
			local target = request.targetId
			if target == userId or not online(target) or parties[target] then return "Player unavailable." end
			local last = lastInvite[userId]
			if last and clock() - last < 2 then return "Wait before inviting again." end
			local list = inbox(target)
			local count = 0
			for _, invite in list do
				if invite.hostId == userId then return "That invite is already pending." end
				count += 1
			end
			if count >= 8 then return "That player has too many invites." end
			party = owned(userId)
			if not party or #party.members >= LIMIT or (party.lobby and party.lobby.launched) then return "Party unavailable." end
			local id = makeId()
			list[id] = { id = id, hostId = userId, expiresAt = clock() + 45 }
			lastInvite[userId] = clock()
		elseif request.kind == "Accept" or request.kind == "Decline" then
			local list = inbox(userId)
			local invite = list[request.inviteId]
			if not invite then return "Invite expired." end
			list[request.inviteId] = nil
			if request.kind == "Accept" then
				local hostParty = parties[invite.hostId]
				if party or not hostParty or #hostParty.members >= LIMIT or (hostParty.lobby and hostParty.lobby.launched) then
					return "Party unavailable."
				end
				table.insert(hostParty.members, userId)
				parties[userId] = hostParty
				invites[userId] = nil
			end
		elseif request.kind == "Host" then
			party = owned(userId)
			if not party then return "Only the party host can open a lobby." end
			party.lobby = { id = makeId(), act = request.act, nodeId = request.nodeId, playOptionId = request.playOptionId,
				members = { userId }, launched = false }
		elseif request.kind == "Join" then
			local lobby = if party then party.lobby else nil
			if not lobby or lobby.id ~= request.lobbyId or lobby.launched then return "Lobby unavailable." end
			if not table.find(lobby.members, userId) then table.insert(lobby.members, userId) end
		elseif request.kind == "Launch" then
			if not party or party.hostId ~= userId or not party.lobby or #party.lobby.members < 2 then
				return "The host needs at least two players in the lobby."
			end
			party.lobby.launched = true
		end
		return nil
	end

	local function canEnter(userId: number, lobbyId: string, act: number, node: string, option: string): boolean
		local party = parties[userId]
		local lobby = if party then party.lobby else nil
		return lobby ~= nil and lobby.launched and lobby.id == lobbyId and lobby.nodeId == node
			and lobby.act == act and lobby.playOptionId == option and table.find(lobby.members, userId) ~= nil
	end

	local function disconnect(userId: number)
		leave(userId)
		invites[userId], lastInvite[userId] = nil, nil
	end
	return table.freeze({ view = view, apply = apply, canEnter = canEnter, disconnect = disconnect })
end

local function newWorldBoss(makeId: () -> string, maxHp: number, roll: () -> number)
	local id = makeId()
	local hp = maxHp
	local damage: { [number]: number } = {}
	local rewards: { [number]: string } = {}
	local claimed: { [number]: boolean } = {}

	local function view(userId: number)
		return { id = id, hp = hp, maxHp = maxHp, damage = damage[userId] or 0, rewardItemId = if claimed[userId] then nil else rewards[userId] }
	end

	-- Only called by the server after a validated battle action.
	local function hit(userId: number, amount: number)
		if amount <= 0 or amount ~= amount or hp <= 0 then return end
		local applied = math.min(hp, math.floor(amount))
		hp -= applied
		damage[userId] = (damage[userId] or 0) + applied
		if hp > 0 then return end
		for contributor, total in damage do
			local ratio = total / maxHp
			if ratio >= 0.01 and roll() < (if ratio >= 0.15 then 1 elseif ratio >= 0.05 then 0.5 else 0.2) then
				rewards[contributor] = if ratio >= 0.05 then "stand-disc:3" else "hamon-catalyst"
			end
		end
	end

	return table.freeze({
		view = view, hit = hit,
		reward = function(userId: number, bossId: string): string? return if bossId == id and not claimed[userId] then rewards[userId] else nil end,
		acknowledge = function(userId: number, bossId: string)
			if bossId == id and rewards[userId] then claimed[userId] = true end
		end,
	})
end

return table.freeze({ new = new, newWorldBoss = newWorldBoss })
