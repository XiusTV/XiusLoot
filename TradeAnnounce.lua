--[[
    Xius Loot — Trade Announcements
    Tracks active trade items, gold, and enchant slots and optionally announces
    completed trades to Raid / Party / Say / Whisper / Self.
]]

local _, ns = ...

local type = type
local pcall = pcall
local tostring = tostring
local concat = table.concat
local insert = table.insert

local CreateFrame = CreateFrame
local UnitName = UnitName

local TA = {}
ns.TradeAnnounce = TA

local eventFrame = CreateFrame("Frame")
local currentTrade = nil

local MAX_TRADE_SLOTS = 6
local ENCHANT_SLOT = 7

local function DB()
    return ns.db and ns.db.tradeAnnounce or nil
end

local function SnapshotTrade()
    if not currentTrade then
        currentTrade = {
            target = "",
            playerItems = {},
            targetItems = {},
            playerGold = 0,
            targetGold = 0,
            playerEnchant = nil,
            targetEnchant = nil,
        }
    end

    local npcName = ns.UnitFullNameSafe("NPC")
    if npcName ~= "" then
        currentTrade.target = npcName
    end

    local getPInfo = _G.GetTradePlayerItemInfo
    local getPLink = _G.GetTradePlayerItemLink
    local getTInfo = _G.GetTradeTargetItemInfo
    local getTLink = _G.GetTradeTargetItemLink
    local getPGold = _G.GetPlayerTradeMoney
    local getTGold = _G.GetTargetTradeMoney

    currentTrade.playerItems = {}
    currentTrade.targetItems = {}
    currentTrade.playerEnchant = nil
    currentTrade.targetEnchant = nil

    if type(getPInfo) == "function" then
        for i = 1, MAX_TRADE_SLOTS do
            local ok, name, _, qty = pcall(getPInfo, i)
            if ok and name and name ~= "" then
                local link = type(getPLink) == "function" and select(2, pcall(getPLink, i)) or name
                local label = (qty and qty > 1) and (tostring(link) .. "x" .. tostring(qty)) or tostring(link)
                insert(currentTrade.playerItems, label)
            end
        end
        local okE, eName, _, _, _, eText = pcall(getPInfo, ENCHANT_SLOT)
        if okE and eName and eName ~= "" then
            local link = type(getPLink) == "function" and select(2, pcall(getPLink, ENCHANT_SLOT)) or eName
            currentTrade.playerEnchant = tostring(link) .. (eText and (" (" .. tostring(eText) .. ")") or "")
        end
    end

    if type(getTInfo) == "function" then
        for i = 1, MAX_TRADE_SLOTS do
            local ok, name, _, qty = pcall(getTInfo, i)
            if ok and name and name ~= "" then
                local link = type(getTLink) == "function" and select(2, pcall(getTLink, i)) or name
                local label = (qty and qty > 1) and (tostring(link) .. "x" .. tostring(qty)) or tostring(link)
                insert(currentTrade.targetItems, label)
            end
        end
        local okE, eName, _, _, _, _, eText = pcall(getTInfo, ENCHANT_SLOT)
        if okE and eName and eName ~= "" then
            local link = type(getTLink) == "function" and select(2, pcall(getTLink, ENCHANT_SLOT)) or eName
            currentTrade.targetEnchant = tostring(link) .. (eText and (" (" .. tostring(eText) .. ")") or "")
        end
    end

    if type(getPGold) == "function" then
        local ok, g = pcall(getPGold)
        currentTrade.playerGold = (ok and ns.SafeNumber(g, 0)) or 0
    end
    if type(getTGold) == "function" then
        local ok, g = pcall(getTGold)
        currentTrade.targetGold = (ok and ns.SafeNumber(g, 0)) or 0
    end
end

local function AnnounceCompletedTrade()
    if not currentTrade then
        return
    end
    local db = DB()
    if not db then
        currentTrade = nil
        return
    end

    local gave = {}
    local received = {}

    if db.includeItems ~= false then
        for i = 1, #currentTrade.playerItems do
            insert(gave, currentTrade.playerItems[i])
        end
        for i = 1, #currentTrade.targetItems do
            insert(received, currentTrade.targetItems[i])
        end
    end
    if db.includeGold ~= false then
        if currentTrade.playerGold > 0 then
            insert(gave, ns.FormatMoney(currentTrade.playerGold))
        end
        if currentTrade.targetGold > 0 then
            insert(received, ns.FormatMoney(currentTrade.targetGold))
        end
    end
    if db.includeEnchants ~= false then
        if currentTrade.playerEnchant then
            insert(gave, "Enchant on " .. currentTrade.playerEnchant)
        end
        if currentTrade.targetEnchant then
            insert(received, "Enchant on " .. currentTrade.targetEnchant)
        end
    end

    if #gave > 0 or #received > 0 then
        local parts = {}
        if #gave > 0 then
            insert(parts, "Gave " .. concat(gave, ", "))
        end
        if #received > 0 then
            insert(parts, "Received " .. concat(received, ", "))
        end
        local target = currentTrade.target ~= "" and currentTrade.target or "Player"
        local msg = "Trade with " .. target .. ": " .. concat(parts, " | ")
        ns.SendChat(msg, db.channel or "AUTO", target)
    end

    currentTrade = nil
end

eventFrame:SetScript("OnEvent", function(_, event, _, arg2)
    if not TA.enabled then
        return
    end
    if event == "TRADE_SHOW" then
        eventFrame:RegisterEvent("TRADE_PLAYER_ITEM_CHANGED")
        eventFrame:RegisterEvent("TRADE_TARGET_ITEM_CHANGED")
        eventFrame:RegisterEvent("TRADE_MONEY_CHANGED")
        eventFrame:RegisterEvent("TRADE_ACCEPT_UPDATE")
        eventFrame:RegisterEvent("TRADE_CLOSED")
        eventFrame:RegisterEvent("UI_INFO_MESSAGE")
        SnapshotTrade()
        return
    end
    if event == "TRADE_PLAYER_ITEM_CHANGED"
        or event == "TRADE_TARGET_ITEM_CHANGED"
        or event == "TRADE_MONEY_CHANGED"
        or event == "TRADE_ACCEPT_UPDATE" then
        SnapshotTrade()
    elseif event == "UI_INFO_MESSAGE" then
        local msg = ns.SafeString(arg2, "")
        local completeText = ns.SafeString(_G.ERR_TRADE_COMPLETE, "Trade complete.")
        if msg ~= "" and (msg == completeText or msg == "Trade complete.") then
            AnnounceCompletedTrade()
        end
    elseif event == "TRADE_CLOSED" then
        -- Keep snapshot briefly in case UI_INFO_MESSAGE fires immediately after TRADE_CLOSED
        if C_Timer and C_Timer.After then
            C_Timer.After(0.5, function()
                currentTrade = nil
                eventFrame:UnregisterEvent("TRADE_PLAYER_ITEM_CHANGED")
                eventFrame:UnregisterEvent("TRADE_TARGET_ITEM_CHANGED")
                eventFrame:UnregisterEvent("TRADE_MONEY_CHANGED")
                eventFrame:UnregisterEvent("TRADE_ACCEPT_UPDATE")
                eventFrame:UnregisterEvent("TRADE_CLOSED")
                eventFrame:UnregisterEvent("UI_INFO_MESSAGE")
            end)
        else
            currentTrade = nil
            eventFrame:UnregisterEvent("TRADE_PLAYER_ITEM_CHANGED")
            eventFrame:UnregisterEvent("TRADE_TARGET_ITEM_CHANGED")
            eventFrame:UnregisterEvent("TRADE_MONEY_CHANGED")
            eventFrame:UnregisterEvent("TRADE_ACCEPT_UPDATE")
            eventFrame:UnregisterEvent("TRADE_CLOSED")
            eventFrame:UnregisterEvent("UI_INFO_MESSAGE")
        end
    end
end)

function TA:OnEnable()
    eventFrame:RegisterEvent("TRADE_SHOW")
end

function TA:OnDisable()
    eventFrame:UnregisterAllEvents()
    currentTrade = nil
end

ns.RegisterModule("tradeAnnounce", TA)
