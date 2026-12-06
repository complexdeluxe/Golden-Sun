--!strict
-- Drop-in AssetManifest for Pixel's Bizarre Adventure (Synced via Open Cloud)
-- Preserves all existing Phase 0-2 keys and includes all uploaded icons, bodies, tintable hair, Act 1 fighters, Part 3 Stand sheets, and stages.

export type AssetId = string
export type AssetKey =
	  "TutorialStage"
	| "MoriohHubMap"
	| "PlayerIdle"
	| "DarioIdle"
	| "DarioWifeIdle"
	| "PocketWatchIcon"
	| "BlackSabbathStage"
	| "BlackSabbathIdle"
	| "CompanionIdle"
	| "DannyIdle"
	| "MineralWaterIcon"
	| "CapreseSaladIcon"
	| "MedKitIcon"
	| "CoffeeGumIcon"
	| "BloodVialIcon"
	| "UVFlashIcon"
	| "SmellingSaltsIcon"
	| "SmokePelletIcon"
	| "PassioneEspressoIcon"
	| "SpikedWhetstoneIcon"
	| "TrainingWrapsIcon"
	| "BrimmedCapIcon"
	| "PaddedHeadguardIcon"
	| "QuiltedJacketIcon"
	| "RunnersVestIcon"
	| "AnubisCursedKatanaIcon"
	| "BalancedGripsIcon"
	| "ClackerVolleyIcon"
	| "EmperorsRevolverIcon"
	| "FocusingBeadsIcon"
	| "GlassCharmIcon"
	| "HandMirrorIcon"
	| "IronSignetIcon"
	| "LuckAndPluckIcon"
	| "TarotFocusDeckIcon"
	| "FieldDressingIcon"
	| "ScoutingMapIcon"
	| "HolyWaterIcon"
	| "ZeppelisCheckeredHatIcon"
	| "CaesarsHeadbandIcon"
	| "JotarosTornCapIcon"
	| "JosukesPeacePinIcon"
	| "BrunosZipperBroochIcon"
	| "OpticalTargetingLensIcon"
	| "StroheimUVVisorIcon"
	| "HydraulicCrushArmIcon"
	| "AbdominalAutocannonIcon"
	| "OverclockCoProcessorIcon"
	| "OverclockedAjaCoreIcon"
	| "StandArrowIcon"
	| "StandArrowKeyArt"
	| "RequiemArrowIcon"
	| "RokakaFruitIcon"
	| "GoldenAppleIcon"
	| "StoneMaskIcon"
	| "RedStoneOfAjaIcon"
	| "DiosDiaryIcon"
	| "StandDiscIcon"
	| "RacePhialIcon"
	| "ResonanceShardIcon"
	| "SalvageShardsIcon"
	| "ExpeditionTicketIcon"
	| "IceDemonCrownIcon"
	| "IceDemonCoatIcon"
	| "UltimateLifeformCrestIcon"
	| "UltimateLifeformGarbIcon"
	| "CrusadersWorldHelmIcon"
	| "CrusadersWorldJacketIcon"
	| "QuietLifeCrestIcon"
	| "QuietLifeSuitIcon"
	| "CrimsonEmperorCrownIcon"
	| "CrimsonEmperorVestIcon"
	| "PlayerBodyFair"
	| "PlayerBodyTan"
	| "PlayerBodyBrown"
	| "PlayerBodyDeep"
	| "HairBuzz"
	| "HairPompadour"
	| "HairLong"
	| "HairSpiky"
	| "HairCap"
	| "HairCapTrim"
	| "OgreStreetStage"
	| "NightAlleyStage"
	| "OgreHideoutStage"
	| "TokyoJailStage"
	| "TokyoSchoolyardStage"
	| "TigerBalmGardenStage"
	| "DioCastleStage"
	| "RomeCatacombsStage"
	| "SkeletonHeelStoneStage"
	| "CalcuttaStage"
	| "DesertedTownStage"
	| "CairoRoadStage"
	| "CairoAlleyStage"
	| "DioMansionGatesStage"
	| "DioMansionHallStage"
	| "CairoBridgeStage"
	| "MoriohTownStage"
	| "NijimuraHouseStage"
	| "BoyoyoingCapeStage"
	| "TailorDistrictStage"
	| "KiraEstateStage"
	| "ChaosInMoriohStage"
	| "NaplesTrainStationStage"
	| "VeniceCanalsStage"
	| "RomeStreetsStage"
	| "RomeOutskirtsStage"
	| "RomanColosseumStage"
	| "RomeSanctumStage"
	| "OgreBrawlerIdle"
	| "OgreKnifemanIdle"
	| "OgreLookoutIdle"
	| "JailThugIdle"
	| "HarborDuelistIdle"
	| "KakyoinIdle"
	| "AvdolIdle"
	| "HierophantGreenSheet"
	| "EmeraldSplashEffect"
	| "MagiciansRedSheet"
	| "SilverChariotSheet"
	| "StarPlatinumSheet"
	| "TheWorldSheet"
	| "EmperorSheet"
	| "AnubisSheet"
	| "StationBazaarLuxury"
	| "StationExpeditionBoard"
	| "StationBlacksmith"
	| "StationCatacombs"

	| "EchoesStandSheet"
	| "BlackSabbathStandSheet"
	| "HierophantGreenStandSheet"
	| "TheFoolStandSheet"
	| "StarPlatinumStandSheet"
	| "TheWorldStandSheet"
	| "ShadowTheWorldStandSheet"
	| "CreamStandSheet"
	| "CrazyDiamondStandSheet"
	| "TheHandStandSheet"
	| "HeavensDoorStandSheet"
	| "RedHotChiliPepperStandSheet"
	| "KillerQueenStandSheet"
	| "HighwayStarStandSheet"
	| "GoldExperienceStandSheet"
	| "StickyFingersStandSheet"
	| "SpiceGirlStandSheet"
	| "KingCrimsonStandSheet"
	| "GoldExperienceRequiemStandSheet"
	| "MoodyBluesStandSheet"
	| "TheGratefulDeadStandSheet"
	| "GreenDayStandSheet"
	| "AnubisStandIdle"
	| "JusticeStandIdle"
	| "HorusStandIdle"
	| "DarkBlueMoonStandIdle"
	| "SethanStandIdle"
	| "HarvestStandIdle"
	| "EnigmaStandIdle"
	| "SixPistolsStandIdle"
	| "MetallicaStandIdle"
	| "ChariotRequiemStandIdle"
	| "MagiciansRedStandIdle"
	| "HermitPurpleStandIdle"
	| "TheWorldOverHeavenStandIdle"
	| "AerosmithStandIdle"
	| "PurpleHazeStandIdle"
	| "D4cStandSheet"
	| "DiverDownStandSheet"
	| "KillerQueenP8StandSheet"
	| "KingCrimsonRequiemStandSheet"
	| "KissStandSheet"
	| "ScaryMonstersStandSheet"
	| "SoftAndWetStandSheet"
	| "StarPlatinumTheWorldStandSheet"
	| "StoneFreeStandSheet"
	| "TheWorldAuStandSheet"
	| "TuskAct4StandSheet"
	| "WeatherReportStandSheet"
	| "WhitesnakeStandSheet"
	| "WonderOfUStandSheet"







-- Asset 0 is an unset placeholder. Render a local fallback for it.
local assets: { [AssetKey]: AssetId } = {
	TutorialStage = "rbxassetid://125950299050411", -- [STAGE 320x180] Raining Carriage Crash backdrop
	MoriohHubMap = "rbxassetid://105620780195279", -- [MAP 640x360] Morioh Public Hub
	PlayerIdle = "rbxassetid://132770080817195", -- [CHARACTER_LEGACY 96x96] Default modular fighter base (Tan)
	DarioIdle = "rbxassetid://122621350377738", -- [CHARACTER 96x96] Tutorial Boss: Dario Brando battle idle (Row 88)
	DarioWifeIdle = "rbxassetid://139194949847303", -- [CHARACTER 96x96] Tutorial Wave 2: Dario's Wife battle idle (Row 88)
	PocketWatchIcon = "rbxassetid://113913891571079", -- [ICON 32x32] George's Pocket Watch
	BlackSabbathStage = "rbxassetid://102434676539926", -- [STAGE 320x180] Midnight alley backdrop (until Polpo's Courtyard)
	BlackSabbathIdle = "rbxassetid://129209179032147", -- [STAND 96x96] Black Sabbath battle idle
	CompanionIdle = "rbxassetid://73342318441872", -- [CHARACTER 96x96] Part 1 D1 Boss & Companion: Robert E. O. Speedwagon battle idle (Row 88)
	DannyIdle = "rbxassetid://122682783891271", -- [CHARACTER 96x96] Part 1 Tutorial Companion: Danny battle idle (Row 88)
	MineralWaterIcon = "rbxassetid://86790749217874", -- [ICON 32x32] CampaignStarter tonio-water
	CapreseSaladIcon = "rbxassetid://122403441625128", -- [ICON 32x32] Tonio's Caprese Salad
	MedKitIcon = "rbxassetid://72655041178911", -- [ICON 32x32] CampaignStarter med-kit
	CoffeeGumIcon = "rbxassetid://105514548417299", -- [ICON 32x32] Coffee Gum
	BloodVialIcon = "rbxassetid://136331632054039", -- [ICON 32x32] Sealed Blood Vial
	UVFlashIcon = "rbxassetid://134119286566601", -- [ICON 32x32] UV Flash Capsule
	SmellingSaltsIcon = "rbxassetid://100802671092264", -- [ICON 32x32] Smelling Salts
	SmokePelletIcon = "rbxassetid://126856140624788", -- [ICON 32x32] Smoke Pellet
	PassioneEspressoIcon = "rbxassetid://135622031033283", -- [ICON 32x32] Passione Espresso
	SpikedWhetstoneIcon = "rbxassetid://115538019988861", -- [ICON 32x32] Spiked Whetstone
	TrainingWrapsIcon = "rbxassetid://114572471184242", -- [ICON 32x32] CampaignStarter training-wraps
	BrimmedCapIcon = "rbxassetid://107823392852812", -- [ICON 32x32] CampaignStarter brimmed-cap
	PaddedHeadguardIcon = "rbxassetid://140267348463671", -- [ICON 32x32] Padded Headguard
	QuiltedJacketIcon = "rbxassetid://89774639444413", -- [ICON 32x32] Quilted Jacket
	RunnersVestIcon = "rbxassetid://133739002290390", -- [ICON 32x32] Runner's Vest
	AnubisCursedKatanaIcon = "rbxassetid://73788252021177", -- [ICON 32x32] Anubis Cursed Katana
	BalancedGripsIcon = "rbxassetid://92808907515002", -- [ICON 32x32] Balanced Grips
	ClackerVolleyIcon = "rbxassetid://137457862361448", -- [ICON 32x32] Clacker Volley
	EmperorsRevolverIcon = "rbxassetid://119178008787918", -- [ICON 32x32] Emperor's Revolver
	FocusingBeadsIcon = "rbxassetid://110157242861469", -- [ICON 32x32] Focusing Beads
	GlassCharmIcon = "rbxassetid://133464432302146", -- [ICON 32x32] Glass Charm
	HandMirrorIcon = "rbxassetid://106616597528811", -- [ICON 32x32] Hand Mirror
	IronSignetIcon = "rbxassetid://137418173329194", -- [ICON 32x32] Iron Signet
	LuckAndPluckIcon = "rbxassetid://78734460210023", -- [ICON 32x32] Luck & Pluck
	TarotFocusDeckIcon = "rbxassetid://103099880904954", -- [ICON 32x32] Tarot Focus Deck
	FieldDressingIcon = "rbxassetid://139641687248584", -- [ICON 32x32] Field Dressing
	ScoutingMapIcon = "rbxassetid://116532696250608", -- [ICON 32x32] Scouting Map
	HolyWaterIcon = "rbxassetid://107639094064349", -- [ICON 32x32] Holy Water (Cursed purification)
	ZeppelisCheckeredHatIcon = "rbxassetid://115443681398857", -- [ICON 32x32] Zeppeli's Checkered Hat
	CaesarsHeadbandIcon = "rbxassetid://112346659668642", -- [ICON 32x32] Caesar's Headband
	JotarosTornCapIcon = "rbxassetid://115585392985823", -- [ICON 32x32] Jotaro's Torn Cap
	JosukesPeacePinIcon = "rbxassetid://80063957524447", -- [ICON 32x32] Josuke's Peace Pin
	BrunosZipperBroochIcon = "rbxassetid://83819415407967", -- [ICON 32x32] Bruno's Zipper Brooch
	OpticalTargetingLensIcon = "rbxassetid://71448109040106", -- [ICON 32x32] Optical Targeting Lens
	StroheimUVVisorIcon = "rbxassetid://90764369178715", -- [ICON 32x32] Stroheim UV Visor
	HydraulicCrushArmIcon = "rbxassetid://105545592807846", -- [ICON 32x32] Hydraulic Crush Arm
	AbdominalAutocannonIcon = "rbxassetid://138094834985461", -- [ICON 32x32] Abdominal Autocannon
	OverclockCoProcessorIcon = "rbxassetid://120881033569453", -- [ICON 32x32] Overclock Co-Processor
	OverclockedAjaCoreIcon = "rbxassetid://112763929286741", -- [ICON 32x32] Overclocked Aja Core
	StandArrowIcon = "rbxassetid://78584791833804", -- [ICON 32x32] Native 32x32 inventory icon
	StandArrowKeyArt = "rbxassetid://140040184791326", -- [KEY_ART high-res] High-res Awakening modal ONLY (never grid)
	RequiemArrowIcon = "rbxassetid://115141792917412", -- [ICON 32x32] Requiem Arrow
	RokakaFruitIcon = "rbxassetid://84590666707842", -- [ICON 32x32] Rokaka Fruit
	GoldenAppleIcon = "rbxassetid://119056957703747", -- [ICON 32x32] The Golden Apple
	StoneMaskIcon = "rbxassetid://104303450492794", -- [ICON 32x32] Stone Mask
	RedStoneOfAjaIcon = "rbxassetid://101214815920673", -- [ICON 32x32] Red Stone of Aja
	DiosDiaryIcon = "rbxassetid://101711207518316", -- [ICON 32x32] DIO's Diary
	StandDiscIcon = "rbxassetid://128992424415147", -- [ICON 32x32] Stand Disc
	RacePhialIcon = "rbxassetid://94722316203355", -- [ICON 32x32] Race Phial
	ResonanceShardIcon = "rbxassetid://111559066941620", -- [ICON 32x32] Resonance Shard
	SalvageShardsIcon = "rbxassetid://78198025430743", -- [ICON 32x32] Salvage Shards
	ExpeditionTicketIcon = "rbxassetid://114679234178823", -- [ICON 32x32] Expedition Ticket
	IceDemonCrownIcon = "rbxassetid://88377497834561", -- [ICON 32x32] P1 Dio Head
	IceDemonCoatIcon = "rbxassetid://120975505883332", -- [ICON 32x32] P1 Dio Body
	UltimateLifeformCrestIcon = "rbxassetid://109069330085843", -- [ICON 32x32] P2 Kars Head
	UltimateLifeformGarbIcon = "rbxassetid://94734172560326", -- [ICON 32x32] P2 Kars Body
	CrusadersWorldHelmIcon = "rbxassetid://132611250431866", -- [ICON 32x32] P3 DIO Head
	CrusadersWorldJacketIcon = "rbxassetid://115341134394219", -- [ICON 32x32] P3 DIO Body
	QuietLifeCrestIcon = "rbxassetid://140218280405357", -- [ICON 32x32] P4 Kira Head
	QuietLifeSuitIcon = "rbxassetid://92071380310905", -- [ICON 32x32] P4 Kira Body
	CrimsonEmperorCrownIcon = "rbxassetid://81004039799627", -- [ICON 32x32] P5 Diavolo Head
	CrimsonEmperorVestIcon = "rbxassetid://137821180810338", -- [ICON 32x32] P5 Diavolo Body
	PlayerBodyFair = "rbxassetid://138369849875294", -- [BODY 96x96] SkinTone Fair
	PlayerBodyTan = "rbxassetid://132770080817195", -- [BODY 96x96] SkinTone Tan (Default)
	PlayerBodyBrown = "rbxassetid://124746187243630", -- [BODY 96x96] SkinTone Brown
	PlayerBodyDeep = "rbxassetid://121818290268430", -- [BODY 96x96] SkinTone Deep
	HairBuzz = "rbxassetid://112398514109799", -- [HAIR 96x96] Hair ID: buzz (Neutral greyscale for live ImageColor3 tinting)
	HairPompadour = "rbxassetid://86958938226517", -- [HAIR 96x96] Hair ID: pompadour (Neutral greyscale for live ImageColor3 tinting)
	HairLong = "rbxassetid://113806875118844", -- [HAIR 96x96] Hair ID: long (Neutral greyscale for live ImageColor3 tinting)
	HairSpiky = "rbxassetid://119293671263207", -- [HAIR 96x96] Hair ID: spiky (Neutral greyscale for live ImageColor3 tinting)
	HairCap = "rbxassetid://118745859821736", -- [HAIR 96x96] Hair ID: cap (Neutral greyscale for live ImageColor3 tinting)
	HairCapTrim = "rbxassetid://76244511706218", -- [HAIR_TRIM 96x96] Layer-3 untinted gold emblem & cord for live ImageColor3 tinted HairCap
	OgreStreetStage = "rbxassetid://102606650650906", -- [STAGE 320x180] Part 1 F1 Ogre Street
	NightAlleyStage = "rbxassetid://102434676539926", -- [STAGE 320x180] Part 1 F2 Night Alley
	OgreHideoutStage = "rbxassetid://94526774504905", -- [STAGE 320x180] Part 1 D1 Ogre Street Hideout
	TokyoJailStage = "rbxassetid://98531213600849", -- [STAGE 320x180] Part 3 F1 Tokyo Jail
	TokyoSchoolyardStage = "rbxassetid://138505143024990", -- [STAGE 320x180] Part 3 F2 Tokyo Schoolyard
	TigerBalmGardenStage = "rbxassetid://120892312288437", -- [STAGE 320x180] Part 3 D1 Tiger Balm Garden
	DioCastleStage = "rbxassetid://73428746662715", -- [STAGE 320x180] Part 1 Castle
	RomeCatacombsStage = "rbxassetid://0", -- [STAGE 320x180] NEEDS FIX: MUGEN Awakening preview is black layer
	SkeletonHeelStoneStage = "rbxassetid://91125722725749", -- [STAGE 320x180] Part 2 D3 Wamuu Arena (Verified)
	CalcuttaStage = "rbxassetid://0", -- [STAGE 320x180] NEEDS FIX: MUGEN Calcutta preview has red tint
	DesertedTownStage = "rbxassetid://0", -- [STAGE 320x180] NEEDS FIX: MUGEN preview is sky-gradient only
	CairoRoadStage = "rbxassetid://0", -- [STAGE 320x180] NEEDS FIX: MUGEN magenta cutout mask
	CairoAlleyStage = "rbxassetid://0", -- [STAGE 320x180] NEEDS FIX: MUGEN preview is sky-only layer
	DioMansionGatesStage = "rbxassetid://72583588366999", -- [STAGE 320x180] Part 3 F7 Mansion Gates (Verified)
	DioMansionHallStage = "rbxassetid://120360623539105", -- [STAGE 320x180] Part 3 D3 Vanilla Ice (Verified)
	CairoBridgeStage = "rbxassetid://130232004702893", -- [STAGE 320x180] Part 3 Castle DIO (Verified)
	MoriohTownStage = "rbxassetid://113168031827774", -- [STAGE 320x180] Part 4 F1 Morioh Station (Verified)
	NijimuraHouseStage = "rbxassetid://101781386959912", -- [STAGE 320x180] Part 4 F2 Nijimura House (Verified)
	BoyoyoingCapeStage = "rbxassetid://0", -- [STAGE 320x180] NEEDS FIX: MUGEN preview is sky-only layer
	TailorDistrictStage = "rbxassetid://0", -- [STAGE 320x180] NEEDS FIX: MUGEN magenta cutout mask
	KiraEstateStage = "rbxassetid://0", -- [STAGE 320x180] NEEDS FIX: MUGEN preview is sky-only layer
	ChaosInMoriohStage = "rbxassetid://0", -- [STAGE 320x180] NEEDS FIX: MUGEN MANU_Jo-06 preview has red tint
	NaplesTrainStationStage = "rbxassetid://124750804424788", -- [STAGE 320x180] Part 5 F1 Naples Station (Verified)
	VeniceCanalsStage = "rbxassetid://0", -- [STAGE 320x180] PARTIAL: MUGEN rooftops + sky only (missing canal water)
	RomeStreetsStage = "rbxassetid://0", -- [STAGE 320x180] NEEDS FIX: MUGEN preview is sky gradient + birds
	RomeOutskirtsStage = "rbxassetid://118285655449966", -- [STAGE 320x180] Part 5 F7 Rome Outskirts (Verified)
	RomanColosseumStage = "rbxassetid://95090540884864", -- [STAGE 320x180] Part 5 D3 Roman Colosseum (Verified)
	RomeSanctumStage = "rbxassetid://0", -- [STAGE 320x180] NEEDS FIX: MUGEN gio2 preview has red tint
	OgreBrawlerIdle = "rbxassetid://122405969088067", -- [CHARACTER 96x96] Part 1 F1 Ogre Street Brawler battle idle (Row 88)
	OgreKnifemanIdle = "rbxassetid://129098934960515", -- [CHARACTER 96x96] Part 1 F2 Ogre Street Knifeman battle idle (Row 88)
	OgreLookoutIdle = "rbxassetid://113869937564800", -- [CHARACTER 96x96] Part 1 D1 Wave 1 Ogre Street Lookout battle idle (Row 88)
	JailThugIdle = "rbxassetid://115315353830216", -- [CHARACTER 96x96] Part 3 F1 Stand-Awakened Jail Thug battle idle (Row 88)
	HarborDuelistIdle = "rbxassetid://96338018277308", -- [CHARACTER 96x96] Part 3 D1 Wave 1 Harbor Sword Duelist battle idle (Row 88)
	KakyoinIdle = "rbxassetid://111276683171946", -- [CHARACTER 96x96] Part 3 F2 Kakyoin battle idle (MUGEN v7 Row 88)
	AvdolIdle = "rbxassetid://118601613443071", -- [CHARACTER 96x96] Part 3 D1 Wave 2 & Companion: Avdol battle idle (MUGEN v7 Row 88)
	HierophantGreenSheet = "rbxassetid://95098649469348", -- [STAND_SHEET 960x96] Grounded 10-frame 96x96 horizontal sheet (idle/guard/hit/basic/skill/heavy/finisher)
	EmeraldSplashEffect = "rbxassetid://0", -- [VFX 32x32] Standalone projectile cell, centered on a transparent canvas.
	MagiciansRedSheet = "rbxassetid://106283174462346", -- [STAND_SHEET 960x96] Grounded 10-frame 96x96 horizontal sheet (idle/guard/hit/basic/skill/heavy/finisher)
	SilverChariotSheet = "rbxassetid://82360207194233", -- [STAND_SHEET Stand-Only 2D grid] Silver Chariot Stand-only sheet
	StarPlatinumSheet = "rbxassetid://126116770985426", -- [STAND_SHEET 960x96] Grounded 10-frame 96x96 horizontal sheet (idle/guard/hit/basic/skill/heavy/finisher)
	TheWorldSheet = "rbxassetid://73191403027477", -- [STAND_SHEET 960x96] Grounded 10-frame 96x96 horizontal sheet (idle/guard/hit/basic/skill/heavy/finisher)
	EmperorSheet = "rbxassetid://104152246077452", -- [STAND_SHEET 960x96] Grounded 10-frame 96x96 horizontal sheet (idle/guard/hit/basic/skill/heavy/finisher)
	AnubisSheet = "rbxassetid://138418549971432", -- [STAND_SHEET 960x96] Grounded 10-frame 96x96 horizontal sheet (idle/guard/hit/basic/skill/heavy/finisher)
	StationBazaarLuxury = "rbxthumb://type=Asset&id=103538250244974&w=420&h=420", -- [STATION] Bazaar Luxury Boutique backdrop (decal 103538250244974)
	StationExpeditionBoard = "rbxthumb://type=Asset&id=78525820061978&w=420&h=420", -- [STATION] Expedition Board backdrop (decal 78525820061978)
	StationBlacksmith = "rbxthumb://type=Asset&id=102985889516505&w=420&h=420", -- [STATION] Blacksmith Forge backdrop (decal 102985889516505)
	StationCatacombs = "rbxthumb://type=Asset&id=137124691594120&w=420&h=420", -- [STATION] Catacombs Subway backdrop (decal 137124691594120)
	EchoesStandSheet = "rbxassetid://99590953683791", -- [STAND_SHEET 480x192 (5x2)] Launch Stand-only (echoes)
	BlackSabbathStandSheet = "rbxassetid://73925774963079", -- [STAND_SHEET 384x288 (4x3)] Launch Stand-only (black_sabbath)
	HierophantGreenStandSheet = "rbxassetid://133464739544968", -- [STAND_SHEET 576x480 (6x5)] Launch Stand-only (hierophant_green)
	TheFoolStandSheet = "rbxassetid://124492277608447", -- [STAND_SHEET 288x192 (3x2)] Launch Stand-only (the_fool)
	StarPlatinumStandSheet = "rbxassetid://102491595470169", -- [STAND_SHEET 768x576 (8x6)] Launch Stand-only (star_platinum)
	TheWorldStandSheet = "rbxassetid://121893293788999", -- [STAND_SHEET 864x576 (9x6)] Launch Stand-only (the_world)
	ShadowTheWorldStandSheet = "rbxassetid://117401995402453", -- [STAND_SHEET 576x576 (6x6)] Launch Stand-only (shadow_the_world)
	CreamStandSheet = "rbxassetid://100984239384480", -- [STAND_SHEET 960x576 (10x6)] Launch Stand-only (cream)
	CrazyDiamondStandSheet = "rbxassetid://132134372615627", -- [STAND_SHEET 960x576 (10x6)] Launch Stand-only (crazy_diamond)
	TheHandStandSheet = "rbxassetid://73115568311802", -- [STAND_SHEET 480x192 (5x2)] Launch Stand-only (the_hand)
	HeavensDoorStandSheet = "rbxassetid://135243029386487", -- [STAND_SHEET 480x192 (5x2)] Launch Stand-only (heavens_door)
	RedHotChiliPepperStandSheet = "rbxassetid://139291394907047", -- [STAND_SHEET 480x384 (5x4)] Launch Stand-only (red_hot_chili_pepper)
	KillerQueenStandSheet = "rbxassetid://114078128166379", -- [STAND_SHEET 960x576 (10x6)] Launch Stand-only (killer_queen)
	HighwayStarStandSheet = "rbxassetid://111416147991136", -- [STAND_SHEET 384x288 (4x3)] Launch Stand-only (highway_star)
	GoldExperienceStandSheet = "rbxassetid://124224510355467", -- [STAND_SHEET 960x576 (10x6)] Launch Stand-only (gold_experience)
	StickyFingersStandSheet = "rbxassetid://112773511858873", -- [STAND_SHEET 480x288 (5x3)] Launch Stand-only (sticky_fingers)
	SpiceGirlStandSheet = "rbxassetid://93155683855345", -- [STAND_SHEET 960x480 (10x5)] Launch Stand-only (spice_girl)
	KingCrimsonStandSheet = "rbxassetid://138901333856788", -- [STAND_SHEET 960x576 (10x6)] Launch Stand-only (king_crimson)
	GoldExperienceRequiemStandSheet = "rbxassetid://97845236120554", -- [STAND_SHEET 96x96 (1x1)] Launch Stand-only (gold_experience_requiem)
	MoodyBluesStandSheet = "rbxassetid://76735900358864", -- [STAND_SHEET 960x576 (10x6)] Launch Stand-only (moody_blues)
	TheGratefulDeadStandSheet = "rbxassetid://112936097426042", -- [STAND_SHEET 960x288 (10x3)] Launch Stand-only (the_grateful_dead)
	GreenDayStandSheet = "rbxassetid://118617749126969", -- [STAND_SHEET 960x480 (10x5)] Launch Stand-only (green_day)
	AnubisStandIdle = "rbxassetid://135746308557488", -- [STAND_IDLE 96x96] Launch Stand-only (anubis)
	JusticeStandIdle = "rbxassetid://93612305361450", -- [STAND_IDLE 96x96] Launch Stand-only (justice)
	HorusStandIdle = "rbxassetid://115366680572113", -- [STAND_IDLE 96x96] Launch Stand-only (horus)
	DarkBlueMoonStandIdle = "rbxassetid://138104328379936", -- [STAND_IDLE 96x96] Launch Stand-only (dark_blue_moon)
	SethanStandIdle = "rbxassetid://107856611942513", -- [STAND_IDLE 96x96] Launch Stand-only (sethan)
	HarvestStandIdle = "rbxassetid://101700999446085", -- [STAND_IDLE 96x96] Launch Stand-only (harvest)
	EnigmaStandIdle = "rbxassetid://110720236241618", -- [STAND_IDLE 96x96] Launch Stand-only (enigma)
	SixPistolsStandIdle = "rbxassetid://136124013797491", -- [STAND_IDLE 96x96] Launch Stand-only (six_pistols)
	MetallicaStandIdle = "rbxassetid://139010757208072", -- [STAND_IDLE 96x96] Launch Stand-only (metallica)
	ChariotRequiemStandIdle = "rbxassetid://129759333276819", -- [STAND_IDLE 96x96] Launch Stand-only (chariot_requiem)
	MagiciansRedStandIdle = "rbxassetid://74824887381338", -- [STAND_IDLE 96x96] Launch Stand-only (magicians_red)
	HermitPurpleStandIdle = "rbxassetid://94851225358919", -- [STAND_IDLE 96x96] Launch Stand-only (hermit_purple)
	TheWorldOverHeavenStandIdle = "rbxassetid://110813018758588", -- [STAND_IDLE 96x96] Launch Stand-only (the_world_over_heaven)
	AerosmithStandIdle = "rbxassetid://129262439073952", -- [STAND_IDLE 96x96] Launch Stand-only (aerosmith)
	PurpleHazeStandIdle = "rbxassetid://113793752857501", -- [STAND_IDLE 96x96] Launch Stand-only (purple_haze)
	D4cStandSheet = "rbxassetid://87856196156351", -- [STAND_SHEET 864x576 (9x6)] Bonus Stand-only (d4c)
	DiverDownStandSheet = "rbxassetid://137616322188994", -- [STAND_SHEET 480x384 (5x4)] Bonus Stand-only (diver_down)
	KillerQueenP8StandSheet = "rbxassetid://117949814407045", -- [STAND_SHEET 672x384 (7x4)] Bonus Stand-only (killer_queen_p8)
	KingCrimsonRequiemStandSheet = "rbxassetid://80121109493737", -- [STAND_SHEET 960x576 (10x6)] Bonus Stand-only (king_crimson_requiem)
	KissStandSheet = "rbxassetid://72718896070954", -- [STAND_SHEET 384x384 (4x4)] Bonus Stand-only (kiss)
	ScaryMonstersStandSheet = "rbxassetid://75270553832204", -- [STAND_SHEET 672x384 (7x4)] Bonus Stand-only (scary_monsters)
	SoftAndWetStandSheet = "rbxassetid://83479000870996", -- [STAND_SHEET 768x480 (8x5)] Bonus Stand-only (soft_and_wet)
	StarPlatinumTheWorldStandSheet = "rbxassetid://86751029965837", -- [STAND_SHEET 960x576 (10x6)] Bonus Stand-only (star_platinum_the_world)
	StoneFreeStandSheet = "rbxassetid://119365579478266", -- [STAND_SHEET 672x192 (7x2)] Bonus Stand-only (stone_free)
	TheWorldAuStandSheet = "rbxassetid://112265191358769", -- [STAND_SHEET 960x576 (10x6)] Bonus Stand-only (the_world_au)
	TuskAct4StandSheet = "rbxassetid://129051024466909", -- [STAND_SHEET 960x480 (10x5)] Bonus Stand-only (tusk_act_4)
	WeatherReportStandSheet = "rbxassetid://129138456379841", -- [STAND_SHEET 960x480 (10x5)] Bonus Stand-only (weather_report)
	WhitesnakeStandSheet = "rbxassetid://123213753842429", -- [STAND_SHEET 672x384 (7x4)] Bonus Stand-only (whitesnake)
	WonderOfUStandSheet = "rbxassetid://87755679232618", -- [STAND_SHEET 960x576 (10x6)] Bonus Stand-only (wonder_of_u)



}

return table.freeze(assets)
