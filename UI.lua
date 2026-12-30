--[[
    Xius Loot  -  Themed UI
    Roll Countdown Window, Trade Timers Bar Frame, and Import/Export Dialog.
    Integrates with XiusCore's live Blizzard Modern / Blizzard Classic theme system
    and Mover framework, with a clean standalone fallback when XiusCore is absent.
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
local insert = table.insert

local CreateFrame = CreateFrame
local UIParent = UIParent
local GameTooltip = GameTooltip

local UI = {}
ns.UI = UI

local rollFrame = nil
local tradeFrame = nil
local dialogFrame = nil
local moversRegistered = false

---------------------------------------------------------------------------
-- Theme & Mover Helpers (XiusCore + Standalone Fallback)
---------------------------------------------------------------------------

local function BackdropTemplate()
    if _G.BackdropTemplateMixin then
        return "BackdropTemplate"
    end
    return nil
end

local function ApplyTheme(frame, role, opts)
    if not frame then
        return
    end
    local lib = ns.SettingsLib()
    if lib and lib.ApplyFrameTheme then
        lib:ApplyFrameTheme(frame, role or "dialog", opts)
        return
    end
    -- Standalone fallback (Blizzard Modern dark-slate style)
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false,
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        frame:SetBackdropColor(0.06, 0.06, 0.08, (opts and opts.alpha) or 0.85)
        frame:SetBackdropBorderColor(0.29, 0.29, 0.31, 0.95)
    end
end

local function ApplyBarTheme(bar)
    if not bar then
        return
    end
    local lib = ns.SettingsLib()
    if lib and lib.ApplyStatusBarTheme then
        lib:ApplyStatusBarTheme(bar)
        return
    end
    if bar.SetStatusBarTexture then
        bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    end
end

local function ApplyDivider(tex)
    if not tex then
        return
    end
    local lib = ns.SettingsLib()
    if lib and lib.ApplyDividerTheme then
        lib:ApplyDividerTheme(tex)
        return
    end
    if tex.SetColorTexture then
        tex:SetColorTexture(0.29, 0.29, 0.31, 0.60)
    end
    tex:SetHeight(1)
end

local function SavePos(key, frame)
    if not ns.db or not frame or not frame.GetPoint then
        return
    end
    ns.db.positions = ns.db.positions or {}
    local ok, pt, _, relPt, x, y = pcall(frame.GetPoint, frame, 1)
    if ok and type(pt) == "string" then
        ns.db.positions[key] = {
            point = pt,
            relPoint = type(relPt) == "string" and relPt or pt,
            x = floor((tonumber(x) or 0) + 0.5),
            y = floor((tonumber(y) or 0) + 0.5),
        }
    end
end

local function RestorePos(key, frame, defPoint, defX, defY)
    if not frame or ns.InCombat() then
        return
    end
    local saved = ns.db and ns.db.positions and ns.db.positions[key]
    frame:ClearAllPoints()
    if type(saved) == "table" and type(saved.point) == "string" then
        frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint(defPoint or "CENTER", UIParent, defPoint or "CENTER", defX or 0, defY or 0)
    end
end

local function MakeButton(parent, text, width, height, onClick)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width or 72, height or 22)
    btn:SetText(text or "")
    btn:SetScript("OnClick", onClick)
    return btn
end

---------------------------------------------------------------------------
-- Roll Countdown Window
---------------------------------------------------------------------------

local FLAG_COLORS = {
    SR = { 1.00, 0.82, 0.00 },
    MS = { 0.30, 0.90, 0.45 },
    OS = { 0.45, 0.78, 1.00 },
    OOR = { 0.65, 0.65, 0.65 },
    DUP = { 1.00, 0.35, 0.35 },
}

local MAX_ROLL_ROWS = 8

local function EnsureRollWindow()
    if rollFrame then
        return rollFrame
    end
    local f = CreateFrame("Frame", "XiusLootRollFrame", UIParent, BackdropTemplate())
    f:SetSize(320, 292)
    f:SetFrameStrata("DIALOG")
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
            SavePos("rollWindow", self)
        end
    end)
    ApplyTheme(f, "dialog", { title = "Xius Loot  -  Roll" })

    -- Header
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    title:SetText("Xius Loot  -  Roll")
    title:SetTextColor(1.0, 0.82, 0.0)
    f.title = title

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
    closeBtn:SetScript("OnClick", function()
        f:Hide()
    end)

    -- Item Row
    local iconBtn = CreateFrame("Button", nil, f)
    iconBtn:SetSize(32, 32)
    iconBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -34)
    local iconTex = iconBtn:CreateTexture(nil, "ARTWORK")
    iconTex:SetAllPoints()
    iconTex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    iconBtn.tex = iconTex
    iconBtn:SetScript("OnEnter", function(self)
        local sess = ns.RollTracker and ns.RollTracker.session
        if sess and sess.itemLink and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, sess.itemLink)
            GameTooltip:Show()
        end
    end)
    iconBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    f.iconBtn = iconBtn

    local itemText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    itemText:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 8, -2)
    itemText:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    itemText:SetJustifyH("LEFT")
    itemText:SetWordWrap(false)
    itemText:SetText("No active roll")
    f.itemText = itemText

    -- Countdown bar
    local bar = CreateFrame("StatusBar", nil, f)
    bar:SetSize(252, 12)
    bar:SetPoint("TOPLEFT", itemText, "BOTTOMLEFT", 0, -4)
    bar:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    bar:SetStatusBarColor(1.0, 0.82, 0.0, 0.90)
    ApplyBarTheme(bar)
    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    if barBg.SetColorTexture then
        barBg:SetColorTexture(0.12, 0.12, 0.15, 0.85)
    end
    local barText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    barText:SetPoint("CENTER", bar, "CENTER", 0, 0)
    barText:SetText("Idle")
    f.bar = bar
    f.barText = barText

    -- Compact SR & Prio 1-line callouts
    local srLine = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    srLine:SetPoint("TOPLEFT", iconBtn, "BOTTOMLEFT", 0, -6)
    srLine:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    srLine:SetJustifyH("LEFT")
    srLine:SetWordWrap(false)
    srLine:SetTextColor(1.0, 0.82, 0.0)
    f.srLine = srLine

    local prioLine = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    prioLine:SetPoint("TOPLEFT", srLine, "BOTTOMLEFT", 0, -2)
    prioLine:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    prioLine:SetJustifyH("LEFT")
    prioLine:SetWordWrap(false)
    prioLine:SetTextColor(0.55, 0.85, 1.0)
    f.prioLine = prioLine

    local div = f:CreateTexture(nil, "ARTWORK")
    div:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -98)
    div:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -98)
    ApplyDivider(div)

    -- Roll rows (16px tight rows, 4px gap)
    f.rows = {}
    for i = 1, MAX_ROLL_ROWS do
        local row = CreateFrame("Button", nil, f)
        row:SetHeight(16)
        row:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -104 - ((i - 1) * 18))
        row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -104 - ((i - 1) * 18))

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        if bg.SetColorTexture then
            bg:SetColorTexture(1.0, 0.82, 0.0, 0.16)
        end
        bg:Hide()
        row.selBg = bg

        local flagFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        flagFS:SetPoint("LEFT", row, "LEFT", 2, 0)
        flagFS:SetWidth(34)
        flagFS:SetJustifyH("LEFT")
        row.flagFS = flagFS

        local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameFS:SetPoint("LEFT", flagFS, "RIGHT", 4, 0)
        nameFS:SetWidth(150)
        nameFS:SetJustifyH("LEFT")
        nameFS:SetWordWrap(false)
        row.nameFS = nameFS

        local valFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        valFS:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        valFS:SetJustifyH("RIGHT")
        row.valFS = valFS

        row:SetScript("OnClick", function(self)
            if not ns.IsLeaderMode() then
                return
            end
            local sess = ns.RollTracker and ns.RollTracker.session
            if sess and self.playerName then
                sess.selectedPlayer = self.playerName
                UI.RefreshRollWindow()
            end
        end)

        row:Hide()
        f.rows[i] = row
    end

    -- Leader action controls (Row 1 + Row 2)
    local leaderBox = CreateFrame("Frame", nil, f)
    leaderBox:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 12)
    leaderBox:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 12)
    leaderBox:SetHeight(48)
    f.leaderControls = leaderBox

    local awardBtn = MakeButton(leaderBox, "Award", 74, 22, function()
        if ns.RollTracker then
            ns.RollTracker.AwardRoll()
        end
    end)
    awardBtn:SetPoint("TOPLEFT", leaderBox, "TOPLEFT", 0, 0)

    local rerollBtn = MakeButton(leaderBox, "Reroll", 66, 22, function()
        if ns.RollTracker then
            ns.RollTracker.Reroll()
        end
    end)
    rerollBtn:SetPoint("LEFT", awardBtn, "RIGHT", 4, 0)

    local extBtn = MakeButton(leaderBox, "+5s", 46, 22, function()
        if ns.RollTracker then
            ns.RollTracker.ExtendRoll(5)
        end
    end)
    extBtn:SetPoint("LEFT", rerollBtn, "RIGHT", 4, 0)

    local cancelBtn = MakeButton(leaderBox, "Cancel", 66, 22, function()
        if ns.RollTracker then
            ns.RollTracker.CancelRoll()
        end
    end)
    cancelBtn:SetPoint("TOPRIGHT", leaderBox, "TOPRIGHT", 0, 0)

    local announceBtn = MakeButton(leaderBox, "Announce", 92, 22, function()
        if ns.RollTracker then
            ns.RollTracker.AnnounceCurrent()
        end
    end)
    announceBtn:SetPoint("BOTTOMLEFT", leaderBox, "BOTTOMLEFT", 0, 0)

    local addP1Btn = MakeButton(leaderBox, "+1", 44, 22, function()
        if ns.RollTracker then
            ns.RollTracker.AdjustSelectedPlusOne(1)
        end
    end)
    addP1Btn:SetPoint("LEFT", announceBtn, "RIGHT", 4, 0)

    local subP1Btn = MakeButton(leaderBox, "-1", 44, 22, function()
        if ns.RollTracker then
            ns.RollTracker.AdjustSelectedPlusOne(-1)
        end
    end)
    subP1Btn:SetPoint("LEFT", addP1Btn, "RIGHT", 4, 0)

    -- Raider action controls (compact MS / OS / Pass row)
    local raiderBox = CreateFrame("Frame", nil, f)
    raiderBox:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 12)
    raiderBox:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 12)
    raiderBox:SetHeight(22)
    f.raiderControls = raiderBox

    local rollMSBtn = MakeButton(raiderBox, "Roll (MS)", 92, 22, function()
        if ns.RollTracker then
            ns.RollTracker.DoRaiderRoll(false)
        end
    end)
    rollMSBtn:SetPoint("LEFT", raiderBox, "LEFT", 0, 0)

    local rollOSBtn = MakeButton(raiderBox, "Roll (OS)", 92, 22, function()
        if ns.RollTracker then
            ns.RollTracker.DoRaiderRoll(true)
        end
    end)
    rollOSBtn:SetPoint("LEFT", rollMSBtn, "RIGHT", 6, 0)

    local passBtn = MakeButton(raiderBox, "Pass", 76, 22, function()
        if ns.RollTracker then
            ns.RollTracker.RaiderPass()
        end
    end)
    passBtn:SetPoint("RIGHT", raiderBox, "RIGHT", 0, 0)

    RestorePos("rollWindow", f, "CENTER", 0, 120)
    f:Hide()
    rollFrame = f
    UI.ApplyUIMode()
    return f
end

function UI.RefreshRollWindow()
    local f = rollFrame
    if not f then
        return
    end
    local sess = ns.RollTracker and ns.RollTracker.session
    if not sess then
        f.itemText:SetText("No active roll")
        f.iconBtn.tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        f.bar:SetMinMaxValues(0, 1)
        f.bar:SetValue(0)
        f.barText:SetText("Idle")
        f.srLine:SetText("")
        f.prioLine:SetText("")
        for i = 1, MAX_ROLL_ROWS do
            f.rows[i]:Hide()
        end
        return
    end

    f.iconBtn.tex:SetTexture(sess.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    f.itemText:SetText(sess.itemLink or sess.itemName or "Item")

    local dur = max(1, sess.duration or 20)
    local rem = max(0, sess.remaining or 0)
    f.bar:SetMinMaxValues(0, dur)
    f.bar:SetValue(rem)
    if sess.active then
        f.barText:SetText(format("%ds remaining", rem))
    else
        f.barText:SetText("Finished")
    end

    if sess.srCallout and sess.srCallout ~= "" then
        f.srLine:SetText("SR: " .. sess.srCallout)
    else
        f.srLine:SetText("")
    end

    if sess.prioNote and sess.prioNote ~= "" then
        f.prioLine:SetText("Prio: " .. sess.prioNote)
    else
        f.prioLine:SetText("")
    end

    local rolls = sess.rolls or {}
    for i = 1, MAX_ROLL_ROWS do
        local row = f.rows[i]
        local entry = rolls[i]
        if entry then
            row.playerName = entry.player
            local col = FLAG_COLORS[entry.flag] or FLAG_COLORS.OOR
            row.flagFS:SetText("[" .. tostring(entry.flag) .. "]")
            row.flagFS:SetTextColor(col[1], col[2], col[3])

            local pLabel = entry.player
            if (entry.plusOne or 0) > 0 then
                pLabel = pLabel .. " (+" .. tostring(entry.plusOne) .. ")"
            end
            row.nameFS:SetText(pLabel)

            local valLabel = tostring(entry.roll)
            if (entry.bonus or 0) > 0 then
                valLabel = format("%d (+%d)", entry.roll, entry.bonus)
            end
            row.valFS:SetText(valLabel)

            if ns.IsLeaderMode() and sess.selectedPlayer and ns.NormName(sess.selectedPlayer) == ns.NormName(entry.player) then
                row.selBg:Show()
            else
                row.selBg:Hide()
            end
            row:Show()
        else
            row.playerName = nil
            row:Hide()
        end
    end
end

function UI.ShowRollWindow()
    local f = EnsureRollWindow()
    UI.RefreshRollWindow()
    f:Show()
end

function UI.HideRollWindow()
    if rollFrame then
        rollFrame:Hide()
    end
end

function UI.ToggleRollWindow()
    local f = EnsureRollWindow()
    if f:IsShown() then
        f:Hide()
    else
        UI.RefreshRollWindow()
        f:Show()
    end
end

---------------------------------------------------------------------------
-- Trade Timers Bar Window
---------------------------------------------------------------------------

local MAX_TIMER_BARS = 8
local HINT_GOLD_R, HINT_GOLD_G, HINT_GOLD_B = 1, 0.82, 0
local HINT_MUTED_R, HINT_MUTED_G, HINT_MUTED_B = 0.8, 0.8, 0.8
local tradeTimerLinks = {}
local tradeTimerItems = {}

local function HideTradeTimersTooltip()
    if GameTooltip then
        GameTooltip:Hide()
    end
end

local function TradeTimersCanMove()
    local locked = ns.db and ns.db.tradeTimers and ns.db.tradeTimers.locked
    local core = ns.Core and ns.Core() or nil
    local unlocked = core and core.FramesUnlocked and core:FramesUnlocked()
    return (not locked) or unlocked
end

local function StartTradeTimersMove(frame)
    if frame and not ns.InCombat() and TradeTimersCanMove() then
        frame:StartMoving()
    end
end

local function StopTradeTimersMove(frame)
    if frame and not ns.InCombat() then
        frame:StopMovingOrSizing()
        SavePos("tradeTimers", frame)
    end
end

-- Rebuild from the item link every show so hint lines never stack if the
-- tooltip is refreshed while the cursor stays on a timer bar.
local function ShowTradeTimerItemTooltip(owner, itemLink)
    if not (owner and itemLink and GameTooltip) then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    pcall(GameTooltip.SetHyperlink, GameTooltip, itemLink)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Trade Timer Actions", HINT_GOLD_R, HINT_GOLD_G, HINT_GOLD_B)
    if ns.RollTracker and ns.IsModuleEnabled and ns.IsModuleEnabled("rollTracker") then
        GameTooltip:AddDoubleLine("Left-Click", "Start roll", 1, 1, 1, HINT_MUTED_R, HINT_MUTED_G, HINT_MUTED_B)
    else
        GameTooltip:AddDoubleLine("Left-Click", "Roll Tracker disabled", 1, 1, 1, HINT_MUTED_R, HINT_MUTED_G, HINT_MUTED_B)
    end
    GameTooltip:AddDoubleLine("Right-Click", "Hide", 1, 1, 1, 0.8, 0.8, 0.8)
    GameTooltip:Show()
end

local function ShowTradeTimersHeaderTooltip(owner)
    if not (owner and GameTooltip) then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine("Trade Timers", HINT_GOLD_R, HINT_GOLD_G, HINT_GOLD_B)
    GameTooltip:AddLine("BoP items with remaining trade time.", HINT_MUTED_R, HINT_MUTED_G, HINT_MUTED_B)
    GameTooltip:AddLine(" ")
    if TradeTimersCanMove() then
        GameTooltip:AddDoubleLine("Left-Drag", "Move window", 1, 1, 1, HINT_MUTED_R, HINT_MUTED_G, HINT_MUTED_B)
    else
        GameTooltip:AddDoubleLine("Left-Drag", "Locked", 1, 1, 1, HINT_MUTED_R, HINT_MUTED_G, HINT_MUTED_B)
    end
    GameTooltip:AddDoubleLine("/xloot", "Lock, bars, warning", 1, 1, 1, HINT_MUTED_R, HINT_MUTED_G, HINT_MUTED_B)
    GameTooltip:AddDoubleLine("/xloot timers", "Hide or show window", 1, 1, 1, HINT_MUTED_R, HINT_MUTED_G, HINT_MUTED_B)
    GameTooltip:Show()
end

local function EnsureTradeTimersFrame()
    if tradeFrame then
        return tradeFrame
    end
    local f = CreateFrame("Frame", "XiusLootTradeTimersFrame", UIParent, BackdropTemplate())
    f:SetSize(244, 40)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        StartTradeTimersMove(self)
    end)
    f:SetScript("OnDragStop", function(self)
        StopTradeTimersMove(self)
    end)
    ApplyTheme(f, "compact", { title = "Trade Timers" })

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -8)
    title:SetText("Trade Timers (Click to Roll)")
    title:SetTextColor(1.0, 0.82, 0.0)
    f.title = title

    local headerBtn = CreateFrame("Button", nil, f)
    headerBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    headerBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    headerBtn:SetHeight(22)
    headerBtn:RegisterForDrag("LeftButton")
    headerBtn:SetScript("OnDragStart", function()
        StartTradeTimersMove(f)
    end)
    headerBtn:SetScript("OnDragStop", function()
        StopTradeTimersMove(f)
    end)
    headerBtn:SetScript("OnEnter", function(self)
        ShowTradeTimersHeaderTooltip(self)
    end)
    headerBtn:SetScript("OnLeave", HideTradeTimersTooltip)
    f.headerBtn = headerBtn

    f.bars = {}
    for i = 1, MAX_TIMER_BARS do
        local bar = CreateFrame("StatusBar", nil, f)
        bar:SetSize(224, 16)
        bar:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -24 - ((i - 1) * 20))
        bar:SetMinMaxValues(0, 7200)
        bar:SetValue(7200)
        ApplyBarTheme(bar)

        local bg = bar:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        if bg.SetColorTexture then
            bg:SetColorTexture(0.10, 0.10, 0.12, 0.85)
        end

        local icon = bar:CreateTexture(nil, "ARTWORK")
        icon:SetSize(14, 14)
        icon:SetPoint("LEFT", bar, "LEFT", 2, 0)
        bar.icon = icon

        local nameFS = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameFS:SetPoint("LEFT", icon, "RIGHT", 4, 0)
        nameFS:SetWidth(148)
        nameFS:SetJustifyH("LEFT")
        nameFS:SetWordWrap(false)
        bar.nameFS = nameFS

        local timeFS = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        timeFS:SetPoint("RIGHT", bar, "RIGHT", -3, 0)
        timeFS:SetJustifyH("RIGHT")
        bar.timeFS = timeFS

        local clickBtn = CreateFrame("Button", nil, bar)
        clickBtn:SetAllPoints()
        clickBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        clickBtn:SetScript("OnClick", function(self, button)
            if button == "RightButton" then
                local item = tradeTimerItems[self]
                if item and ns.TradeTimers and ns.TradeTimers.Dismiss then
                    ns.TradeTimers.Dismiss(item)
                end
                HideTradeTimersTooltip()
                UI.RefreshTradeTimers(false)
                return
            end
            local itemLink = tradeTimerLinks[self]
            if itemLink and ns.RollTracker and ns.IsModuleEnabled("rollTracker") then
                ns.RollTracker.StartRoll(itemLink)
            end
        end)
        clickBtn:SetScript("OnEnter", function(self)
            ShowTradeTimerItemTooltip(self, tradeTimerLinks[self])
        end)
        clickBtn:SetScript("OnLeave", HideTradeTimersTooltip)
        bar.clickBtn = clickBtn
        tradeTimerLinks[clickBtn] = nil
        tradeTimerItems[clickBtn] = nil

        bar:Hide()
        f.bars[i] = bar
    end

    RestorePos("tradeTimers", f, "CENTER", 260, 120)
    f:Hide()
    tradeFrame = f
    return f
end

local function CollectVisibleTradeItems(items)
    local visible = {}
    local timers = ns.TradeTimers
    for i = 1, #items do
        local item = items[i]
        if item and not (timers and timers.IsDismissed and timers.IsDismissed(item)) then
            insert(visible, item)
        end
    end
    return visible
end

function UI.RefreshTradeTimers(forceShow)
    local f = EnsureTradeTimersFrame()
    local items = CollectVisibleTradeItems((ns.TradeTimers and ns.TradeTimers.items) or {})
    local cfg = ns.db and ns.db.tradeTimers or {}
    local maxBars = min(MAX_TIMER_BARS, tonumber(cfg.maxBars) or MAX_TIMER_BARS)
    local warnSec = tonumber(cfg.warnThreshold) or 600
    local shownCount = min(#items, maxBars)

    for i = 1, MAX_TIMER_BARS do
        local bar = f.bars[i]
        local item = items[i]
        if i <= shownCount and item then
            if bar.clickBtn then
                tradeTimerLinks[bar.clickBtn] = item.itemLink
                tradeTimerItems[bar.clickBtn] = item
            end
            bar.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            bar.nameFS:SetText(item.itemName or "Item")
            bar.timeFS:SetText(ns.FormatTimeShort(item.remaining))
            bar:SetMinMaxValues(0, item.maxDuration or 7200)
            bar:SetValue(max(0, item.remaining or 0))
            if (item.remaining or 0) <= warnSec then
                bar:SetStatusBarColor(0.95, 0.25, 0.20, 0.90)
            else
                bar:SetStatusBarColor(0.25, 0.65, 0.95, 0.85)
            end
            bar:Show()
        else
            if bar.clickBtn then
                tradeTimerLinks[bar.clickBtn] = nil
                tradeTimerItems[bar.clickBtn] = nil
            end
            bar:Hide()
        end
    end

    local core = ns.Core()
    local unlocked = core and core.FramesUnlocked and core:FramesUnlocked()
    if shownCount > 0 then
        f:SetHeight(30 + (shownCount * 20))
        f:Show()
    elseif unlocked or forceShow then
        f:SetHeight(40)
        f:Show()
    else
        f:Hide()
    end
end

function UI.HideTradeTimers()
    if tradeFrame then
        tradeFrame:Hide()
    end
end

function UI.ToggleTradeTimers()
    local f = EnsureTradeTimersFrame()
    if f:IsShown() then
        f:Hide()
    else
        UI.RefreshTradeTimers(true)
    end
end

---------------------------------------------------------------------------
-- Shared Import / Export Dialog
---------------------------------------------------------------------------

local function EnsureDialog()
    if dialogFrame then
        return dialogFrame
    end
    local f = CreateFrame("Frame", "XiusLootDialogFrame", UIParent, BackdropTemplate())
    f:SetSize(480, 340)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(50)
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
        end
    end)
    ApplyTheme(f, "dialog", { title = "Xius Loot" })

    if type(_G.UISpecialFrames) == "table" then
        insert(_G.UISpecialFrames, "XiusLootDialogFrame")
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    title:SetTextColor(1.0, 0.82, 0.0)
    f.title = title

    local subtitle = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    subtitle:SetPoint("RIGHT", f, "RIGHT", -36, 0)
    subtitle:SetJustifyH("LEFT")
    subtitle:SetTextColor(0.75, 0.75, 0.78)
    f.subtitle = subtitle

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)

    local inset = CreateFrame("Frame", nil, f, BackdropTemplate())
    inset:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -48)
    inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 44)
    ApplyTheme(inset, "inset")

    local scroll = CreateFrame("ScrollFrame", "XiusLootDialogScroll", inset, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -28, 8)

    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject("ChatFontNormal")
    edit:SetWidth(410)
    edit:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        f:Hide()
    end)
    scroll:SetScrollChild(edit)
    f.edit = edit

    local actionBtn = MakeButton(f, "Import", 96, 22, function()
        if type(f.onAction) == "function" then
            f.onAction(edit:GetText() or "")
        end
    end)
    actionBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 12)
    f.actionBtn = actionBtn

    local auxBtn = MakeButton(f, "Secondary", 96, 22, function()
        if type(f.onAux) == "function" then
            f.onAux(edit)
        end
    end)
    auxBtn:SetPoint("LEFT", actionBtn, "RIGHT", 6, 0)
    f.auxBtn = auxBtn

    local doneBtn = MakeButton(f, "Close", 72, 22, function()
        f:Hide()
    end)
    doneBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 12)

    f:Hide()
    dialogFrame = f
    return f
end

function UI.OpenImportDialog(kind)
    local f = EnsureDialog()
    if kind == "softres" then
        f.title:SetText("Import Soft Reserves (softres.it)")
        f.subtitle:SetText("Paste softres.it JSON, CSV, or plain text (Player - Item / ItemID: Player1, Player2).")
        f.edit:SetText((ns.db and ns.db.softRes and ns.db.softRes.rawImport) or "")
        f.actionBtn:SetText("Import SR")
        f.auxBtn:SetText("Clear SR")
        f.auxBtn:Show()
        f.onAction = function(text)
            if ns.SoftRes then
                ns.SoftRes.Import(text)
            end
            f:Hide()
        end
        f.onAux = function()
            if ns.SoftRes then
                ns.SoftRes.Clear()
            end
            f.edit:SetText("")
        end
    elseif kind == "priority" then
        f.title:SetText("Import Wishlist & Priority List")
        f.subtitle:SetText("Paste TMB (CSV/JSON), DFT (tab/colon), or PRIO3 (Item | Prio1 > Prio2 | Note).")
        f.edit:SetText((ns.db and ns.db.priority and ns.db.priority.rawImport) or "")
        f.actionBtn:SetText("Import Prio")
        f.auxBtn:SetText("Clear Prio")
        f.auxBtn:Show()
        f.onAction = function(text)
            if ns.Priority then
                ns.Priority.Import(text)
            end
            f:Hide()
        end
        f.onAux = function()
            if ns.Priority then
                ns.Priority.Clear()
            end
            f.edit:SetText("")
        end
    elseif kind == "roster" then
        f.title:SetText("Import Raid Roster (Auto-Invite & Sort)")
        f.subtitle:SetText("Paste Raid-Helper JSON/CSV/text or spreadsheet (Name, Group, Role, Class).")
        f.edit:SetText((ns.db and ns.db.roster and ns.db.roster.rawImport) or "")
        f.actionBtn:SetText("Import")
        f.auxBtn:SetText("Invite All")
        f.auxBtn:Show()
        f.onAction = function(text)
            if ns.Roster then
                ns.Roster.Import(text)
            end
        end
        f.onAux = function(editBox)
            if ns.Roster then
                local txt = editBox:GetText() or ""
                if ns.Trim(txt) ~= "" then
                    ns.Roster.Import(txt)
                end
                ns.Roster.InviteAll()
            end
        end
    end
    f:Show()
    f.edit:SetFocus()
end

function UI.OpenExportDialog(mode)
    local f = EnsureDialog()
    mode = mode or "csv"
    local function LoadText(m)
        if not ns.History then
            return ""
        end
        if m == "text" then
            f.title:SetText("Export Loot History (Plain Text)")
            f.auxBtn:SetText("Switch to CSV")
            return ns.History.ExportText()
        end
        f.title:SetText("Export Loot History (CSV)")
        f.auxBtn:SetText("Switch to Text")
        return ns.History.ExportCSV()
    end

    f.subtitle:SetText("Press Ctrl+C to copy. Click Select All to highlight all rows.")
    f.edit:SetText(LoadText(mode))
    f.actionBtn:SetText("Select All")
    f.auxBtn:Show()
    f.onAction = function()
        f.edit:SetFocus()
        f.edit:HighlightText()
    end
    f.onAux = function()
        mode = (mode == "csv") and "text" or "csv"
        f.edit:SetText(LoadText(mode))
        f.edit:SetFocus()
        f.edit:HighlightText()
    end
    f:Show()
    f.edit:SetFocus()
    f.edit:HighlightText()
end

---------------------------------------------------------------------------
-- Mover Registration & Live Theme Sync
---------------------------------------------------------------------------

function UI.ResetPositions()
    if ns.db then
        ns.db.positions = {}
    end
    if rollFrame then
        RestorePos("rollWindow", rollFrame, "CENTER", 0, 120)
    end
    if tradeFrame then
        RestorePos("tradeTimers", tradeFrame, "CENTER", 260, 120)
    end
    if ns.RollPopup and ns.RollPopup.ResetPosition then
        ns.RollPopup.ResetPosition()
    end
    ns.Log("Xius Loot window positions reset.")
end

function UI.ApplyUIMode()
    if not rollFrame then
        return
    end
    local leader = ns.IsLeaderMode()
    if leader then
        rollFrame:SetHeight(318)
        rollFrame.title:SetText("Xius Loot — Roll (Leader)")
        if rollFrame.leaderControls then rollFrame.leaderControls:Show() end
        if rollFrame.raiderControls then rollFrame.raiderControls:Hide() end
    else
        rollFrame:SetHeight(292)
        rollFrame.title:SetText("Xius Loot — Roll")
        if rollFrame.leaderControls then rollFrame.leaderControls:Hide() end
        if rollFrame.raiderControls then rollFrame.raiderControls:Show() end
    end
    UI.RefreshRollWindow()
end

function UI.RefreshAll()
    UI.ApplyUIMode()
    UI.RefreshTradeTimers(false)
end

function UI.Init()
    local rf = EnsureRollWindow()
    local tf = EnsureTradeTimersFrame()

    if not moversRegistered then
        moversRegistered = true
        local lib = ns.SettingsLib()
        if lib and lib.RegisterMover then
            lib:RegisterMover("XiusLoot_RollWindow", rf, "Loot Roll Window", function(unlocked)
                if unlocked then
                    rf:Show()
                elseif not (ns.RollTracker and ns.RollTracker.session) then
                    rf:Hide()
                end
            end, function()
                RestorePos("rollWindow", rf, "CENTER", 0, 120)
            end, function()
                SavePos("rollWindow", rf)
            end)

            lib:RegisterMover("XiusLoot_TradeTimers", tf, "Loot Trade Timers", function(unlocked)
                UI.RefreshTradeTimers(unlocked)
            end, function()
                RestorePos("tradeTimers", tf, "CENTER", 260, 120)
            end, function()
                SavePos("tradeTimers", tf)
            end)
        end

        if lib and lib.RegisterThemeCallback then
            lib:RegisterThemeCallback("XiusLoot", function()
                if rollFrame then
                    ApplyTheme(rollFrame, "dialog", { title = "Xius Loot  -  Roll" })
                    ApplyBarTheme(rollFrame.bar)
                end
                if tradeFrame then
                    ApplyTheme(tradeFrame, "compact", { title = "Trade Timers" })
                    for i = 1, #tradeFrame.bars do
                        ApplyBarTheme(tradeFrame.bars[i])
                    end
                end
                if dialogFrame then
                    ApplyTheme(dialogFrame, "dialog", { title = "Xius Loot" })
                end
            end)
        end
    end
end
