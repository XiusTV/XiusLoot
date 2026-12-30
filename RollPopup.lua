--[[
    Xius Loot — Raid Roll Popup Prompt
    Event-driven listener for raid roll announcements (e.g. "You have 30 seconds to roll on [Item] - /roll for MS or /roll 99 for OS").
    - Registers CHAT_MSG_RAID* / CHAT_MSG_PARTY* ONLY while in a group/raid and enabled.
    - Queues back-to-back rolls and drives the countdown bar via C_Timer.NewTicker ONLY while shown.
    - Movable, XiusCore-themed (Modern/Classic live sync), combat-safe, and persists position in XiusLootDB.positions.gargulRollPopup.
]]

local _, ns = ...

local type = type
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local floor = math.floor
local max = math.max
local min = math.min
local format = string.format
local lower = string.lower
local match = string.match
local find = string.find
local insert = table.insert
local remove = table.remove

local CreateFrame = CreateFrame
local UIParent = UIParent
local GameTooltip = GameTooltip
local GetTime = GetTime
local IsInRaid = IsInRaid
local IsInGroup = IsInGroup
local IsShiftKeyDown = IsShiftKeyDown
local IsControlKeyDown = IsControlKeyDown
local C_Timer = C_Timer

local RP = {}
ns.RollPopup = RP

local POS_KEY = "gargulRollPopup"
local CHAT_EVENTS = {
    "CHAT_MSG_RAID_WARNING",
    "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_PARTY",
    "CHAT_MSG_PARTY_LEADER",
}

local rosterFrame = CreateFrame("Frame")
local chatFrame = CreateFrame("Frame")
local chatEventsActive = false
local popupFrame = nil
local moverRegistered = false
local ticker = nil
local activeRoll = nil
local rollQueue = {}
local recentSeen = {}

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function IsFeatureEnabled()
    if not ns.db or type(ns.db.roll) ~= "table" then
        return false
    end
    if not ns.IsModuleEnabled("rollTracker") then
        return false
    end
    return ns.db.roll.showGargulRollWindow ~= false
end

local function InAnyGroup()
    if IsInRaid and IsInRaid() then
        return true
    end
    if IsInGroup and IsInGroup() then
        return true
    end
    return false
end

local function StopTicker()
    if ticker and ticker.Cancel then
        pcall(ticker.Cancel, ticker)
    end
    ticker = nil
end

local function ApplyTheme(frame, role, opts)
    local lib = ns.SettingsLib()
    if lib and lib.ApplyFrameTheme then
        lib:ApplyFrameTheme(frame, role or "dialog", opts)
        return
    end
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        frame:SetBackdropColor(0.06, 0.06, 0.08, (opts and opts.alpha) or 0.94)
        frame:SetBackdropBorderColor(0.29, 0.29, 0.31, 0.95)
    end
end

local function ApplyBarTheme(bar)
    local lib = ns.SettingsLib()
    if lib and lib.ApplyStatusBarTheme then
        lib:ApplyStatusBarTheme(bar)
        return
    end
    if bar and bar.SetStatusBarTexture then
        bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    end
end

local function SavePos(f)
    if not ns.db or not f or not f.GetPoint or ns.InCombat() then
        return
    end
    ns.db.positions = ns.db.positions or {}
    local ok, pt, _, relPt, x, y = pcall(f.GetPoint, f, 1)
    if ok and type(pt) == "string" then
        ns.db.positions[POS_KEY] = {
            point = pt,
            relPoint = type(relPt) == "string" and relPt or pt,
            x = floor((tonumber(x) or 0) + 0.5),
            y = floor((tonumber(y) or 0) + 0.5),
        }
    end
end

local function RestorePos(f)
    if not f or ns.InCombat() then
        return
    end
    local saved = ns.db and ns.db.positions and ns.db.positions[POS_KEY]
    f:ClearAllPoints()
    if type(saved) == "table" and type(saved.point) == "string" then
        f:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
    end
end

---------------------------------------------------------------------------
-- Roll Announcement Parser
---------------------------------------------------------------------------

function RP.ParseMessage(rawMsg)
    local msg = ns.SafeString(rawMsg, "")
    if msg == "" then
        return nil
    end

    local low = lower(msg)
    local hasGargul = find(low, "gargul", 1, true) ~= nil
    local durStr = match(low, "you have (%d+) seconds? to roll")
    if not durStr and not hasGargul then
        return nil
    end
    if not durStr then
        durStr = match(low, "(%d+) seconds? to roll")
    end
    if not durStr then
        return nil
    end

    local itemLink = match(msg, "(|c%x+|Hitem:.-|h.-|h|r)")
    if not itemLink then
        return nil
    end

    local duration = tonumber(durStr) or 30
    duration = max(5, min(120, duration))

    local msMax = tonumber(match(low, "/roll%s+(%d+)%s+for%s+ms"))
        or tonumber(match(low, "/roll%s+(%d+)%s+for%s+main"))
        or 100
    local osMax = tonumber(match(low, "/roll%s+(%d+)%s+for%s+os"))
        or tonumber(match(low, "/roll%s+(%d+)%s+for%s+off"))
        or 99
    local tmogMax = tonumber(match(low, "/roll%s+(%d+)%s+for%s+tmog"))
        or tonumber(match(low, "/roll%s+(%d+)%s+for%s+transmog"))
        or tonumber(match(low, "/roll%s+(%d+)%s+for%s+os/tmog"))

    return {
        itemLink = itemLink,
        itemID = ns.ExtractItemID(itemLink),
        duration = duration,
        msMax = msMax,
        osMax = osMax,
        tmogMax = tmogMax,
    }
end

---------------------------------------------------------------------------
-- Popup Window UI
---------------------------------------------------------------------------

local function DoRoll(maxVal)
    local randRoll = _G.RandomRoll
    if type(randRoll) == "function" then
        pcall(randRoll, 1, tonumber(maxVal) or 100)
    end
end

local function AdvanceQueue()
    local now = GetTime()
    activeRoll = nil
    while #rollQueue > 0 do
        local nxt = remove(rollQueue, 1)
        if nxt and nxt.expiresAt and nxt.expiresAt > now then
            activeRoll = nxt
            break
        end
    end
    if activeRoll then
        RP.RenderActive()
    else
        StopTicker()
        if popupFrame then
            popupFrame:Hide()
        end
    end
end

local function EnsurePopupFrame()
    if popupFrame then
        return popupFrame
    end

    local tpl = _G.BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "XiusLootRollPopupFrame", UIParent, tpl)
    f:SetSize(316, 118)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(45)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not ns.InCombat() then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        if not ns.InCombat() then
            self:StopMovingOrSizing()
            SavePos(self)
        end
    end)
    ApplyTheme(f, "dialog", { title = "Roll Prompt", alpha = 0.94 })

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
    title:SetText("Roll Prompt")
    title:SetTextColor(1.0, 0.82, 0.0)
    f.title = title

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    closeBtn:SetScript("OnClick", function()
        AdvanceQueue()
    end)

    -- Item icon + clickable/hoverable item link
    local itemBtn = CreateFrame("Button", nil, f)
    itemBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -28)
    itemBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -28)
    itemBtn:SetHeight(32)

    local icon = itemBtn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(30, 30)
    icon:SetPoint("LEFT", itemBtn, "LEFT", 0, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    f.icon = icon

    local itemText = itemBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    itemText:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    itemText:SetPoint("RIGHT", itemBtn, "RIGHT", 0, 0)
    itemText:SetJustifyH("LEFT")
    itemText:SetWordWrap(false)
    f.itemText = itemText

    itemBtn:SetScript("OnEnter", function(self)
        if activeRoll and activeRoll.itemLink and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, activeRoll.itemLink)
            GameTooltip:Show()
        end
    end)
    itemBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    itemBtn:SetScript("OnClick", function()
        if not (activeRoll and activeRoll.itemLink) then
            return
        end
        if IsShiftKeyDown and IsShiftKeyDown() then
            local util = _G.ChatFrameUtil
            if type(util) == "table" and type(util.InsertLink) == "function" then
                pcall(util.InsertLink, activeRoll.itemLink)
            elseif type(_G.ChatEdit_InsertLink) == "function" then
                pcall(_G.ChatEdit_InsertLink, activeRoll.itemLink)
            end
        elseif IsControlKeyDown and IsControlKeyDown() and type(_G.DressUpItemLink) == "function" then
            pcall(_G.DressUpItemLink, activeRoll.itemLink)
        end
    end)

    -- Countdown bar
    local bar = CreateFrame("StatusBar", nil, f)
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -66)
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -66)
    bar:SetHeight(14)
    bar:SetMinMaxValues(0, 30)
    bar:SetValue(30)
    bar:SetStatusBarColor(1.0, 0.82, 0.0, 0.90)
    ApplyBarTheme(bar)
    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    if barBg.SetColorTexture then
        barBg:SetColorTexture(0.10, 0.10, 0.12, 0.85)
    end
    local barText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    barText:SetPoint("CENTER", bar, "CENTER", 0, 0)
    f.bar = bar
    f.barText = barText

    -- Action buttons: MS | OS | [optional TMOG] | Pass
    local msBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    msBtn:SetSize(84, 22)
    msBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 10)
    msBtn:SetText("MS")
    msBtn:SetScript("OnClick", function()
        if activeRoll then
            DoRoll(activeRoll.msMax or 100)
        end
        AdvanceQueue()
    end)
    f.msBtn = msBtn

    local osBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    osBtn:SetSize(84, 22)
    osBtn:SetPoint("LEFT", msBtn, "RIGHT", 6, 0)
    osBtn:SetText("OS (99)")
    osBtn:SetScript("OnClick", function()
        if activeRoll then
            DoRoll(activeRoll.osMax or 99)
        end
        AdvanceQueue()
    end)
    f.osBtn = osBtn

    local tmogBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    tmogBtn:SetSize(64, 22)
    tmogBtn:SetPoint("LEFT", osBtn, "RIGHT", 6, 0)
    tmogBtn:SetText("TMOG")
    tmogBtn:SetScript("OnClick", function()
        if activeRoll and activeRoll.tmogMax then
            DoRoll(activeRoll.tmogMax)
        end
        AdvanceQueue()
    end)
    tmogBtn:Hide()
    f.tmogBtn = tmogBtn

    local passBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    passBtn:SetSize(64, 22)
    passBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 10)
    passBtn:SetText("Pass")
    passBtn:SetScript("OnClick", function()
        AdvanceQueue()
    end)
    f.passBtn = passBtn

    RestorePos(f)
    f:Hide()
    popupFrame = f

    if not moverRegistered then
        moverRegistered = true
        local lib = ns.SettingsLib()
        if lib and lib.RegisterMover then
            lib:RegisterMover("XiusLoot_RollPopup", f, "Raid Roll Prompt", function(unlocked)
                if unlocked then
                    f:Show()
                elseif not activeRoll then
                    f:Hide()
                end
            end, function()
                RP.ResetPosition()
            end, function()
                SavePos(f)
            end)
        end
        if lib and lib.RegisterThemeCallback then
            lib:RegisterThemeCallback("XiusLootRollPopup", function()
                if popupFrame then
                    ApplyTheme(popupFrame, "dialog", { title = "Roll Prompt", alpha = 0.94 })
                    ApplyBarTheme(popupFrame.bar)
                end
            end)
        end
    end

    return f
end

local function StartTicker()
    if ticker then
        return
    end
    if C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(0.1, function()
            if not activeRoll or not popupFrame or not popupFrame:IsShown() then
                StopTicker()
                return
            end
            local rem = activeRoll.expiresAt - GetTime()
            if rem <= 0 then
                AdvanceQueue()
                return
            end
            popupFrame.bar:SetValue(rem)
            popupFrame.barText:SetText(format("%.1fs", rem))
            if rem <= 5 then
                popupFrame.bar:SetStatusBarColor(0.95, 0.25, 0.20, 0.92)
            else
                popupFrame.bar:SetStatusBarColor(1.0, 0.82, 0.0, 0.90)
            end
        end)
    end
end

function RP.RenderActive()
    if not activeRoll then
        return
    end
    local f = EnsurePopupFrame()
    local _, _, _, _, _, _, _, _, _, iconTex = ns.GetItemInfoSafe(activeRoll.itemLink)
    f.icon:SetTexture(iconTex or "Interface\\Icons\\INV_Misc_QuestionMark")
    f.itemText:SetText(activeRoll.itemLink)

    local qCount = #rollQueue
    if qCount > 0 then
        f.title:SetText(format("Roll Prompt (+%d queued)", qCount))
    else
        f.title:SetText("Roll Prompt")
    end

    local msLabel = (activeRoll.msMax and activeRoll.msMax ~= 100) and format("MS (%d)", activeRoll.msMax) or "MS (100)"
    local osLabel = format("OS (%d)", activeRoll.osMax or 99)
    f.msBtn:SetText(msLabel)
    f.osBtn:SetText(osLabel)

    if activeRoll.tmogMax and activeRoll.tmogMax ~= activeRoll.osMax then
        f.msBtn:SetWidth(70)
        f.osBtn:SetWidth(70)
        f.tmogBtn:SetText(format("TMOG (%d)", activeRoll.tmogMax))
        f.tmogBtn:SetWidth(76)
        f.tmogBtn:Show()
        f.passBtn:SetWidth(58)
    else
        f.msBtn:SetWidth(94)
        f.osBtn:SetWidth(94)
        f.tmogBtn:Hide()
        f.passBtn:SetWidth(74)
    end

    local rem = max(0, activeRoll.expiresAt - GetTime())
    f.bar:SetMinMaxValues(0, activeRoll.duration)
    f.bar:SetValue(rem)
    f.barText:SetText(format("%.1fs", rem))
    f.bar:SetStatusBarColor(1.0, 0.82, 0.0, 0.90)

    f:Show()
    StartTicker()
end

function RP.EnqueueRoll(parsed)
    if type(parsed) ~= "table" or not parsed.itemLink then
        return
    end
    local now = GetTime()
    local dedupKey = tostring(parsed.itemID or parsed.itemLink)
    if recentSeen[dedupKey] and (now - recentSeen[dedupKey]) < 2.0 then
        return
    end
    recentSeen[dedupKey] = now

    parsed.expiresAt = now + (parsed.duration or 30)
    if not activeRoll then
        activeRoll = parsed
        RP.RenderActive()
    else
        insert(rollQueue, parsed)
        if popupFrame and popupFrame:IsShown() then
            popupFrame.title:SetText(format("Roll Prompt (+%d queued)", #rollQueue))
        end
    end
end

function RP.TestPrompt(itemLink)
    local sample = itemLink
    if not sample or sample == "" then
        sample = "|cff0070dd|Hitem:1973::::::::60:::::::::|h[Orb of Deception]|h|r"
    end
    local parsed = RP.ParseMessage("Gargul : You have 30 seconds to roll on " .. sample .. " - /roll for MS or /roll 99 for OS")
    if parsed then
        RP.EnqueueRoll(parsed)
    end
end

function RP.ResetPosition()
    if ns.db and ns.db.positions then
        ns.db.positions[POS_KEY] = nil
    end
    if popupFrame then
        RestorePos(popupFrame)
    end
end

---------------------------------------------------------------------------
-- Idle-Safe Event Management
---------------------------------------------------------------------------

local function SyncChatEvents()
    local wantChat = IsFeatureEnabled() and InAnyGroup()
    if wantChat and not chatEventsActive then
        chatEventsActive = true
        for i = 1, #CHAT_EVENTS do
            chatFrame:RegisterEvent(CHAT_EVENTS[i])
        end
    elseif (not wantChat) and chatEventsActive then
        chatEventsActive = false
        chatFrame:UnregisterAllEvents()
    end
end

chatFrame:SetScript("OnEvent", function(_, _, msg)
    if not IsFeatureEnabled() then
        return
    end
    local parsed = RP.ParseMessage(msg)
    if parsed then
        RP.EnqueueRoll(parsed)
    end
end)

rosterFrame:SetScript("OnEvent", function()
    SyncChatEvents()
end)

function RP.ApplyState()
    if IsFeatureEnabled() then
        rosterFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
        rosterFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
        SyncChatEvents()
    else
        rosterFrame:UnregisterAllEvents()
        chatFrame:UnregisterAllEvents()
        chatEventsActive = false
        StopTicker()
        activeRoll = nil
        rollQueue = {}
        if popupFrame then
            popupFrame:Hide()
        end
    end
end
