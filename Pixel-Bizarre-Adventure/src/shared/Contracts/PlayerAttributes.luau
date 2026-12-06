--!strict

export type Attributes = {
	PbaLevel: number,
	-- Gang or Guild membership only. Unaffiliated players omit this attribute.
	PbaGuild: string?,
}

return table.freeze({
	Level = "PbaLevel",
	Guild = "PbaGuild",
	AvatarModel = "PbaAvatarModel",
})
