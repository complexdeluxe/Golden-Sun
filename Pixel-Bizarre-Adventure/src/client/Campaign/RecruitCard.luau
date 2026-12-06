--!strict
-- The companion recruit card in the purple and gold window style of the Bag
-- and Party (WindowKit / MenuKit): a gold-headed panel with the companion
-- standing in a framed picture, their name in rarity colour, a rarity and
-- Part tag, a short description and a RECRUIT button.
--
-- Draw it on a 640 x 360 layer. Used by the tutorial (Danny) and by the
-- results screen (the Dungeon 1 recruit).

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CompanionCatalog = require(ReplicatedStorage.Shared.Data.CompanionCatalog)
local MenuKit = require(script.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.Windows.WindowKit)

local Colors = WindowKit.Colors

export type Info = {
	-- CompanionCatalog id; fills rarity and Part when the catalog has it.
	companionId: string?,
	label: string,
	description: string,
	spriteKey: string?,
}

export type Card = {
	frame: Frame,
	button: WindowKit.Button,
	-- "Offered" shows RECRUIT; "Recruited" shows IN YOUR PARTY and no button.
	set: (info: Info, state: "Offered" | "Recruited") -> (),
	setEnabled: (enabled: boolean) -> (),
	destroy: () -> (),
}

local RecruitCard = {}

RecruitCard.W = 268
RecruitCard.H = 196

-- `x, y` is the card's top-left on the 640 x 360 layer.
function RecruitCard.new(parent: Instance, x: number, y: number, onRecruit: () -> ()): Card
	local w, h = RecruitCard.W, RecruitCard.H
	local holder = WindowKit.frame(parent, "RecruitCard", x + w / 2, y + h / 2, w, h)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	local pop = Instance.new("UIScale")
	pop.Scale = 0.94
	pop.Parent = holder
	TweenService:Create(pop, TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()

	local panel = MenuKit.panel(holder, "Panel", 0, 0, w, h, "NEW ALLY!")
	local title = assert(panel.title)
	title.TextSize = MenuKit.TEXT
	local picture = WindowKit.portrait(panel.frame, "Picture", 10, 28, 96, 120, 112)
	local name = WindowKit.label(panel.frame, "Name", 114, 28, 146, 16, "", MenuKit.TEXT, Colors.Text)
	local tag = WindowKit.label(panel.frame, "Tag", 114, 46, 146, 12, "", MenuKit.TINY, Colors.Muted)
	MenuKit.divider(panel.frame, 114, 62, 144)
	local text = WindowKit.paragraph(panel.frame, "Text", 114, 68, 146, 80, "", MenuKit.TINY, Colors.Muted)
	local button = WindowKit.button(panel.frame, "Recruit", 10, h - 38, w - 20, 26, "RECRUIT", "Primary", MenuKit.TEXT)
	local status = WindowKit.label(panel.frame, "Status", 10, h - 38, w - 20, 26, "IN YOUR PARTY", MenuKit.TEXT, Colors.Emerald, Enum.TextXAlignment.Center)
	status.Visible = false
	button.button.Activated:Connect(onRecruit)

	local shownSprite: string? = nil
	return {
		frame = holder,
		button = button,
		set = function(info: Info, state: "Offered" | "Recruited")
			local entry = if info.companionId then CompanionCatalog.ById[info.companionId] else nil
			name.Text = string.upper(info.label)
			name.TextColor3 = if entry then (WindowKit.Rarity :: any)[entry.rarity] or Colors.Text else Colors.Text
			tag.Text = if entry then `{string.upper(entry.rarity)}  ·  PART {entry.storyPart}` else "COMPANION"
			text.Text = info.description
			title.Text = if state == "Offered" then "NEW ALLY!" else "YOUR ALLY"
			button.frame.Visible = state == "Offered"
			status.Visible = state ~= "Offered"
			local key = info.spriteKey or (entry and entry.spriteKey) or "CompanionIdle"
			if (info.companionId == "danny" or string.lower(info.label) == "danny") and (key == "CompanionIdle" or key == nil) then
				key = "DannyIdle"
			end
			if key ~= shownSprite then
				shownSprite = key
				picture.setSprite(key)
			end
		end,
		setEnabled = function(enabled: boolean)
			button.setEnabled(enabled)
			if enabled then
				button.setStyle("Primary")
			end
		end,
		destroy = function()
			holder:Destroy()
		end,
	}
end

return RecruitCard
