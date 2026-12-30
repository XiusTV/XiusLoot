--[[
    Xius Loot  -  Roll Tracker & Countdown
    Captures standard /roll results via CHAT_MSG_SYSTEM (no raid-wide addon required),
    sorts highest-to-lowest with SR/MS/OS/+1/Boosted Roll support, and runs a
    C_Timer.NewTicker countdown ONLY while a roll is active.
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local floor = math.floor
local format = string.format
local gsub = string.gsub
local match = string.match
local insert = table.insert
local sort = table.sort

local CreateFrame = CreateFrame
local C_Timer = C_Timer

local RT = {}
ns.RollTracker = RT

local eventFrame = CreateFrame("Frame")
local countdownTicker = nil
local rollPattern = nil

RT.session = nil

---------------------------------------------------------------------------
-- Roll pattern builder (localized RANDOM_ROLL_RESULT -> Lua pattern)
---------------------------------------------------------------------------

local function GetRollPattern()
    if rollPattern then
        return rollPattern
    end
    local tmpl = ns.SafeString(_G.RANDOM_ROLL_RESULT, "")
    if tmpl ~= "" then
        local esc = gsub(tmpl, "([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
        esc = gsub(esc, "%%%%s", "(.+)")
        esc = gsub(esc, "%%%%d", "(%%d+)")
        rollPattern = "^" .. esc .. "$"
    else
        rollPattern = "^(.+) rolls (%d+) %((%d+)%-(%d+)%)$"
    end
    return rollPattern
end

local function StopTicker()
    if countdownTicker and countdownTicker.Cancel then
        pcall(countdownTicker.Cancel, countdownTicker)
    end
    countdownTicker = nil
end

---------------------------------------------------------------------------
-- Roll sorting (SR > MS > OS > OOR, lower +1 wins ties in MS, highest effective roll)
---------------------------------------------------------------------------

local TIER_ORDER = {
    SR = 4,
    MS = 3,
    OS = 2,
    OOR = 1,
    DUP = 0,
}

local function SortRolls(rolls)
    sort(rolls, function(a, b)
        local ta = TIER_ORDER[a.flag] or 0
        local tb = TIER_ORDER[b.flag] or 0
        if ta ~= tb then
            return ta > tb
        end
        if a.flag == "MS" and b.flag == "MS" and a.plusOne ~= b.plusOne then
            return a.plusOne < b.plusOne
        end
        if a.effective ~= b.effective then
            return a.effective > b.effective
        end
        if a.roll ~= b.roll then
            return a.roll > b.roll
        end
        return a.order < b.order
    end)
end

---------------------------------------------------------------------------
-- Master Loot helper
---------------------------------------------------------------------------

function RT.GiveMasterLootToPlayer(itemLink, targetName, lootSlot)
    if ns.InCombat() then
        ns.Log(ns.L.COMBAT_BLOCKED, true)
        return false
    end
    if not ns.IsMasterLooter() then
        return false
    end
    local getNumLoot = _G.GetNumLootItems
    local getLootLink = _G.GetLootSlotLink
    local getCandidate = _G.GetMasterLootCandidate
    local giveLoot = _G.GiveMasterLoot
    if type(getCandidate) ~= "function" or type(giveLoot) ~= "function" then
        return false
    end

    local slot = lootSlot
    if not slot and type(getNumLoot) == "function" and type(getLootLink) == "function" then
        local targetID = ns.ExtractItemID(itemLink)
        local n = getNumLoot() or 0
        for i = 1, n do
            local link = getLootLink(i)
            if link and ((targetID and ns.ExtractItemID(link) == targetID) or link == itemLink) then
                slot = i
                break
            end
        end
    end
    if not slot then
        return false
    end

    local targetNorm = ns.NormName(targetName)
    for cIdx = 1, 40 do
        local ok, cand = pcall(getCandidate, slot, cIdx)
        if ok and cand and ns.NormName(cand) == targetNorm then
            local okGive = pcall(giveLoot, slot, cIdx)
            return okGive and true or false
        end
    end
    return false
end

---------------------------------------------------------------------------
-- Roll Session Control
---------------------------------------------------------------------------

function RT.StartRoll(itemLink, opts)
    if not ns.IsModuleEnabled("rollTracker") then
        ns.Log("Roll Tracker is disabled.", true)
        return false
    end
    itemLink = ns.SafeString(itemLink, "")
    if itemLink == "" then
        ns.Log("No item specified for roll.", true)
        return false
    end

    StopTicker()

    local cfg = ns.db and ns.db.roll or {}
    local duration = (opts and opts.duration) or cfg.duration or 20
    local osMax = cfg.osMax or 99
    local itemID = ns.ExtractItemID(itemLink)
    local itemName, resolvedLink, quality, _, _, _, _, _, _, icon = ns.GetItemInfoSafe(itemLink)
    itemName = itemName or ns.ExtractItemName(itemLink)
    resolvedLink = resolvedLink or itemLink

    local srCallout = cfg.showSRCallout ~= false and ns.SoftRes and ns.SoftRes.FormatCallout(resolvedLink, itemName) or nil
    local prioNote = cfg.showPrioNotes ~= false and ns.Priority and ns.Priority.GetNote(resolvedLink, itemName) or nil

    RT.session = {
        active = true,
        itemLink = resolvedLink,
        itemID = itemID,
        itemName = itemName,
        quality = quality or 1,
        icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark",
        lootSlot = opts and opts.lootSlot or nil,
        duration = duration,
        remaining = duration,
        osMax = osMax,
        srCallout = srCallout,
        prioNote = prioNote,
        rolls = {},
        seenPlayers = {},
        selectedPlayer = nil,
        orderSeq = 0,
    }

    local startMsg = format(ns.L.ROLL_START, resolvedLink, duration, osMax)
    if srCallout then
        startMsg = startMsg .. " | SR: " .. srCallout
    end
    ns.SendChat(startMsg, cfg.announceChannel)

    -- Start ticker ONLY while roll countdown is active
    if C_Timer and C_Timer.NewTicker then
        countdownTicker = C_Timer.NewTicker(1, function()
            local sess = RT.session
            if not sess or not sess.active then
                StopTicker()
                return
            end
            sess.remaining = sess.remaining - 1
            local cdSec = cfg.countdownSeconds or 3
            if cfg.announceCountdown ~= false and sess.remaining > 0 and sess.remaining <= cdSec then
                ns.SendChat(format(ns.L.ROLL_COUNTDOWN, sess.remaining), cfg.announceChannel)
            end
            if sess.remaining <= 0 then
                sess.active = false
                StopTicker()
                RT.OnCountdownFinished()
            end
            if ns.UI and ns.UI.RefreshRollWindow then
                ns.UI.RefreshRollWindow()
            end
        end)
    end

    if ns.UI and ns.UI.ShowRollWindow then
        ns.UI.ShowRollWindow()
    end
    return true
end

function RT.ExtendRoll(seconds)
    if not ns.IsLeaderMode() then
        return
    end
    local sess = RT.session
    if not sess then
        return
    end
    sess.remaining = (sess.remaining or 0) + (tonumber(seconds) or 5)
    if not sess.active then
        sess.active = true
        RT.StartRoll(sess.itemLink, { duration = sess.remaining, lootSlot = sess.lootSlot })
        return
    end
    if ns.UI and ns.UI.RefreshRollWindow then
        ns.UI.RefreshRollWindow()
    end
end

function RT.AnnounceCurrent()
    if not ns.IsLeaderMode() then
        return
    end
    local sess = RT.session
    if not sess then
        return
    end
    local cfg = ns.db and ns.db.roll or {}
    local msg = format(ns.L.ROLL_START, sess.itemLink, sess.remaining or sess.duration or 20, sess.osMax or 99)
    if sess.srCallout and sess.srCallout ~= "" then
        msg = msg .. " | SR: " .. sess.srCallout
    end
    ns.SendChat(msg, cfg.announceChannel)
end

function RT.AdjustSelectedPlusOne(delta)
    if not ns.IsLeaderMode() or not ns.PlusOne then
        return
    end
    local sess = RT.session
    if not sess or not sess.selectedPlayer then
        ns.Log("Select a roller first to adjust +1.", true)
        return
    end
    local updated = ns.PlusOne.Adjust(sess.selectedPlayer, delta)
    local norm = ns.NormName(sess.selectedPlayer)
    for i = 1, #(sess.rolls or {}) do
        if ns.NormName(sess.rolls[i].player) == norm then
            sess.rolls[i].plusOne = updated
        end
    end
    SortRolls(sess.rolls)
    if ns.UI and ns.UI.RefreshRollWindow then
        ns.UI.RefreshRollWindow()
    end
end

function RT.DoRaiderRoll(isOS)
    local sess = RT.session
    local cfg = ns.db and ns.db.roll or {}
    local maxRoll = isOS and ((sess and sess.osMax) or cfg.osMax or 99) or 100
    local randRoll = _G.RandomRoll
    if type(randRoll) == "function" then
        pcall(randRoll, 1, maxRoll)
    end
end

function RT.RaiderPass()
    local sess = RT.session
    if sess and sess.itemLink then
        ns.Log("Passed on " .. tostring(sess.itemLink) .. ".")
    end
    if ns.UI and ns.UI.HideRollWindow then
        ns.UI.HideRollWindow()
    end
end

function RT.OnCountdownFinished()
    local sess = RT.session
    if not sess then
        return
    end
    local top = RT.GetTopValidRoll()
    if top then
        sess.selectedPlayer = top.player
    else
        local cfg = ns.db and ns.db.roll or {}
        ns.SendChat(format(ns.L.ROLL_NO_BIDS, sess.itemLink), cfg.announceChannel)
    end
end

function RT.GetTopValidRoll()
    local sess = RT.session
    if not sess or not sess.rolls then
        return nil
    end
    for i = 1, #sess.rolls do
        local r = sess.rolls[i]
        if r.flag == "SR" or r.flag == "MS" or r.flag == "OS" then
            return r
        end
    end
    return nil
end

function RT.AwardRoll(playerName, specOverride)
    if not ns.IsLeaderMode() then
        return false
    end
    local sess = RT.session
    if not sess then
        return false
    end
    local winner = playerName or sess.selectedPlayer
    local winnerRow
    if winner then
        local norm = ns.NormName(winner)
        for i = 1, #sess.rolls do
            if ns.NormName(sess.rolls[i].player) == norm then
                winnerRow = sess.rolls[i]
                break
            end
        end
    else
        winnerRow = RT.GetTopValidRoll()
        if winnerRow then
            winner = winnerRow.player
        end
    end

    if not winner or winner == "" then
        ns.Log("No winner selected to award.", true)
        return false
    end

    sess.active = false
    StopTicker()

    local spec = specOverride or (winnerRow and winnerRow.flag) or ns.L.MS_LABEL
    local rollDisplay = winnerRow and tostring(winnerRow.effective) or "-"
    local cfg = ns.db and ns.db.roll or {}

    -- Attempt Master Loot distribution if loot window is open and player is ML
    RT.GiveMasterLootToPlayer(sess.itemLink, winner, sess.lootSlot)

    if cfg.announceWinner ~= false then
        ns.SendChat(format(ns.L.ROLL_WINNER, winner, sess.itemLink, rollDisplay, spec), cfg.announceChannel)
    end

    if cfg.autoIncrementPlusOne ~= false and spec == "MS" and ns.PlusOne and ns.IsModuleEnabled("plusOne") then
        ns.PlusOne.Adjust(winner, 1)
    end

    if ns.History and ns.IsModuleEnabled("history") then
        ns.History.Record({
            itemLink = sess.itemLink,
            itemID = sess.itemID,
            itemName = sess.itemName,
            winner = winner,
            spec = spec,
            roll = winnerRow and winnerRow.effective or 0,
            zone = ns.CurrentZone(),
        })
    end

    if ns.UI and ns.UI.RefreshRollWindow then
        ns.UI.RefreshRollWindow()
    end
    return true
end

function RT.Reroll()
    if not ns.IsLeaderMode() then
        return
    end
    local sess = RT.session
    if not sess then
        return
    end
    local cfg = ns.db and ns.db.roll or {}
    ns.SendChat(format(ns.L.ROLL_REROLL, sess.itemLink), cfg.announceChannel)
    RT.StartRoll(sess.itemLink, { duration = sess.duration, lootSlot = sess.lootSlot })
end

function RT.CancelRoll()
    if not ns.IsLeaderMode() then
        if ns.UI and ns.UI.HideRollWindow then
            ns.UI.HideRollWindow()
        end
        return
    end
    local sess = RT.session
    StopTicker()
    if sess and sess.active then
        local cfg = ns.db and ns.db.roll or {}
        ns.SendChat(format(ns.L.ROLL_CANCELLED, sess.itemLink), cfg.announceChannel)
    end
    RT.session = nil
    if ns.UI and ns.UI.HideRollWindow then
        ns.UI.HideRollWindow()
    end
end

function RT.AwardDirect(itemLink, targetName, spec, lootSlot)
    if not ns.IsLeaderMode() then
        return false
    end
    targetName = ns.ShortName(ns.Trim(targetName or ""))
    if targetName == "" then
        ns.Log("No target player specified.", true)
        return false
    end
    local itemID = ns.ExtractItemID(itemLink)
    local itemName, resolvedLink = ns.GetItemInfoSafe(itemLink)
    resolvedLink = resolvedLink or itemLink
    itemName = itemName or ns.ExtractItemName(itemLink)
    spec = spec or "MS"

    RT.GiveMasterLootToPlayer(resolvedLink, targetName, lootSlot)

    local cfg = ns.db and ns.db.roll or {}
    if cfg.announceWinner ~= false then
        ns.SendChat(format("%s assigned to %s (%s).", resolvedLink, targetName, spec), cfg.announceChannel)
    end
    if ns.History and ns.IsModuleEnabled("history") then
        ns.History.Record({
            itemLink = resolvedLink,
            itemID = itemID,
            itemName = itemName,
            winner = targetName,
            spec = spec,
            roll = 0,
            zone = ns.CurrentZone(),
        })
    end
    return true
end

---------------------------------------------------------------------------
-- /roll Capture via CHAT_MSG_SYSTEM
---------------------------------------------------------------------------

local function OnSystemMessage(rawMsg)
    local sess = RT.session
    if not sess or not sess.active then
        return
    end
    local text = ns.SafeString(rawMsg, "")
    if text == "" then
        return
    end
    local player, rollStr, minStr, maxStr = match(text, GetRollPattern())
    if not player then
        return
    end
    local rollVal = tonumber(rollStr)
    local minVal = tonumber(minStr)
    local maxVal = tonumber(maxStr)
    if not rollVal or not minVal or not maxVal then
        return
    end

    local shortPlayer = ns.ShortName(player)
    local norm = ns.NormName(shortPlayer)
    local cfg = ns.db and ns.db.roll or {}
    local isDup = sess.seenPlayers[norm] == true

    local flag
    if isDup and not cfg.allowDuplicates then
        flag = "DUP"
    elseif minVal == 1 and maxVal == 100 then
        local isSR = ns.SoftRes and ns.SoftRes.IsReservedBy(sess.itemLink, shortPlayer, sess.itemName)
        flag = isSR and "SR" or "MS"
    elseif minVal == 1 and maxVal == (sess.osMax or 99) then
        flag = "OS"
    else
        flag = "OOR"
    end

    if not isDup then
        sess.seenPlayers[norm] = true
    end

    local bonus = (flag == "MS" or flag == "SR") and ns.PlusOne and ns.PlusOne.GetRollBonus(shortPlayer) or 0
    local p1Count = ns.PlusOne and ns.PlusOne.GetCount(shortPlayer) or 0
    sess.orderSeq = sess.orderSeq + 1

    insert(sess.rolls, {
        player = shortPlayer,
        roll = rollVal,
        minVal = minVal,
        maxVal = maxVal,
        bonus = bonus,
        effective = rollVal + bonus,
        plusOne = p1Count,
        flag = flag,
        order = sess.orderSeq,
    })

    SortRolls(sess.rolls)
    local top = RT.GetTopValidRoll()
    if top and not sess.selectedPlayer then
        sess.selectedPlayer = top.player
    end
    if ns.UI and ns.UI.RefreshRollWindow then
        ns.UI.RefreshRollWindow()
    end
end

eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if not RT.enabled then
        return
    end
    if event == "CHAT_MSG_SYSTEM" then
        OnSystemMessage(arg1)
    end
end)

function RT:OnEnable()
    eventFrame:RegisterEvent("CHAT_MSG_SYSTEM")
end

function RT:OnDisable()
    eventFrame:UnregisterAllEvents()
    StopTicker()
    RT.session = nil
    if ns.UI and ns.UI.HideRollWindow then
        ns.UI.HideRollWindow()
    end
end

ns.RegisterModule("rollTracker", RT)
