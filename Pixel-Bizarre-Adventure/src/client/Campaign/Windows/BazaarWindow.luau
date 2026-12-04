--!strict
-- Clean dedicated Bazaar window (Clearance + Luxury Boutique tabs).
-- Replaces legacy Hub frame reparenting so opening/closing never corrupts Hub state.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local InventoryTypes = require(ReplicatedStorage.Shared.Contracts.InventoryTypes)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local CampaignUi = require(script.Parent.Parent.CampaignUi)
local Screen = require(script.Parent.Parent.Screen)
local WindowKit = require(script.Parent.WindowKit)

type Snapshot = HubTypes.CampaignSnapshot
type ShopOffer = HubTypes.ShopOffer
type Inventory = InventoryTypes.InventoryView

local Colors = WindowKit.Colors

export type Options = {
	actions: Screen.Actions,
	onClose: () -> (),
}

export type Window = {
	render: (snapshot: Snapshot) -> (),
	setBusy: (busy: boolean) -> (),
	destroy: () -> (),
}

local BazaarWindow = {}

function BazaarWindow.open(layer: Frame, options: Options): Window
	local actions = options.actions
	local window = WindowKit.window(layer, "BazaarWindow", "BAZAAR", options.onClose)
	window.setBackdrop(WindowKit.asset("StationBazaarLuxury"))
	local body = window.body
	local snapshot: Snapshot? = nil
	local busy = false
	local activeTab: "Luxury" | "Clearance" = "Luxury"
	local quantities: { [string]: number } = {}

	-- Tabs centered at the top, Yen centered right underneath.
	local clearancePage = WindowKit.frame(body, "ClearancePage", 0, 42, WindowKit.WINDOW_W, WindowKit.WINDOW_H - WindowKit.BODY_Y - 42)
	clearancePage.Visible = false
	local luxuryPage = WindowKit.frame(body, "LuxuryPage", 0, 42, WindowKit.WINDOW_W, WindowKit.WINDOW_H - WindowKit.BODY_Y - 42)
	luxuryPage.Visible = true

	local rerender: () -> ()
	local tabs = WindowKit.tabs(body, (WindowKit.WINDOW_W - 260) // 2, 2, 260, 18, { "Luxury", "Clearance" }, function(name)
		activeTab = name :: any
		clearancePage.Visible = activeTab == "Clearance"
		luxuryPage.Visible = activeTab == "Luxury"
		rerender()
	end)
	local yenLabel = WindowKit.label(body, "Yen", 0, 22, WindowKit.WINDOW_W, 16, "", MenuKit.SMALL, Colors.GoldHi, Enum.TextXAlignment.Center)

	-- Clearance (F2P Yen Shop) ------------------------------------------------
	local scroll, setHeight = WindowKit.scroller(clearancePage, "List", 8, 2, WindowKit.WINDOW_W - 16, 212)
	local hintLabel = WindowKit.label(clearancePage, "Hint", 10, 218, WindowKit.WINDOW_W - 20, 14, "BARGAIN STOCK  ·  RESTOCK SUPPLIES & STARTER GEAR", MenuKit.TINY, Colors.Muted)

	-- Luxury Boutique ---------------------------------------------------------
	WindowKit.label(luxuryPage, "LuxTitle", 12, 6, 360, 16, "LUXURY BOUTIQUE", MenuKit.TEXT, Colors.GoldHi)
	WindowKit.label(luxuryPage, "LuxSub", 12, 24, 520, 14, "High-class cosmetics, extra save slots, and collector showcases.", MenuKit.TINY, Colors.Muted)
	local luxCatalog = {
		{ name = "EXTRA SAVE SLOT", price = "199 R$", desc = "Unlock an additional character slot on the Title Screen." },
		{ name = "STAND COSMETIC AURA", price = "149 R$", desc = "Custom Stand aura trail visible in the Hub and in Battle." },
		{ name = "COLLECTOR BACKDROP PACK", price = "99 R$", desc = "Exclusive animated stage portraits for your Bag & Build." },
	}
	for i, item in luxCatalog do
		local card = WindowKit.inset(luxuryPage, `Lux{i}`, 12, 48 + (i - 1) * 58, WindowKit.WINDOW_W - 24, 50, Colors.Row, Colors.RowEdge)
		WindowKit.label(card, "Name", 12, 6, 340, 16, item.name, MenuKit.SMALL, Colors.GoldHi)
		WindowKit.label(card, "Desc", 12, 24, 380, 16, item.desc, MenuKit.TINY, Colors.Muted)
		local btn = WindowKit.button(card, "Buy", WindowKit.WINDOW_W - 24 - 110, 11, 98, 28, item.price, "Gold", MenuKit.SMALL)
		btn.button.Activated:Connect(function()
			actions.toast(`{item.name} ({item.price}) unlocks at launch!`)
		end)
	end

	local function ownedCount(inventory: Inventory, itemId: string): number
		local count = 0
		for _, entry in inventory.entries do
			if entry.item.itemId == itemId then
				count += if entry.kind == "Stack" then entry.quantity else 1
			end
		end
		return count
	end

	function rerender()
		tabs.set(activeTab)
		local current = snapshot
		if not current or current.scene.kind ~= "Hub" then return end
		local hub = current.scene.hub
		local inventory = current.scene.inventory
		local yen = current.character.yen
		yenLabel.Text = `{yen} YEN`

		for _, child in scroll:GetChildren() do
			if child:IsA("GuiObject") then child:Destroy() end
		end
		local y = 2
		for _, offer in hub.shopOffers do
			local row = WindowKit.inset(scroll, `Offer_{offer.id}`, 0, y, WindowKit.WINDOW_W - 26, 46, Colors.Row, Colors.RowEdge)
			local tile = WindowKit.tile(row, "Icon", 5, 5, 36, "")
			tile.set(offer.item.iconKey, offer.item.label, nil, "Common")
			local owned = ownedCount(inventory, offer.item.itemId)
			WindowKit.label(row, "Name", 48, 5, 220, 14, string.upper(offer.item.label), MenuKit.SMALL, Colors.Text)
			WindowKit.label(row, "Price", 48, 21, 220, 14, `{offer.unitPriceYen} YEN   ·   OWN {owned}`, MenuKit.TINY, Colors.Gold)

			local qty = math.clamp(quantities[offer.id] or 1, 1, math.max(1, offer.maxQuantity))
			quantities[offer.id] = qty
			local stepper = offer.kind == "BeltSupply" and offer.maxQuantity > 1
			if stepper then
				local minus = WindowKit.button(row, "Minus", 290, 11, 24, 24, "-", "Normal", MenuKit.SMALL)
				WindowKit.label(row, "Qty", 316, 11, 28, 24, `{qty}`, MenuKit.SMALL, Colors.Text, Enum.TextXAlignment.Center)
				local plus = WindowKit.button(row, "Plus", 346, 11, 24, 24, "+", "Normal", MenuKit.SMALL)
				minus.setEnabled(not busy and qty > 1)
				plus.setEnabled(not busy and qty < offer.maxQuantity and (qty + 1) * offer.unitPriceYen <= yen)
				minus.button.Activated:Connect(function()
					if busy then return end
					quantities[offer.id] = math.max(1, qty - 1)
					hintLabel.Text = offer.item.description
					rerender()
				end)
				plus.button.Activated:Connect(function()
					if busy then return end
					quantities[offer.id] = math.min(offer.maxQuantity, qty + 1)
					hintLabel.Text = offer.item.description
					rerender()
				end)
			end

			local canBuy = offer.legality.canUse and not busy and qty * offer.unitPriceYen <= yen
			local buyText = if offer.legality.canUse then `BUY {qty * offer.unitPriceYen}Y` else "SOLD OUT"
			local buyBtn = WindowKit.button(row, "Buy", WindowKit.WINDOW_W - 26 - 118, 9, 110, 28, buyText, if canBuy then "Primary" else "Muted", MenuKit.TINY)
			buyBtn.button.Activated:Connect(function()
				if busy then return end
				hintLabel.Text = offer.item.description
				if not offer.legality.canUse then
					actions.toast(CampaignUi.reason(offer.legality))
					return
				end
				actions.submit({ kind = "PurchaseOffer", offerId = offer.id, quantity = quantities[offer.id] or 1 })
			end)
			y += 50
		end
		setHeight(y + 4)
	end

	return {
		render = function(current: Snapshot)
			snapshot = current
			rerender()
		end,
		setBusy = function(value: boolean)
			busy = value
			rerender()
		end,
		destroy = function()
			window.destroy()
		end,
	}
end

return BazaarWindow
