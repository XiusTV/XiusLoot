--[[
    Xius Loot — Trade Timers
    Scans bags for BoP tradeable items using C_Container and C_TooltipInfo.
    Runs a 1s C_Timer.NewTicker ONLY while at least one tradeable BoP item exists.
]]

local _, ns = ...

local type = type
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local lower = string.lower
local gsub = string.gsub
local match = string.match
local find = string.find
local insert = table.insert
local sort = table.sort
local pairs = pairs

local CreateFrame = CreateFrame
local GetTime = GetTime
local C_Container = C_Container
local C_TooltipInfo = C_TooltipInfo
local C_Timer = C_Timer

local TT = {}
ns.TradeTimers = TT

local eventFrame = CreateFrame("Frame")
local scanTooltip = nil
local tooltipInfoUsable = (C_TooltipInfo and C_TooltipInfo.GetBagItem) and true or false
local ticker = nil
local tradePrefix = nil
local scanPending = false
local combatDeferred = false

TT.items = {}
TT.dismissed = {}

local function ItemDismissKey(item)
    if type(item) ~= "table" then
        return nil
    end
    return tostring(item.bag or "") .. ":" .. tostring(item.slot or "") .. ":" .. tostring(item.itemID or "") .. ":" .. ns.SafeString(item.itemLink, "")
end

function TT.IsDismissed(item)
    local key = ItemDismissKey(item)
    return key ~= nil and TT.dismissed[key] == true
end

function TT.Dismiss(item)
    local key = ItemDismissKey(item)
    if not key then
        return false
    end
    TT.dismissed[key] = true
    return true
end

local function PruneDismissed(found)
    local live = {}
    for i = 1, #found do
        local key = ItemDismissKey(found[i])
        if key then
            live[key] = true
        end
    end
    for key in pairs(TT.dismissed) do
        if not live[key] then
            TT.dismissed[key] = nil
        end
    end
end

local function ScheduleScan()
    if not TT.enabled then
        return
    end
    if ns.InCombat and ns.InCombat() then
        combatDeferred = true
        eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if scanPending then
        return
    end
    scanPending = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0.25, function()
            scanPending = false
            if TT.enabled then
                TT.ScanBags(false)
            end
        end)
    else
        scanPending = false
        TT.ScanBags(false)
    end
end

local function StopTicker()
    if ticker and ticker.Cancel then
        pcall(ticker.Cancel, ticker)
    end
    ticker = nil
end

local function GetTradePrefix()
    if tradePrefix then
        return tradePrefix
    end
    local raw = ns.SafeString(_G.BIND_TRADE_TIME_REMAINING, "")
    if raw ~= "" then
        local pre = match(raw, "^(.-)%%s")
        if pre and #pre >= 8 then
            tradePrefix = lower(ns.Trim(pre))
            return tradePrefix
        end
    end
    tradePrefix = "you may trade this item with players"
    return tradePrefix
end

local function ParseRemainingSeconds(lineText)
    local clean = ns.SafeString(lineText, "")
    if clean == "" then
        return nil
    end
    local low = lower(clean)
    local prefix = GetTradePrefix()
    if not find(low, prefix, 1, true) and not find(low, "may trade this item", 1, true) then
        return nil
    end
    local total = 0
    local hrs = tonumber(match(low, "(%d+)%s*h")) or tonumber(match(low, "(%d+)%s*hour"))
    local mins = tonumber(match(low, "(%d+)%s*m")) or tonumber(match(low, "(%d+)%s*min"))
    local secs = tonumber(match(low, "(%d+)%s*s")) or tonumber(match(low, "(%d+)%s*sec"))
    if hrs then total = total + hrs * 3600 end
    if mins then total = total + mins * 60 end
    if secs then total = total + secs end
    if total <= 0 then
        -- Matched the tradeable line, fallback to 60s if sub-minute text format differs
        return 60
    end
    return total
end

local function EnsureScanTooltip()
    if scanTooltip then
        return scanTooltip
    end
    local tip = CreateFrame("GameTooltip", "XiusLootTradeScanTip", nil, "GameTooltipTemplate")
    if tip and tip.SetOwner and _G.WorldFrame then
        tip:SetOwner(_G.WorldFrame, "ANCHOR_NONE")
    end
    scanTooltip = tip
    return tip
end

local function ScanBagItemViaTooltip(bag, slot)
    local tip = EnsureScanTooltip()
    if not (tip and tip.SetBagItem and tip.NumLines) then
        return nil
    end
    if tip.SetOwner and _G.WorldFrame then
        tip:SetOwner(_G.WorldFrame, "ANCHOR_NONE")
    end
    tip:ClearLines()
    local ok = pcall(tip.SetBagItem, tip, bag, slot)
    if not ok then
        tip:ClearLines()
        return nil
    end
    local numLines = tip:NumLines() or 0
    if ns.IsSecret(numLines) or type(numLines) ~= "number" then
        tip:ClearLines()
        return nil
    end
    local found = nil
    for i = 1, numLines do
        local fs = _G["XiusLootTradeScanTipTextLeft" .. i]
        if fs and fs.GetText then
            local okText, text = pcall(fs.GetText, fs)
            if okText and not ns.IsSecret(text) then
                local secs = ParseRemainingSeconds(text)
                if secs then
                    found = secs
                    break
                end
            end
        end
    end
    tip:ClearLines()
    return found
end

local function GetBagItemTradeSeconds(bag, slot)
    if tooltipInfoUsable and C_TooltipInfo and C_TooltipInfo.GetBagItem then
        -- Probe C_TooltipInfo.GetBagItem once; on Forever 1.60.1 it can error with ColorMixin missing
        local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
        if not ok then
            tooltipInfoUsable = false
        elseif type(data) == "table" and not ns.IsSecret(data) then
            local lines = data.lines
            if type(lines) == "table" and not ns.IsSecret(lines) then
                for i = 1, #lines do
                    local line = lines[i]
                    if type(line) == "table" and not ns.IsSecret(line) and not ns.IsSecret(line.leftText) then
                        local secs = ParseRemainingSeconds(line.leftText)
                        if secs then
                            return secs
                        end
                    end
                end
            end
            return nil
        else
            return nil
        end
    end
    return ScanBagItemViaTooltip(bag, slot)
end

local function StartTickerIfNeeded()
    if #TT.items == 0 then
        StopTicker()
        return
    end
    if ticker then
        return
    end
    if C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(1, function()
            if not TT.enabled or #TT.items == 0 then
                StopTicker()
                return
            end
            local now = GetTime()
            local changed = false
            for i = #TT.items, 1, -1 do
                local item = TT.items[i]
                item.remaining = item.expiresAt - now
                if item.remaining <= 0 then
                    table.remove(TT.items, i)
                    changed = true
                end
            end
            if #TT.items == 0 then
                StopTicker()
                if ns.UI and ns.UI.RefreshTradeTimers then
                    ns.UI.RefreshTradeTimers()
                end
                return
            end
            if changed then
                TT.ScanBags(false)
                return
            end
            if ns.UI and ns.UI.RefreshTradeTimers then
                ns.UI.RefreshTradeTimers()
            end
        end)
    end
end

function TT.ScanBags(showIfFound)
    if not TT.enabled then
        TT.items = {}
        TT.dismissed = {}
        StopTicker()
        return
    end
    if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then
        return
    end

    local now = GetTime()
    local found = {}
    local maxBag = _G.NUM_BAG_SLOTS or 4

    for bag = 0, maxBag do
        local numSlots = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, numSlots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.hyperlink and info.isBound then
                local secs = GetBagItemTradeSeconds(bag, slot)
                if secs and secs > 0 then
                    local itemName = ns.ExtractItemName(info.hyperlink)
                    insert(found, {
                        bag = bag,
                        slot = slot,
                        itemLink = info.hyperlink,
                        itemID = info.itemID or ns.ExtractItemID(info.hyperlink),
                        itemName = itemName,
                        icon = info.iconFileID or "Interface\\Icons\\INV_Misc_QuestionMark",
                        quality = info.quality or 1,
                        remaining = secs,
                        maxDuration = 7200,
                        expiresAt = now + secs,
                    })
                end
            end
        end
    end

    sort(found, function(a, b)
        return a.remaining < b.remaining
    end)

    PruneDismissed(found)
    TT.items = found
    StartTickerIfNeeded()

    if ns.UI and ns.UI.RefreshTradeTimers then
        ns.UI.RefreshTradeTimers(showIfFound and #found > 0)
    end
end

eventFrame:SetScript("OnEvent", function(_, event)
    if not TT.enabled then
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        eventFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
        if combatDeferred then
            combatDeferred = false
            ScheduleScan()
        end
    elseif event == "BAG_UPDATE_DELAYED" or event == "PLAYER_ENTERING_WORLD" then
        ScheduleScan()
    end
end)

function TT:OnEnable()
    local core = ns.Core and ns.Core() or nil
    if core and core.RegisterCallback then
        core:RegisterCallback("XIUS_INVENTORY_UPDATED", "XiusLoot_TradeTimers", ScheduleScan)
    else
        eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
    end
    eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    ScheduleScan()
end

function TT:OnDisable()
    eventFrame:UnregisterAllEvents()
    local core = ns.Core and ns.Core() or nil
    if core and core.UnregisterCallback then
        core:UnregisterCallback("XIUS_INVENTORY_UPDATED", "XiusLoot_TradeTimers")
    end
    scanPending = false
    combatDeferred = false
    StopTicker()
    TT.items = {}
    TT.dismissed = {}
    if ns.UI and ns.UI.HideTradeTimers then
        ns.UI.HideTradeTimers()
    end
end

ns.RegisterModule("tradeTimers", TT)
