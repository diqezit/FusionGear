-- Player stats panel using Blizzard PaperDoll calculations
-- Never invent custom combat rating math
-- Copy native values and color changes including aura penalties
local _, F = ...

-- Short labels are shared with tooltip formatting module
local names = F.StatNames

-- Two columns of native Wrath stat categories
-- Each row stores display label and Blizzard helper suffix
-- Optional third value is Stat index or combat rating constant
-- Optional fourth value names the part Blizzard keeps in the tooltip only
-- percent appends rating bonus, rating appends combat rating, armorpen appends armor penetration
-- RawRating reads GetCombatRating directly because native SetRating gives empty text for it
-- Row order controls appearance in player side panel
local groups = {
    {
        {
            title = "ATTRIBUTES",
            rows = {
                { names.STR, "Stat", 1 },
                { names.AGI, "Stat", 2 },
                { names.STA, "Stat", 3 },
                { names.INT, "Stat", 4 },
                { names.SPI, "Stat", 5 },
            },
        },
        {
            title = "MELEE",
            rows = {
                { "Damage", "Damage" },
                { "Speed", "AttackSpeed" },
                { "Attack Power", "AttackPower" },
                { names.TOHIT, "Rating", "CR_HIT_MELEE", "percent" },
                { names.CRIT, "MeleeCritChance", "CR_CRIT_MELEE", "rating" },
                { names.EXPERTISE, "Expertise", "CR_EXPERTISE", "rating" },
            },
        },
        {
            title = "RANGED",
            rows = {
                { "Damage", "RangedDamage" },
                { "Speed", "RangedAttackSpeed" },
                { "Attack Power", "RangedAttackPower" },
                { names.TOHIT, "Rating", "CR_HIT_RANGED", "percent" },
                { names.CRIT, "RangedCritChance", "CR_CRIT_RANGED", "rating" },
                { names.HASTE, "RawRating", "CR_HASTE_RANGED", "percent" },
            },
        },
    },
    {
        {
            title = "SPELLS",
            rows = {
                { "Spell Power", "SpellBonusDamage" },
                { "Healing", "SpellBonusHealing" },
                { names.TOHIT, "Rating", "CR_HIT_SPELL", "percent" },
                { names.CRIT, "SpellCritChance", "CR_CRIT_SPELL", "rating" },
                { names.HASTE, "SpellHaste", "CR_HASTE_SPELL", "percent" },
                { "Mana / 5 sec", "ManaRegen" },
            },
        },
        {
            title = "DEFENSE",
            rows = {
                { "Armor", "Armor" },
                { "Defense", "Defense" },
                { names.DODGE, "Dodge", "CR_DODGE", "rating" },
                { names.PARRY, "Parry", "CR_PARRY", "rating" },
                { "Block", "Block", "CR_BLOCK", "rating" },
                { "Resilience", "Resilience" },
            },
        },
        {
            title = "SECONDARY",
            rows = {
                { "Armor Pen.", "RawRating", "CR_ARMOR_PENETRATION", "armorpen" },
                { "Spell Pen.", "SpellPenetration" },
                { "Melee Haste", "RawRating", "CR_HASTE_MELEE", "percent" },
                { "Defense Rating", "Rating", "CR_DEFENSE_SKILL" },
            },
        },
    },
}

-- Build the part Blizzard keeps in the tooltip for each extra type
-- Every row uses the same suffix format so values stay consistent
local extraSuffix = {
    percent = function(id)
        return format(" (%.2f%%)", GetCombatRatingBonus(id))
    end,
    rating = function(id)
        return " (" .. GetCombatRating(id) .. ")"
    end,
    armorpen = function()
        return format(" (%.2f%%)", GetArmorPenetration())
    end,
}

-- Blizzard helpers expect named Label and StatText children
-- Build invisible frame with exact names they can access
-- Proxy is calculation target and never appears on screen
local function CreateStatProxy()
    local name = "FusionGearStatProxy"
    local frame = CreateFrame("Frame", name, F.hiddenStatParent)
    frame:SetSize(1, 1)
    frame:CreateFontString(name .. "Label", "OVERLAY", "GameFontNormalSmall")
    frame.value = frame:CreateFontString(name .. "StatText", "OVERLAY", "GameFontHighlightSmall")
    return frame
end

-- Call original PaperDoll function to compute stat value
-- Clear old tooltip and RGB values before every calculation
-- Native functions may write color into text or FontString
local function UpdateProxy(proxy, row)
    local id = row.arg
    local value = proxy.value

    proxy.tooltip = nil
    proxy.tooltip2 = nil
    value:SetText("")
    value:SetTextColor(1, 1, 1)
    -- Native SetRating gives empty text for haste and armor pen. indexes, read the rating directly
    if row.method == "RawRating" then
        value:SetText(id and GetCombatRating(id) or "")
    -- Blizzard helpers differ in number of required arguments
    -- Pass stat or rating ID only to functions that need one
    elseif type(row.func) == "function" then
        if row.method == "Stat" or row.method == "Rating" then
            if id then
                row.func(proxy, id)
            else
                value:SetText("0")
            end
        else
            row.func(proxy)
        end
    end

    local text = value:GetText() or ""
    -- Append the part Blizzard shows in the tooltip only so no hover is needed
    -- Missing rating constant keeps the native value without extra
    local suffix = row.extra and extraSuffix[row.extra]
    if suffix and id then
        text = text .. suffix(id)
    end
    return text
end

-- Draw category caption and divider once at frame creation
local function CreateGroupHeading(frame, title, left, top)
    local heading = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    heading:SetPoint("TOPLEFT", frame, "TOPLEFT", left + 3, -top)
    heading:SetText(title)

    local separator = frame:CreateTexture(nil, "ARTWORK")
    separator:SetTexture("Interface\\Buttons\\WHITE8X8")
    separator:SetVertexColor(0.48, 0.48, 0.48, 0.65)
    separator:SetSize(75, 1)
    separator:SetPoint("LEFT", heading, "RIGHT", 6, -1)
end

-- Create visible label and value for one statistic
-- Resolve function and rating ID once rather than each refresh
local function CreateStatRow(frame, entry, left, top)
    -- Label and value widths leave room for rating plus percent in one value
    -- Both anchor to the row center line so rows need no frame of their own
    local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("LEFT", frame, "TOPLEFT", left + 6, -top - 6)
    label:SetWidth(88)
    label:SetJustifyH("LEFT")
    label:SetText(entry[1])

    local value = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    value:SetPoint("RIGHT", frame, "TOPLEFT", left + 177, -top - 6)
    value:SetWidth(83)
    value:SetJustifyH("RIGHT")

    local arg = entry[3]
    -- Convert CR constant name to numeric ID during setup
    if type(arg) == "string" then
        arg = _G[arg]
    end

    return {
        method = entry[2],
        func = _G["PaperDollFrame_Set" .. entry[2]],
        arg = arg,
        extra = entry[4],
        value = value,
    }
end

-- Draw subtle divider between values in same category
local function CreateRowSeparator(frame, left, top)
    local separator = frame:CreateTexture(nil, "BACKGROUND")
    separator:SetTexture("Interface\\Buttons\\WHITE8X8")
    separator:SetVertexColor(0.22, 0.22, 0.22, 0.30)
    separator:SetSize(168, 1)
    separator:SetPoint("TOPLEFT", frame, "TOPLEFT", left + 5, -top - 14)
end

-- Create heading then stack all rows underneath
-- Return vertical offset for next category
local function CreateStatGroup(frame, group, left, top)
    CreateGroupHeading(frame, group.title, left, top)
    top = top + 18

    for index, entry in ipairs(group.rows) do
        frame.rows[#frame.rows + 1] = CreateStatRow(frame, entry, left, top)

        if index < #group.rows then
            CreateRowSeparator(frame, left, top)
        end
        top = top + 16
    end

    return top + 7
end

-- Build two stat columns once when player panel is created
-- Only text contents get updated during play
function F:CreateStats(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 11, -69)
    frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -11, 10)
    frame.rows = {}

    -- Hide proxy parent so calculation FontStrings never render
    self.hiddenStatParent = CreateFrame("Frame", nil, UIParent)
    self.hiddenStatParent:Hide()
    -- Attach hidden Blizzard proxy used to calculate every value
    self.statProxy = CreateStatProxy()

    for column, columnGroups in ipairs(groups) do
        local left = (column - 1) * 187
        local top = 0

        for _, group in ipairs(columnGroups) do
            top = CreateStatGroup(frame, group, left, top)
        end
    end

    self.statsFrame = frame
end

-- Recompute visible stat rows with protected native calls
-- Copy output text and RGB without replacing Blizzard functions
-- Invisible panels do not need stat refresh work
function F:RefreshStats()
    if not self.statsFrame or not self.statsFrame:IsShown() then
        return
    end

    local proxy = self.statProxy
    for _, row in ipairs(self.statsFrame.rows) do
        -- One broken native helper should not blank entire panel
        -- Inline color tags stay in text while RGB uses native result
        local ok, display = pcall(UpdateProxy, proxy, row)
        row.value:SetText(ok and display or "")

        local red, green, blue = 1, 1, 1
        if ok then
            red, green, blue = proxy.value:GetTextColor()
        end
        row.value:SetTextColor(red, green, blue)
    end
end
