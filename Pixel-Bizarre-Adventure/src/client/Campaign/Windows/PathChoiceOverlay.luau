--!strict
-- Pixel Lineage-style Choose-Your-Path encounter overlay.
-- Expandable pathway card list (3 paths default for Flags/Dungeons; supports 1..5
-- paths for boss rushes or Catacombs). Clicking any path opens its Event Box
-- with JoJo-themed flavor text and the TO BATTLE button.

local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.WindowKit)

local Colors = WindowKit.Colors

export type Difficulty = "Normal" | "Hard" | "Extreme"

export type PathEvent = {
	id: string,
	title: string,
	tag: string,
	blurb: string,
	detail: string,
	color: Color3,
}

export type Options = {
	nodeLabel: string,
	foeName: string,
	difficulty: Difficulty,
	pathCount: number?, -- expandable: default 3, supports 1..5
	onBattle: (chosen: PathEvent) -> (),
	onClose: () -> (),
}

local EVENT_POOL: { PathEvent } = {
	{
		id = "SpeedwagonCrate",
		title = "SPEEDWAGON SUPPLY DROP",
		tag = "EVENT",
		blurb = "A weathered Speedwagon Foundation crate rests beside the road.",
		detail = "Inside you find fresh bandages and a tactical map of the district. Your party regains focus before the clash ahead.",
		color = Colors.GoldHi,
	},
	{
		id = "ShadyAlley",
		title = "SHADY BACK ALLEY",
		tag = "AMBUSH",
		blurb = "Footsteps echo behind the concrete wall. Stand-users are closing in.",
		detail = "A rival squad steps out from the shadows, blocking both exits. Ready your stance!",
		color = Colors.Crimson,
	},
	{
		id = "TrainingShrine",
		title = "BREATHING TRAINING COURTYARD",
		tag = "TRAINING",
		blurb = "A quiet stone courtyard ideal for warming up your strikes.",
		detail = "You spar briefly against wooden posts to sharpen your timing before advancing into enemy territory.",
		color = Colors.Emerald,
	},
	{
		id = "StrangeTracks",
		title = "BIZARRE STAND TRACKS",
		tag = "MYSTERY",
		blurb = "Strange scorch marks lead down a side street — a rare foe may lurk here.",
		detail = "Following the trail puts you face-to-face with an unexpected ambush. Stay sharp!",
		color = Color3.fromRGB(196, 118, 255),
	},
	{
		id = "StreetPatrol",
		title = "DISTRICT PATROL",
		tag = "SKIRMISH",
		blurb = "Local enforcers are guarding the main intersection ahead.",
		detail = "Breaking through their line clears the direct route toward the boss of this district.",
		color = Colors.Gold,
	},
}

local DIFF_TEXT: { [Difficulty]: string } = {
	Normal = "NORMAL (1.0x)",
	Hard = "HARD (+20% FOES)",
	Extreme = "EXTREME (+45% FOES)",
}

local PathChoiceOverlay = {}

function PathChoiceOverlay.open(layer: Frame, options: Options)
	local count = math.clamp(options.pathCount or 3, 1, 5)
	local window = WindowKit.window(layer, "PathChoice", `CHOOSE YOUR PATH  ·  {string.upper(options.nodeLabel)}`, options.onClose)
	local body = window.body

	-- Centered difficulty + encounter header
	WindowKit.label(body, "DiffHeader", 0, 2, WindowKit.WINDOW_W, 14,
		`DIFFICULTY: {DIFF_TEXT[options.difficulty]}   ·   FOE: {string.upper(options.foeName)}`,
		MenuKit.TINY, Colors.GoldHi, Enum.TextXAlignment.Center)

	-- Sample `count` randomized distinct paths from the pool (always including an Encounter option on the last slot).
	local pool = table.clone(EVENT_POOL)
	local picked: { PathEvent } = {}
	for i = 1, count do
		if i == count and options.foeName ~= "" then
			table.insert(picked, {
				id = "AreaEncounter",
				title = `{string.upper(options.foeName)} ENCOUNTER`,
				tag = "GUARDIAN",
				blurb = `{options.foeName} blocks the path ahead with their squad.`,
				detail = `Face {options.foeName} directly on {options.difficulty} difficulty to push forward through {options.nodeLabel}.`,
				color = Colors.GoldHi,
			})
		else
			local idx = math.random(1, #pool)
			table.insert(picked, table.remove(pool, idx) :: PathEvent)
		end
	end

	-- Left: Expandable scrollable pathway card list
	local listScroll, setListHeight = WindowKit.scroller(body, "PathList", 10, 20, 274, 254)
	-- Right: Event detail box + TO BATTLE button
	local eventBox = WindowKit.inset(body, "EventBox", 292, 20, 242, 254, Colors.PanelMid, Colors.Gold)
	local evTag = WindowKit.label(eventBox, "Tag", 10, 8, 222, 12, "PICK A PATHWAY", MenuKit.TINY, Colors.Gold)
	local evTitle = WindowKit.paragraph(eventBox, "Title", 10, 22, 222, 32, "SELECT A ROUTE ON THE LEFT", MenuKit.SMALL, Colors.GoldHi)
	local evDetail = WindowKit.paragraph(eventBox, "Detail", 10, 62, 222, 126,
		"Each pathway leads to a different encounter or event before the clash. Choose carefully, then press TO BATTLE.",
		MenuKit.TINY, Colors.Text)
	local battleBtn = WindowKit.button(eventBox, "ToBattle", 14, 204, 214, 36, "TO BATTLE >", "Muted", MenuKit.TEXT)

	local chosen: PathEvent? = nil
	local cardStrokes: { [number]: UIStroke } = {}

	local function selectPath(idx: number)
		local ev = picked[idx]
		chosen = ev
		evTag.Text = `{ev.tag}  ·  {DIFF_TEXT[options.difficulty]}`
		evTag.TextColor3 = ev.color
		evTitle.Text = ev.title
		evDetail.Text = ev.detail
		battleBtn.setStyle("Primary")
		for i, st in cardStrokes do
			st.Color = if i == idx then Colors.GoldHi else Colors.RowEdge
			st.Thickness = if i == idx then 2 else 1
		end
	end

	local y = 2
	for i, ev in picked do
		local card = WindowKit.inset(listScroll, `Path{i}`, 2, y, 260, 74, Colors.Row, Colors.RowEdge)
		local stroke = card:FindFirstChildOfClass("UIStroke") :: UIStroke
		cardStrokes[i] = stroke
		WindowKit.label(card, "Badge", 8, 6, 80, 11, ev.tag, MenuKit.TINY, ev.color)
		WindowKit.label(card, "Title", 8, 19, 244, 14, ev.title, MenuKit.SMALL, Colors.Text)
		WindowKit.paragraph(card, "Blurb", 8, 36, 244, 34, ev.blurb, MenuKit.TINY, Colors.Muted)
		local press = Instance.new("TextButton")
		press.Name = "Press"
		press.Size = UDim2.fromScale(1, 1)
		press.BackgroundTransparency = 1
		press.Text = ""
		press.ZIndex = 4
		press.Parent = card
		press.MouseEnter:Connect(function()
			if chosen ~= ev then stroke.Color = Colors.Gold end
		end)
		press.MouseLeave:Connect(function()
			if chosen ~= ev then stroke.Color = Colors.RowEdge end
		end)
		press.Activated:Connect(function()
			selectPath(i)
		end)
		y += 80
	end
	setListHeight(y + 4)
	selectPath(1)

	battleBtn.button.Activated:Connect(function()
		if not chosen then return end
		local pickedEv = chosen
		window.destroy()
		options.onBattle(pickedEv)
	end)

	return window
end

return PathChoiceOverlay
