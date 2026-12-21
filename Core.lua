-- FusionGear: window controller and event router for WoW 3.3.5a
-- Creates panels after PLAYER_LOGIN and keeps Character and Inspect views in sync
local _, F = ...

-- { inventory slot ID, suffix of the Blizzard equipment button name }
F.EquipmentSlots = {
    { 1, "HeadSlot" }, { 2, "NeckSlot" }, { 3, "ShoulderSlot" },
    { 5, "ChestSlot" }, { 6, "WaistSlot" }, { 7, "LegsSlot" },
    { 8, "FeetSlot" }, { 9, "WristSlot" }, { 10, "HandsSlot" },
    { 11, "Finger0Slot" }, { 12, "Finger1Slot" },
    { 13, "Trinket0Slot" }, { 14, "Trinket1Slot" },
    { 15, "BackSlot" }, { 16, "MainHandSlot" },
    { 17, "SecondaryHandSlot" }, { 18, "RangedSlot" },
}

local TOGGLE_ON = { 1, 0.82, 0.22 }
local TOGGLE_OFF = { 0.85, 0.85, 0.85 }

local function MakeText(parent, font)
    local text = parent:CreateFontString(nil, "OVERLAY", font)
    text:SetJustifyH("LEFT")
    return text
end

local function SetShown(frame, visible)
    if visible then
        frame:Show()
    else
        frame:Hide()
    end
end

local function OptionName(inspect)
    return inspect and "showInspectPanel" or "showPanel"
end

local function Print(text)
    DEFAULT_CHAT_FRAME:AddMessage("FusionGear: " .. text)
end

-- Side panels

local function CreatePanelShell(name)
    local panel = CreateFrame("Frame", name, UIParent)
    panel:SetSize(390, 488)
    panel:SetFrameStrata("HIGH")
    panel:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 13,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    panel:SetBackdropColor(0.06, 0.07, 0.09, 0.97)
    panel:SetBackdropBorderColor(0.38, 0.40, 0.45, 1)

    local title = MakeText(panel, "GameFontNormal")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 13, -11)
    title:SetText("FusionGear")

    panel:Hide()
    return panel
end

local function CreateTabButton(panel, text, x, tab)
    local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    button:SetSize(110, 22)
    button:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -34)
    button:SetText(text)
    button:SetScript("OnClick", function()
        F:SetTab(tab)
    end)
    return button
end

function F:CreatePanel()
    local panel = CreatePanelShell("FusionGearPanel")
    panel.statsButton = CreateTabButton(panel, "Statistics", 12, "stats")
    panel.sourcesButton = CreateTabButton(panel, "Item Sources", 126, "sources")

    self:CreateStats(panel)
    self.panel = panel
    self.sourcesFrame = self:CreateSourceList(panel)
    self:SetTab("stats")
end

function F:CreateInspectPanel()
    local panel = CreatePanelShell("FusionGearInspectPanel")

    local heading = MakeText(panel, "GameFontNormal")
    heading:SetPoint("TOPLEFT", panel, "TOPLEFT", 15, -38)
    heading:SetText("Item Sources")

    self.inspectPanel = panel
    self.inspectSourcesFrame = self:CreateSourceList(panel)
end

function F:SetTab(name)
    local stats = name == "stats"
    local panel = self.panel

    self.currentTab = name
    panel:SetHeight(stats and 428 or 488)

    if stats then
        panel.statsButton:Disable()
        panel.sourcesButton:Enable()
    else
        panel.statsButton:Enable()
        panel.sourcesButton:Disable()
    end

    SetShown(self.statsFrame, stats)
    SetShown(self.sourcesFrame, not stats)
    self:Refresh()
end

-- Inspect state

function F:GetInspectUnit()
    local unit = InspectFrame and InspectFrame.unit
    if unit and UnitExists(unit) then
        return unit
    end
end

-- Reset inspect data only when the inspected character changes
function F:SyncInspectGuid(guid)
    if guid == self.inspectGuid then
        return
    end

    self.inspectGuid = guid
    self:ClearInspectSummary()
    self:ClearInspectSources()
    self:ResetEquipmentCache("Inspect")
end

function F:RefreshInspect()
    if not self.inspectPanel or not InspectFrame:IsShown() then
        return
    end

    local unit = self:GetInspectUnit()
    local guid = unit and UnitGUID(unit)
    self:SyncInspectGuid(guid)
    self:ApplyRaceBackground(InspectModelFrame, unit)

    if not unit or not guid then
        self:RefreshSlotLabels("Inspect", {})
        return
    end

    local items = self:ReadEquipment(unit)
    self:RefreshSlotLabels("Inspect", items)
    self:RefreshAverage(unit, items)
    return unit, items
end

function F:Refresh()
    local playerItems
    if PaperDollFrame:IsShown() then
        playerItems = self:ReadEquipment("player")
        self:RefreshSlotLabels("Character", playerItems)
        self:RefreshAverage("player", playerItems)
    end

    local _, inspectedItems = self:RefreshInspect()

    if self.panel:IsShown() then
        if self.currentTab == "stats" then
            self:RefreshStats()
        else
            self:RefreshSources(self.sourcesFrame, playerItems)
        end
    end

    if self.inspectPanel and self.inspectPanel:IsShown() then
        self:RefreshSources(self.inspectSourcesFrame, inspectedItems)
    end
end

function F:UpdateButtons()
    for prefix, button in pairs(self.toggleButtons) do
        local enabled = FusionGearDB[OptionName(prefix == "Inspect")]
        if button.fgEnabled ~= enabled then
            button.fgEnabled = enabled
            button:GetFontString():SetTextColor(unpack(enabled and TOGGLE_ON or TOGGLE_OFF))
        end
    end
end

-- Panel placement

-- Prefer the right side until the window gets close to the screen edge
function F:GetPanelSide(parent, panel)
    local right = parent:GetRight()
    local left = parent:GetLeft()
    local screenRight = UIParent:GetRight()
    local screenLeft = UIParent:GetLeft() or 0
    if right and left and screenRight then
        local availableRight = screenRight - right
        local availableLeft = left - screenLeft
        if availableRight < panel:GetWidth() - 18 and availableLeft > availableRight then
            return "LEFT"
        end
    end
    return "RIGHT"
end

-- Offset that keeps the panel inside the screen
function F:GetPanelOffset(parent, panel, side)
    local screenLeft = UIParent:GetLeft() or 0
    local screenRight = UIParent:GetRight()
    if side == "LEFT" then
        local left = parent:GetLeft()
        if left then
            return math.max(18, screenLeft + panel:GetWidth() + 4 - left)
        end
        return 18
    end
    local right = parent:GetRight()
    if right and screenRight then
        return math.min(-18, screenRight - panel:GetWidth() - right - 4)
    end
    return -18
end

function F:AnchorPanel(parent, panel, side, offset)
    if not parent or not panel then
        return
    end
    panel:SetParent(parent)
    panel:ClearAllPoints()
    side = side or self:GetPanelSide(parent, panel)
    offset = offset or self:GetPanelOffset(parent, panel, side)
    panel.anchorSide = side
    panel.anchorOffset = offset
    if side == "LEFT" then
        panel:SetPoint("TOPRIGHT", parent, "TOPLEFT", offset, -14)
    else
        panel:SetPoint("TOPLEFT", parent, "TOPRIGHT", offset, -14)
    end
    panel:SetFrameLevel(parent:GetFrameLevel() + 8)
end

-- Re-anchor only when the parent window has moved enough to change the result
function F:SyncPanelPosition(panel, parent)
    if not panel or not panel:IsShown() or not parent or not parent:IsShown() then
        return
    end
    local side = self:GetPanelSide(parent, panel)
    local offset = self:GetPanelOffset(parent, panel, side)
    if panel.anchorSide ~= side or math.abs((panel.anchorOffset or 0) - offset) > 1 then
        self:AnchorPanel(parent, panel, side, offset)
    end
end

-- Race background behind the 3D model

-- UnitRace file name -> DressUpBackground texture set
-- If a client lacks a set, point it to another race, e.g. Gnome = "Dwarf"
local RACE_BACKGROUNDS = {
    Human = "Human",
    Dwarf = "Dwarf",
    NightElf = "NightElf",
    Gnome = "Gnome",
    Draenei = "Draenei",
    Orc = "Orc",
    Scourge = "Scourge",
    Tauren = "Tauren",
    Troll = "Troll",
    BloodElf = "BloodElf",
}

local BACKGROUND_PATH = "Interface\\DressUpFrame\\DressUpBackground-"

-- Keeps GearScore and Item Level text readable (1 = full brightness)
local BACKGROUND_DIM = 0.82

-- DressUp art is four tiles: 256x255 and 62x255 on top, 256x128 and 62x128 below
-- The visible area is 318x331, so bottom tiles show only 76 of 128 rows
local ART_WIDTH, ART_HEIGHT = 318, 331
local ART_LEFT_WIDTH, ART_TOP_HEIGHT = 256, 255
local ART_BOTTOM_TILE_HEIGHT, ART_BOTTOM_HEIGHT = 128, 76

-- Textures live on the parent frame so the model frame always renders in front
-- Later only the top-left tile is sized and the bottom-left tile gets a height,
-- the other tiles follow their corners
local function CreateModelBackground(model)
    local parent = model:GetParent()
    local tiles = {}
    for index = 1, 4 do
        local tile = parent:CreateTexture(nil, "ARTWORK")
        tile:SetVertexColor(BACKGROUND_DIM, BACKGROUND_DIM, BACKGROUND_DIM)
        tile:Hide()
        tiles[index] = tile
    end

    local topLeft, topRight, bottomLeft, bottomRight = unpack(tiles)

    topLeft:SetPoint("TOPLEFT", model, "TOPLEFT")

    topRight:SetPoint("BOTTOMLEFT", topLeft, "BOTTOMRIGHT")
    topRight:SetPoint("TOPRIGHT", model, "TOPRIGHT")

    bottomLeft:SetPoint("TOPLEFT", topLeft, "BOTTOMLEFT")
    bottomLeft:SetPoint("TOPRIGHT", topLeft, "BOTTOMRIGHT")
    bottomLeft:SetTexCoord(0, 1, 0, ART_BOTTOM_HEIGHT / ART_BOTTOM_TILE_HEIGHT)

    bottomRight:SetPoint("TOPLEFT", topLeft, "BOTTOMRIGHT")
    bottomRight:SetPoint("BOTTOMRIGHT", model, "BOTTOMRIGHT")
    bottomRight:SetTexCoord(0, 1, 0, ART_BOTTOM_HEIGHT / ART_BOTTOM_TILE_HEIGHT)

    return tiles
end

-- Layout and textures are rewritten only when size or race changes
function F:ApplyRaceBackground(model, unit)
    if not model then
        return
    end

    local tiles = model.fgBackground
    if not tiles then
        tiles = CreateModelBackground(model)
        model.fgBackground = tiles
    end

    local width, height = model:GetWidth(), model:GetHeight()
    if tiles.width ~= width or tiles.height ~= height then
        tiles.width, tiles.height = width, height

        local topHeight = height * ART_TOP_HEIGHT / ART_HEIGHT
        tiles[1]:SetSize(width * ART_LEFT_WIDTH / ART_WIDTH, topHeight)
        tiles[3]:SetHeight(height - topHeight)
    end

    local key = unit and RACE_BACKGROUNDS[select(2, UnitRace(unit))]
    if key == tiles.key then
        return
    end

    tiles.key = key
    for index, tile in ipairs(tiles) do
        if key then
            tile:SetTexture(BACKGROUND_PATH .. key .. index)
            tile:Show()
        else
            tile:Hide()
        end
    end
end

-- Model takes the space left by hidden Blizzard stat categories
function F:ExpandCharacterModel()
    CharacterModelFrame:ClearAllPoints()
    CharacterModelFrame:SetPoint("TOPLEFT", PaperDollFrame, "TOPLEFT", 65, -78)
    CharacterModelFrame:SetSize(233, 294)
    self:ApplyRaceBackground(CharacterModelFrame, "player")
end

-- View switching

-- Show the panel of the active view and hide the other one
function F:ShowFor(view)
    local inspect = view == "inspect"
    local parent = inspect and InspectFrame or CharacterFrame
    if not parent:IsShown() then
        return
    end

    local panel = inspect and self.inspectPanel or self.panel
    local other = inspect and self.panel or self.inspectPanel

    self.activeView = view
    if other then
        other:Hide()
    end

    self:AnchorPanel(parent, panel)
    self.ticker:Show()

    local visible = FusionGearDB[OptionName(inspect)]
    -- An open Outfitter window covers the player panel
    if not inspect and OutfitterFrame and OutfitterFrame:IsShown() then
        visible = false
    end

    SetShown(panel, visible)
    self:UpdateButtons()
    self:Refresh()
end

local function ShowPlayerView()
    F:ShowFor("player")
end

local function ShowInspectView()
    F:ShowFor("inspect")
end

-- Opening a different view enables its panel, repeating the call toggles it
function F:TogglePanel(view)
    view = view or self.activeView or "player"
    local option = OptionName(view == "inspect")

    if self.activeView == view then
        FusionGearDB[option] = not FusionGearDB[option]
    else
        FusionGearDB[option] = true
    end

    self:ShowFor(view)
end

function F:CreateToggle(prefix, parent)
    local inspect = prefix == "Inspect"
    local rangedSlot = _G[prefix .. "RangedSlot"]

    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(48, 30)
    button:SetText(inspect and "Sources" or "Stats")

    if inspect then
        button:SetPoint("LEFT", rangedSlot, "RIGHT", 55, -7)
    else
        button:SetPoint("RIGHT", CharacterMainHandSlot, "LEFT", -8, -7)
    end

    button:SetFrameLevel(rangedSlot:GetFrameLevel() + 5)
    button:SetScript("OnClick", function()
        F:TogglePanel(inspect and "inspect" or "player")
    end)
    button:SetScript("OnEnter", function(frame)
        GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
        GameTooltip:SetText("Show / Hide FusionGear", 1, 0.82, 0.35)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    self.toggleButtons[prefix] = button
    self:UpdateButtons()
end

-- InspectUI is loaded by Blizzard on demand
function F:HookInspect()
    if self.inspectHooked or not InspectFrame then
        return
    end
    self.inspectHooked = true

    self:CreateSlotLabels("Inspect")
    self:CreateInspectPanel()
    self:CreateToggle("Inspect", InspectPaperDollFrame)
    self:CreateInspectSummary()

    InspectFrame:HookScript("OnShow", ShowInspectView)
    InspectFrame:HookScript("OnMouseDown", ShowInspectView)
    InspectFrame:HookScript("OnHide", function()
        F.inspectGuid = nil
        F:ResetEquipmentCache("Inspect")
        F.inspectPanel:Hide()

        if PaperDollFrame:IsShown() then
            F:ShowFor("player")
        else
            F.ticker:Hide()
        end
    end)

    if InspectFrame:IsShown() then
        self:ShowFor("inspect")
    end
end

-- Initialization

function F:Initialize()
    -- Corrupt SavedVariables should not break login
    if type(FusionGearDB) ~= "table" then
        FusionGearDB = {}
    end
    for _, option in ipairs({ "showPanel", "showInspectPanel" }) do
        if FusionGearDB[option] == nil then
            FusionGearDB[option] = true
        end
    end
    if type(FusionGearDB.iconAlpha) ~= "number" or
        FusionGearDB.iconAlpha ~= FusionGearDB.iconAlpha then
        FusionGearDB.iconAlpha = 0.80
    end
    FusionGearDB.iconAlpha = math.max(0.2, math.min(1, FusionGearDB.iconAlpha))

    self.slotLabels = {}
    self.toggleButtons = {}

    -- Blizzard attribute categories are replaced by the FusionGear panel
    if CharacterAttributesFrame then
        CharacterAttributesFrame:Hide()
        CharacterAttributesFrame:HookScript("OnShow", function(frame)
            frame:Hide()
        end)
    end

    self:CreateSlotLabels("Character")
    self:CreateGearSummary()
    self:CreatePanel()
    self:InitTooltips()
    self:CreateToggle("Character", PaperDollFrame)
    self:HookInspect()

    local function ShowCharacter()
        F:ExpandCharacterModel()
        F:PositionGearScore()
        F:ShowFor("player")
    end

    -- Closing the player window must not hide an open Inspect view
    local function RestoreInspectPanel()
        F.panel:Hide()
        if InspectFrame and InspectFrame:IsShown() then
            F:ShowFor("inspect")
        else
            F.ticker:Hide()
        end
    end

    PaperDollFrame:HookScript("OnShow", ShowCharacter)
    PaperDollFrame:HookScript("OnHide", RestoreInspectPanel)
    CharacterFrame:HookScript("OnMouseDown", ShowPlayerView)
    CharacterFrame:HookScript("OnHide", RestoreInspectPanel)

    if OutfitterFrame then
        OutfitterFrame:HookScript("OnShow", function()
            F.panel:Hide()
        end)
        OutfitterFrame:HookScript("OnHide", function()
            -- Also fires when the character window closes
            if F.activeView == "player" and PaperDollFrame:IsVisible() then
                F:ShowFor("player")
            end
        end)
    end

    if PaperDollFrame:IsShown() then
        ShowCharacter()
    end
end

-- Events

local events = CreateFrame("Frame")

-- Stat-only events refresh only the statistics tab
local statEvents = {
    UNIT_AURA = true,
    UNIT_STATS = true,
    UNIT_LEVEL = true,
    UNIT_RESISTANCES = true,
    UNIT_ATTACK = true,
    UNIT_DAMAGE = true,
    UNIT_RANGEDDAMAGE = true,
    UNIT_ATTACK_POWER = true,
    UNIT_RANGED_ATTACK_POWER = true,
    UNIT_ATTACK_SPEED = true,
    COMBAT_RATING_UPDATE = true,
    PLAYER_DAMAGE_DONE_MODS = true,
}

-- Inventory events are batched by the ticker
local inventoryEvents = {
    PLAYER_EQUIPMENT_CHANGED = true,
    UNIT_INVENTORY_CHANGED = true,
    GET_ITEM_INFO_RECEIVED = true,
}

local otherEvents = {
    PLAYER_LOGIN = true,
    ADDON_LOADED = true,
    INSPECT_READY = true,
    PLAYER_TARGET_CHANGED = true,
    PLAYER_ENTERING_WORLD = true,
}

local function RegisterAll(set)
    for event in pairs(set) do
        events:RegisterEvent(event)
    end
end

RegisterAll(statEvents)
RegisterAll(inventoryEvents)
RegisterAll(otherEvents)

-- Only the player and the inspected unit matter
local function IsRelevantUnit(unit)
    return not unit or unit == "player" or unit == F:GetInspectUnit()
end

events:SetScript("OnEvent", function(_, event, arg)
    if event == "PLAYER_LOGIN" then
        F:Initialize()
        return
    end

    if not F.panel then
        return
    end

    if event == "ADDON_LOADED" then
        if arg == "Blizzard_InspectUI" then
            F:HookInspect()
        elseif arg == "GearScoreLite" then
            F:PositionGearScore()
        elseif arg == "AtlasLoot" or arg == "AtlasLootLoader" then
            F:HookTooltips()
        end
        return
    end

    if event == "PLAYER_TARGET_CHANGED" then
        if InspectFrame and InspectFrame:IsShown() then
            F:Refresh()
        end
        return
    end

    -- Ignore readiness for anyone except the current inspect target
    if event == "INSPECT_READY" then
        local unit = F:GetInspectUnit()
        if not unit then
            return
        end
        local guid = UnitGUID and UnitGUID(unit)
        if not guid or (type(arg) == "string" and guid ~= arg) then
            return
        end
        F:SyncInspectGuid(guid)
        F:Refresh()
        return
    end

    if event:sub(1, 5) == "UNIT_" and not IsRelevantUnit(arg) then
        return
    end

    if inventoryEvents[event] then
        F.equipmentDirty = true
        return
    end

    if statEvents[event] then
        if F.panel:IsVisible() and F.currentTab == "stats" then
            F:RefreshStats()
        end
        return
    end

    F:Refresh()
end)

-- Ticker: batched refresh, panel position check and slow fallback refresh
-- Hidden frames get no OnUpdate, so ShowFor wakes it and it sleeps when both windows close
local ticker = CreateFrame("Frame")
F.ticker = ticker
ticker:Hide()

local batchElapsed, anchorElapsed, fallbackElapsed = 0, 0, 0

ticker:SetScript("OnUpdate", function(frame, delta)
    local inspectShown = InspectFrame and InspectFrame:IsShown()
    if not PaperDollFrame:IsShown() and not inspectShown then
        batchElapsed, anchorElapsed, fallbackElapsed = 0, 0, 0
        F.equipmentDirty = false
        frame:Hide()
        return
    end

    if F.equipmentDirty then
        batchElapsed = batchElapsed + delta
        if batchElapsed >= 0.1 then
            batchElapsed = 0
            F.equipmentDirty = false
            F:Refresh()
        end
    end

    anchorElapsed = anchorElapsed + delta
    if anchorElapsed >= 0.5 then
        anchorElapsed = 0
        if F.panel:IsShown() then
            F:SyncPanelPosition(F.panel, CharacterFrame)
        end
        if F.inspectPanel and F.inspectPanel:IsShown() then
            F:SyncPanelPosition(F.inspectPanel, InspectFrame)
        end
    end

    -- Inspect polls faster while remote items are loading
    fallbackElapsed = fallbackElapsed + delta
    if fallbackElapsed >= (inspectShown and 3 or 8) then
        fallbackElapsed = 0
        F:Refresh()
    end
end)

-- Slash commands

SLASH_FUSIONGEAR1 = "/fusiongear"
SLASH_FUSIONGEAR2 = "/fg"

SlashCmdList.FUSIONGEAR = function(message)
    local command, argument = message:lower():match("^(%S+)%s*(.-)$")

    if command == "stats" or command == "sources" then
        F:SetTab(command)
    elseif command == "help" then
        Print("/fg stats, /fg sources, /fg tooltip on|off, /fg icons 20-100")
    elseif command == "icons" then
        local percent = tonumber(argument)
        if percent and percent >= 20 and percent <= 100 then
            FusionGearDB.iconAlpha = percent / 100
            F:RefreshEquipmentOpacity()
        else
            Print("usage /fg icons 20-100 (default 80)")
        end
    elseif command == "tooltip" then
        local settings = FusionGearDB.tooltips
        if argument == "on" then
            settings.enabled = true
        elseif argument == "off" then
            settings.enabled = false
        else
            settings.enabled = not settings.enabled
        end
        Print("tooltips " .. (settings.enabled and "On" or "Off"))
    else
        F:TogglePanel()
    end
end