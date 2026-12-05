--!strict
-- Shared developer / QA authorization allowlist.
-- Works on both user-owned AND group-owned games (unlike `game.CreatorId`, which
-- equals the GroupId on group-owned experiences).

local DevAuth = {}

-- Explicit QA / creator UserIds allowed to open live QA / Dev tools (when not disabled).
DevAuth.ALLOWLIST = table.freeze({
	-- Complex & Bryce UserIds can be listed here as needed; Studio and place owners are always allowed.
})

function DevAuth.isDev(userId: number, creatorId: number?, isStudio: boolean?): boolean
	if isStudio then
		return true
	end
	if creatorId ~= nil and creatorId ~= 0 and userId == creatorId then
		return true
	end
	for _, allowedId in DevAuth.ALLOWLIST do
		if userId == allowedId then
			return true
		end
	end
	return false
end

return table.freeze(DevAuth)
