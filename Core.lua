--[[
    Xius Loot  -  Core
    Namespace, localization defaults, SavedVariables (account-wide + per-character),
    module lifecycle with zero-event disabled state, secret-safe helpers, and /xloot dispatcher.
]]

local addonName, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local next = next
local floor = math.floor
local format = string.format
local lower = string.lower
local gsub = string.gsub
local match = string.match
local find = string.find
local sub = string.sub
local concat = table.concat
local insert = table.insert
local date = date
local time = time

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local UnitName = UnitName
local GetRealmName = GetRealmName
local IsInRaid = IsInRaid
local IsInGroup = IsInGroup
local UnitIsGroupLeader = UnitIsGroupLeader
local UnitIsGroupAssistant = UnitIsGroupAssistant
local GetRealZoneText = GetRealZoneText
local C_ChatInfo = C_ChatInfo
local C_Item = C_Item
local C_PartyInfo = C_PartyInfo

ns.ADDON_NAME = addonName
ns.TITLE = "Xius Loot"
ns.VERSION = "1.0.0"

ns.L = {
    ADDON_TITLE = "Xius Loot",
    PREFIX = "|cffFFD100Xius Loot:|r ",
    ROLL_START = "Roll for %s (%ds)  -  /roll (MS) or /roll %d (OS)",
    ROLL_COUNTDOWN = "Rolling ends in %d...",
    ROLL_WINNER = "%s wins %s with %s (%s)!",
    ROLL_NO_BIDS = "No valid rolls received for %s.",
    ROLL_CANCELLED = "Roll cancelled for %s.",
    ROLL_REROLL = "Rerolling %s!",
    SR_LABEL = "SR",
    PRIO_LABEL = "Prio",
    MS_LABEL = "MS",
    OS_LABEL = "OS",
    DE_LABEL = "DE",
    TRADE_HEADER = "Trade with %s: ",
    COMBAT_BLOCKED = "Cannot perform that action during combat.",
    NOT_ML = "You are not the Master Looter.",
    NOT_LEADER = "You must be raid leader or assistant.",
}

ns.DEFAULTS = {
    profileMode = "account", -- "account" or "character"
    uiMode = "raider",       -- "raider" or "leader"
    uiModeAuto = false,      -- auto-switch based on raid/party leader or assist
    modules = {
        rollTracker = true,
        softRes = true,
        priority = true,
        plusOne = true,
        tradeTimers = true,
        autoLoot = false,
        fastLoot = true,
        autoRoll = false,
        hotkeys = true,
        tradeAnnounce = false,
        history = true,
        roster = true,
    },
    roll = {
        duration = 20,
        osMax = 99,
        announceChannel = "AUTO", -- AUTO, RAID_WARNING, RAID, PARTY, SAY, NONE
        countdownSeconds = 3,
        announceCountdown = true,
        announceWinner = true,
        showSRCallout = true,
        showPrioNotes = true,
        autoIncrementPlusOne = true,
        allowDuplicates = false,
        showGargulRollWindow = true,
    },
    softRes = {
        highlightLoot = true,
        highlightBags = true,
        reserves = {}, -- [itemKey] = { itemID, itemName, players = { { name, class, note, plus } } }
        rawImport = "",
    },
    priority = {
        entries = {}, -- [itemKey] = { itemID, itemName, note, players = {} }
        rawImport = "",
    },
    plusOne = {
        counts = {}, -- [normName] = { name, count }
        boostEnabled = false,
        boostAmount = 10,
        regulars = {}, -- [normName] = true
    },
    tradeTimers = {
        warnThreshold = 600, -- 10 minutes
        maxBars = 8,
        locked = false,
    },
    autoLoot = {
        disenchanter = "",
        sendGreensToDE = true,
        sendBluesToML = false,
        sendEpicsToML = true,
        protectRecipes = true,
        protectQuestItems = true,
        exceptions = {}, -- [itemID or lowerName] = true
    },
    autoRoll = {
        confirmBoP = false,
        rules = {}, -- [itemKey] = { name, itemID, action = "NEED"|"GREED"|"PASS"|"DE" }
    },
    hotkeys = {
        startRoll = "ALT",        -- ALT, ALT_SHIFT, CTRL_SHIFT, CTRL_ALT, NONE
        awardTarget = "ALT_SHIFT",
        disenchant = "CTRL_SHIFT",
    },
    tradeAnnounce = {
        channel = "AUTO", -- AUTO, RAID, PARTY, SAY, WHISPER, SELF
        includeItems = true,
        includeGold = true,
        includeEnchants = true,
    },
    history = {
        maxEntries = 500,
        entries = {},
    },
    roster = {
        inviteDelay = 0.35,
        autoConvertRaid = true,
        rawImport = "",
        entries = {}, -- { { name, group, role, class } }
    },
    positions = {},
}

ns.modules = {}
ns.moduleOrder = {}
ns.LEADER_ONLY_MODULES = {
    autoLoot = true,
    hotkeys = true,
    roster = true,
}
ns.state = {
    initialized = false,
    lastEffectiveMode = nil,
}

---------------------------------------------------------------------------
-- Core & XiusCore integration helpers
---------------------------------------------------------------------------

function ns.Core()
    local core = _G.XiusCore or _G.XiusUI
    if type(core) == "table" then
        return core
    end
    return nil
end

function ns.SettingsLib()
    local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if type(lib) == "table" then
        return lib
    end
    return nil
end

function ns.Log(msg, isError)
    local text = ns.L.PREFIX .. tostring(msg or "")
    if isError then
        text = "|cffFF5555" .. ns.L.PREFIX .. "|r" .. tostring(msg or "")
    end
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(text)
    end
end

function ns.InCombat()
    if not InCombatLockdown then
        return false
    end
    local ok, locked = pcall(InCombatLockdown)
    if not ok then
        return true
    end
    return locked and true or false
end

function ns.IsSecret(value)
    local core = ns.Core()
    if core and core.Hidden then
        return core:Hidden(value)
    end
    if _G.issecretvalue then
        local ok, sec = pcall(_G.issecretvalue, value)
        if ok and sec then
            return true
        end
    end
    if _G.issecrettable then
        local ok, sec = pcall(_G.issecrettable, value)
        if ok and sec then
            return true
        end
    end
    return false
end

function ns.SafeString(value, fallback)
    local core = ns.Core()
    if core and core.SafeString then
        return core:SafeString(value, fallback)
    end
    if ns.IsSecret(value) then
        return fallback
    end
    local ok, kind = pcall(type, value)
    if not ok or kind ~= "string" then
        return fallback
    end
    return value
end

function ns.SafeNumber(value, fallback)
    local core = ns.Core()
    if core and core.SafeNumber then
        return core:SafeNumber(value, fallback)
    end
    if ns.IsSecret(value) then
        return fallback
    end
    local ok, kind = pcall(type, value)
    if not ok or kind ~= "number" then
        return fallback
    end
    return value
end

function ns.SafeBool(value)
    local core = ns.Core()
    if core and core.SafeBool then
        return core:SafeBool(value)
    end
    if ns.IsSecret(value) then
        return false
    end
    return value and true or false
end

function ns.IsGroupLeaderOrAssist()
    local isLeader = UnitIsGroupLeader and ns.SafeBool(UnitIsGroupLeader("player")) or false
    if isLeader then
        return true
    end
    local isAssist = UnitIsGroupAssistant and ns.SafeBool(UnitIsGroupAssistant("player")) or false
    return isAssist
end

function ns.GetConfiguredUIMode()
    local mode = ns.db and ns.db.uiMode
    if mode == "leader" then
        return "leader"
    end
    return "raider"
end

function ns.IsAutoUIMode()
    return ns.db and ns.db.uiModeAuto == true or false
end

function ns.GetEffectiveUIMode()
    if ns.IsAutoUIMode() then
        return ns.IsGroupLeaderOrAssist() and "leader" or "raider"
    end
    return ns.GetConfiguredUIMode()
end

function ns.IsLeaderMode()
    return ns.GetEffectiveUIMode() == "leader"
end

function ns.IsRaiderMode()
    return not ns.IsLeaderMode()
end

function ns.Trim(str)
    if type(str) ~= "string" then
        return ""
    end
    return gsub(gsub(str, "^%s+", ""), "%s+$", "")
end

local function IsForeverClient()
    local camelot = _G.WOW_PROJECT_CAMELOT
    if camelot ~= nil and _G.WOW_PROJECT_ID ~= nil then
        return _G.WOW_PROJECT_ID == camelot
    end
    local consts = _G.Constants and _G.Constants.CharacterNameSeparatorConsts
    return type(consts) == "table" and consts.CHARACTERNAME_SURNAME_SEPARATOR ~= nil
end

local function SurnameSeparator()
    local consts = _G.Constants and _G.Constants.CharacterNameSeparatorConsts
    local sep = consts and ns.SafeString(consts.CHARACTERNAME_SURNAME_SEPARATOR, "") or ""
    return sep ~= "" and sep or " "
end

local function IsRealmLabel(value)
    if type(value) ~= "string" or value == "" then
        return false
    end
    local realm = GetRealmName and ns.SafeString(GetRealmName(), "") or ""
    if realm == "" then
        return false
    end
    local normVal = lower(gsub(value, "[%s%-]", ""))
    local normRealm = lower(gsub(realm, "[%s%-]", ""))
    return normRealm ~= "" and normVal == normRealm
end

function ns.UnitFullNameSafe(unit)
    if not unit or not UnitName then
        return ""
    end
    local ok, first, last = pcall(UnitName, unit)
    if not ok then
        return ""
    end
    first = ns.SafeString(first, "")
    last = ns.SafeString(last, "")
    if first == "" then
        return ""
    end
    if IsForeverClient() then
        if last ~= "" and not IsRealmLabel(last)
            and not find(first, " ", 1, true)
            and not find(first, "-", 1, true) then
            return ns.ShortName(first .. SurnameSeparator() .. last)
        end
        return ns.ShortName(first)
    end
    return ns.ShortName(first)
end

function ns.ShortName(name)
    name = ns.Trim(ns.SafeString(name, ""))
    if name == "" then
        return ""
    end
    if IsForeverClient() then
        -- Strip trailing -RealmName server label if present (e.g. "First-Last-ServerLabel" or "First Last-ServerLabel")
        local before, after = match(name, "^(.*)%-(.+)$")
        if before and before ~= "" and IsRealmLabel(after) then
            name = ns.Trim(before)
        end
        -- Convert "First-Last" into canonical "First Last" when no space is present
        if not find(name, " ", 1, true) then
            local first, last = match(name, "^([^%-]+)%-(.+)$")
            if first and first ~= "" and last and last ~= "" and not IsRealmLabel(last) then
                name = first .. SurnameSeparator() .. last
            end
        end
        return name
    end
    local short = match(name, "^([^%-]+)")
    return short or name
end

function ns.WhisperTargetName(name)
    local stored = ns.ShortName(name)
    if stored == "" then
        return ""
    end
    if IsForeverClient() then
        local first, last = match(stored, "^(%S+)%s+(.+)$")
        if first and last then
            return first .. "-" .. last
        end
    end
    return stored
end

function ns.NormName(name)
    return lower(ns.Trim(ns.ShortName(name)))
end

function ns.PlayerName()
    return ns.UnitFullNameSafe("player")
end

function ns.CharacterKey()
    local name = ns.PlayerName()
    local realm = GetRealmName and ns.SafeString(GetRealmName(), "") or ""
    if name == "" then
        return "Unknown"
    end
    if realm == "" then
        return name
    end
    return name .. "-" .. realm
end

function ns.ExtractItemID(itemLinkOrID)
    if type(itemLinkOrID) == "number" then
        return floor(itemLinkOrID)
    end
    local text = ns.SafeString(itemLinkOrID, "")
    if text == "" then
        return nil
    end
    local direct = tonumber(text)
    if direct then
        return floor(direct)
    end
    local id = match(text, "item:(%d+)")
    if id then
        return tonumber(id)
    end
    return nil
end

function ns.ExtractItemName(itemLink)
    local text = ns.SafeString(itemLink, "")
    if text == "" then
        return ""
    end
    local bracketed = match(text, "%[(.-)%]")
    if bracketed and bracketed ~= "" then
        return bracketed
    end
    return ns.Trim(text)
end

function ns.ItemKey(itemLinkOrID, itemName)
    local id = ns.ExtractItemID(itemLinkOrID)
    if id then
        return "id:" .. tostring(id)
    end
    local name = itemName or ns.ExtractItemName(itemLinkOrID)
    name = lower(ns.Trim(name))
    if name ~= "" then
        return "name:" .. name
    end
    return nil
end

function ns.GetItemInfoSafe(itemRef)
    if C_Item and C_Item.GetItemInfo then
        local ok, name, link, quality, ilvl, minLvl, itemType, itemSubType, stackCount, equipLoc, icon, sellPrice, classID, subClassID, bindType = pcall(C_Item.GetItemInfo, itemRef)
        if ok and name then
            return name, link, quality, ilvl, minLvl, itemType, itemSubType, stackCount, equipLoc, icon, sellPrice, classID, subClassID, bindType
        end
    end
    local legacyGet = _G.GetItemInfo
    if type(legacyGet) == "function" then
        local ok, name, link, quality, ilvl, minLvl, itemType, itemSubType, stackCount, equipLoc, icon, sellPrice, classID, subClassID, bindType = pcall(legacyGet, itemRef)
        if ok and name then
            return name, link, quality, ilvl, minLvl, itemType, itemSubType, stackCount, equipLoc, icon, sellPrice, classID, subClassID, bindType
        end
    end
    return nil
end

function ns.FormatMoney(copper)
    copper = floor(tonumber(copper) or 0)
    if copper <= 0 then
        return "0c"
    end
    local g = floor(copper / 10000)
    local s = floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then insert(parts, g .. "g") end
    if s > 0 then insert(parts, s .. "s") end
    if c > 0 or #parts == 0 then insert(parts, c .. "c") end
    return concat(parts, " ")
end

function ns.FormatTimeShort(seconds)
    seconds = floor(tonumber(seconds) or 0)
    if seconds < 0 then
        seconds = 0
    end
    local hrs = floor(seconds / 3600)
    local mins = floor((seconds % 3600) / 60)
    local secs = seconds % 60
    if hrs > 0 then
        return format("%dh %02dm", hrs, mins)
    elseif mins > 0 then
        return format("%dm %02ds", mins, secs)
    end
    return format("%ds", secs)
end

function ns.CurrentZone()
    local z = GetRealZoneText and ns.SafeString(GetRealZoneText(), "") or ""
    if z == "" then
        return "Unknown"
    end
    return z
end

function ns.Timestamp()
    if date then
        return date("%Y-%m-%d %H:%M:%S")
    end
    return tostring(time and time() or 0)
end

---------------------------------------------------------------------------
-- Loot method & chat announcement helpers
---------------------------------------------------------------------------

function ns.IsMasterLooter()
    local method, mlParty, mlRaid
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        local ok, m, p, r = pcall(C_PartyInfo.GetLootMethod)
        if ok then
            method, mlParty, mlRaid = m, p, r
        end
    elseif _G.GetLootMethod then
        local ok, m, p, r = pcall(_G.GetLootMethod)
        if ok then
            method, mlParty, mlRaid = m, p, r
        end
    end
    local mlEnum = Enum and Enum.LootMethod and Enum.LootMethod.Masterlooter
    local isMLMethod = (method == "master") or (mlEnum ~= nil and method == mlEnum) or (method == 2)
    if not isMLMethod then
        return false
    end
    if mlParty == 0 then
        return true
    end
    if mlRaid and IsInRaid and IsInRaid() then
        local unitName = ns.UnitFullNameSafe("raid" .. tostring(mlRaid))
        if unitName ~= "" and ns.NormName(unitName) == ns.NormName(ns.PlayerName()) then
            return true
        end
    end
    return false
end

function ns.ResolveChatChannel(pref)
    pref = pref or "AUTO"
    if pref == "NONE" or pref == "SELF" then
        return pref
    end
    local inRaid = IsInRaid and IsInRaid()
    local inGroup = IsInGroup and IsInGroup()
    local canRW = inRaid and ((UnitIsGroupLeader and UnitIsGroupLeader("player")) or (UnitIsGroupAssistant and UnitIsGroupAssistant("player")))

    if pref == "AUTO" then
        if canRW then
            return "RAID_WARNING"
        elseif inRaid then
            return "RAID"
        elseif inGroup then
            return "PARTY"
        end
        return "SELF"
    end
    if pref == "RAID_WARNING" then
        if canRW then return "RAID_WARNING" end
        if inRaid then return "RAID" end
        if inGroup then return "PARTY" end
        return "SELF"
    end
    if pref == "RAID" then
        if inRaid then return "RAID" end
        if inGroup then return "PARTY" end
        return "SELF"
    end
    if pref == "PARTY" then
        if inGroup then return "PARTY" end
        return "SELF"
    end
    return pref
end

function ns.SendChat(msg, channelPref, whisperTarget)
    msg = ns.SafeString(msg, "")
    if msg == "" then
        return
    end
    local ch = ns.ResolveChatChannel(channelPref)
    if ch == "NONE" then
        return
    end
    if ch == "SELF" then
        ns.Log(msg)
        return
    end
    if ch == "WHISPER" then
        local target = ns.WhisperTargetName(whisperTarget)
        if target == "" then
            ns.Log(msg)
            return
        end
        if C_ChatInfo and C_ChatInfo.SendChatMessage then
            pcall(C_ChatInfo.SendChatMessage, msg, "WHISPER", nil, target)
        elseif _G.SendChatMessage then
            pcall(_G.SendChatMessage, msg, "WHISPER", nil, target)
        end
        return
    end
    if C_ChatInfo and C_ChatInfo.SendChatMessage then
        pcall(C_ChatInfo.SendChatMessage, msg, ch)
    elseif _G.SendChatMessage then
        pcall(_G.SendChatMessage, msg, ch)
    end
end

---------------------------------------------------------------------------
-- SavedVariables management (account-wide + per-character)
---------------------------------------------------------------------------

local function DeepCopy(src, seen)
    if type(src) ~= "table" then
        return src
    end
    seen = seen or {}
    if seen[src] then
        return seen[src]
    end
    local dst = {}
    seen[src] = dst
    for k, v in pairs(src) do
        dst[k] = DeepCopy(v, seen)
    end
    return dst
end

local function ApplyDefaults(target, defaults)
    if type(target) ~= "table" then
        target = {}
    end
    for k, v in pairs(defaults) do
        if target[k] == nil then
            target[k] = DeepCopy(v)
        elseif type(v) == "table" and type(target[k]) == "table" then
            if next(v) ~= nil then
                ApplyDefaults(target[k], v)
            end
        end
    end
    return target
end

function ns.InitDB()
    if type(_G.XiusLootDB) ~= "table" then
        _G.XiusLootDB = {}
    end
    if type(_G.XiusLootCharDB) ~= "table" then
        _G.XiusLootCharDB = {}
    end
    ApplyDefaults(_G.XiusLootDB, ns.DEFAULTS)
    ApplyDefaults(_G.XiusLootCharDB, ns.DEFAULTS)
    if ns.IsPerCharacterProfile() then
        ns.db = _G.XiusLootCharDB
    else
        ns.db = _G.XiusLootDB
    end
end

function ns.IsPerCharacterProfile()
    local core = ns.Core()
    if core and type(core.ProfileMode) == "function" then
        local ok, mode = pcall(core.ProfileMode, core)
        if ok and type(mode) == "string" then
            return mode == "character"
        end
    end
    local lib = ns.SettingsLib()
    if lib and type(lib.profileMode) == "string" then
        return lib.profileMode == "character"
    end
    return type(_G.XiusLootCharDB) == "table" and _G.XiusLootCharDB.useCharacterProfile == true
end

function ns.SyncProfileFromCore()
    if type(_G.XiusLootDB) ~= "table" then
        _G.XiusLootDB = {}
    end
    if type(_G.XiusLootCharDB) ~= "table" then
        _G.XiusLootCharDB = {}
    end
    local perChar = ns.IsPerCharacterProfile()
    local target = perChar and _G.XiusLootCharDB or _G.XiusLootDB
    ApplyDefaults(target, ns.DEFAULTS)
    if ns.db ~= target then
        ns.db = target
        ns.ApplyUIMode()
        if ns.UI and ns.UI.RefreshAll then
            ns.UI.RefreshAll()
        end
    end
end

local coreProfileHooked = false

function ns.HookCoreProfiles()
    if coreProfileHooked then
        return
    end
    local core = ns.Core()
    if not core then
        return
    end
    coreProfileHooked = true
    if type(core.SwitchProfile) == "function" and type(_G.hooksecurefunc) == "function" then
        _G.hooksecurefunc(core, "SwitchProfile", function()
            ns.SyncProfileFromCore()
        end)
    end
end

function ns.ResetDefaults()
    local target = ns.db or _G.XiusLootDB
    if type(target) ~= "table" then
        return
    end
    local keepCharFlag = target.useCharacterProfile
    for k in pairs(target) do
        target[k] = nil
    end
    ApplyDefaults(target, ns.DEFAULTS)
    if keepCharFlag ~= nil then
        target.useCharacterProfile = keepCharFlag
    end
    ns.ApplyUIMode()
    if ns.UI and ns.UI.RefreshAll then
        ns.UI.RefreshAll()
    end
end

---------------------------------------------------------------------------
-- Module registry & zero-event lifecycle
---------------------------------------------------------------------------

function ns.RegisterModule(key, mod)
    if type(key) ~= "string" or key == "" or type(mod) ~= "table" then
        return
    end
    mod.key = key
    mod.enabled = false
    if not ns.modules[key] then
        ns.moduleOrder[#ns.moduleOrder + 1] = key
    end
    ns.modules[key] = mod
end

function ns.IsModuleEnabled(key)
    local db = ns.db
    if not db or type(db.modules) ~= "table" then
        return false
    end
    return db.modules[key] == true
end

function ns.IsModuleActive(key)
    if not ns.IsModuleEnabled(key) then
        return false
    end
    if ns.LEADER_ONLY_MODULES[key] and not ns.IsLeaderMode() then
        return false
    end
    return true
end

function ns.SetModuleEnabled(key, enabled)
    if not ns.db then
        return
    end
    ns.db.modules[key] = enabled and true or false
    local mod = ns.modules[key]
    if not mod then
        return
    end
    local want = ns.IsModuleActive(key)
    if want and not mod.enabled then
        mod.enabled = true
        if type(mod.OnEnable) == "function" then
            pcall(mod.OnEnable, mod)
        end
    elseif (not want) and mod.enabled then
        mod.enabled = false
        if type(mod.OnDisable) == "function" then
            pcall(mod.OnDisable, mod)
        end
    end
    if key == "rollTracker" and ns.RollPopup and ns.RollPopup.ApplyState then
        ns.RollPopup.ApplyState()
    end
end

function ns.ApplyAllModules()
    for i = 1, #ns.moduleOrder do
        local key = ns.moduleOrder[i]
        local mod = ns.modules[key]
        if mod then
            local want = ns.IsModuleActive(key)
            if want and not mod.enabled then
                mod.enabled = true
                if type(mod.OnEnable) == "function" then
                    pcall(mod.OnEnable, mod)
                end
            elseif (not want) and mod.enabled then
                mod.enabled = false
                if type(mod.OnDisable) == "function" then
                    pcall(mod.OnDisable, mod)
                end
            end
        end
    end
    if ns.RollPopup and ns.RollPopup.ApplyState then
        ns.RollPopup.ApplyState()
    end
end

local modeFrame = CreateFrame("Frame")
local function OnRosterModeCheck()
    if ns.IsAutoUIMode() then
        local effective = ns.GetEffectiveUIMode()
        if effective ~= ns.state.lastEffectiveMode then
            ns.ApplyUIMode()
        end
    end
end

modeFrame:SetScript("OnEvent", function(_, event)
    if event == "GROUP_ROSTER_UPDATE" then
        OnRosterModeCheck()
    end
end)

function ns.ApplyUIMode()
    local core = ns.Core()
    if ns.IsAutoUIMode() then
        if core and core.RegisterCallback then
            modeFrame:UnregisterAllEvents()
            core:RegisterCallback("XIUS_ROSTER_UPDATED", "XiusLoot_Mode", OnRosterModeCheck)
        else
            modeFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
        end
    else
        modeFrame:UnregisterAllEvents()
        if core and core.UnregisterCallback then
            core:UnregisterCallback("XIUS_ROSTER_UPDATED", "XiusLoot_Mode")
        end
    end

    ns.state.lastEffectiveMode = ns.GetEffectiveUIMode()
    ns.ApplyAllModules()

    if ns.UI and ns.UI.ApplyUIMode then
        ns.UI.ApplyUIMode()
    end
    if ns.Settings and ns.Settings.ApplyUIMode then
        ns.Settings.ApplyUIMode()
    end
end

function ns.SetUIMode(mode)
    if not ns.db then
        return
    end
    ns.db.uiMode = (mode == "leader") and "leader" or "raider"
    ns.db.uiModeAuto = false
    ns.ApplyUIMode()
end

function ns.SetAutoUIMode(enabled)
    if not ns.db then
        return
    end
    ns.db.uiModeAuto = enabled and true or false
    ns.ApplyUIMode()
end

---------------------------------------------------------------------------
-- Slash command dispatcher (/xloot)
---------------------------------------------------------------------------

function ns.HandleSlash(msg)
    local raw = ns.Trim(msg)
    local cmd, rest = match(raw, "^(%S+)%s*(.*)$")
    cmd = lower(cmd or "")
    rest = ns.Trim(rest or "")

    if cmd == "" or cmd == "config" or cmd == "options" or cmd == "settings" then
        if ns.Settings and ns.Settings.Open then
            ns.Settings.Open()
        end
        return
    end

    if cmd == "roll" or cmd == "r" then
        if not ns.IsModuleEnabled("rollTracker") then
            ns.Log("Roll Tracker module is disabled. Enable it in Xius Loot settings.", true)
            return
        end
        if rest ~= "" then
            if ns.RollTracker and ns.RollTracker.StartRoll then
                ns.RollTracker.StartRoll(rest)
            end
        else
            if ns.UI and ns.UI.ToggleRollWindow then
                ns.UI.ToggleRollWindow()
            end
        end
        return
    end

    if cmd == "testroll" then
        if ns.RollPopup and ns.RollPopup.TestPrompt then
            ns.RollPopup.TestPrompt(rest)
        end
        return
    end

    if cmd == "cancel" then
        if ns.RollTracker and ns.RollTracker.CancelRoll then
            ns.RollTracker.CancelRoll()
        end
        return
    end

    if cmd == "sr" or cmd == "softres" then
        if ns.UI and ns.UI.OpenImportDialog then
            ns.UI.OpenImportDialog("softres")
        end
        return
    end

    if cmd == "prio" or cmd == "priority" or cmd == "wishlist" then
        if ns.UI and ns.UI.OpenImportDialog then
            ns.UI.OpenImportDialog("priority")
        end
        return
    end

    if cmd == "plusone" or cmd == "+1" or cmd == "p1" then
        if rest == "reset" then
            if ns.PlusOne and ns.PlusOne.ResetSession then
                ns.PlusOne.ResetSession()
            end
        elseif ns.Settings and ns.Settings.Open then
            ns.Settings.Open("plusone")
        end
        return
    end

    if cmd == "timers" or cmd == "trade" then
        if ns.TradeTimers and ns.TradeTimers.ScanBags then
            ns.TradeTimers.ScanBags(true)
        end
        if ns.UI and ns.UI.ToggleTradeTimers then
            ns.UI.ToggleTradeTimers()
        end
        return
    end

    if cmd == "history" or cmd == "export" then
        if ns.UI and ns.UI.OpenExportDialog then
            ns.UI.OpenExportDialog("csv")
        end
        return
    end

    if cmd == "roster" or cmd == "invite" then
        if ns.UI and ns.UI.OpenImportDialog then
            ns.UI.OpenImportDialog("roster")
        end
        return
    end

    if cmd == "sort" then
        if ns.Roster and ns.Roster.SortGroups then
            ns.Roster.SortGroups()
        end
        return
    end

    if cmd == "browse" or cmd == "browser" or cmd == "loot" then
        if ns.Browser and ns.Browser.Open then
            ns.Browser.Open(rest ~= "" and rest or nil)
        end
        return
    end

    if cmd == "dist" or cmd == "distribution" then
        if ns.Browser and ns.Browser.OpenDistribution then
            ns.Browser.OpenDistribution()
        end
        return
    end

    if cmd == "mode" then
        local m = lower(rest)
        if m == "leader" or m == "rl" then
            ns.SetUIMode("leader")
            ns.Log("Interface Mode set to Raid Leader.")
        elseif m == "raider" then
            ns.SetUIMode("raider")
            ns.Log("Interface Mode set to Raider.")
        elseif m == "auto" then
            ns.SetAutoUIMode(true)
            ns.Log("Interface Mode set to Auto (" .. ns.GetEffectiveUIMode() .. ").")
        else
            ns.Log("Current Interface Mode: " .. ns.GetEffectiveUIMode() .. (ns.IsAutoUIMode() and " (Auto)" or " (Manual)") .. ". Use /xloot mode raider|leader|auto")
        end
        return
    end

    ns.Log("Commands: /xloot (options), /xloot browse [category], /xloot dist, /xloot mode [raider|leader|auto], /xloot roll [item], /xloot cancel, /xloot sr, /xloot prio, /xloot +1 [reset], /xloot timers, /xloot history, /xloot roster, /xloot sort. Dungeon maps and loot tables are on the Xius Dungeons map tab.")
end

---------------------------------------------------------------------------
-- Bootstrap event frame
---------------------------------------------------------------------------

local bootFrame = CreateFrame("Frame")
bootFrame:RegisterEvent("ADDON_LOADED")
bootFrame:RegisterEvent("PLAYER_LOGIN")
bootFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == addonName then
            ns.InitDB()
            if ns.Settings and ns.Settings.Setup then
                ns.Settings.Setup()
            end
            self:UnregisterEvent("ADDON_LOADED")
        end
    elseif event == "PLAYER_LOGIN" then
        if not ns.db then
            ns.InitDB()
        end
        ns.HookCoreProfiles()
        ns.SyncProfileFromCore()
        if ns.Settings and ns.Settings.Setup then
            ns.Settings.Setup()
        end
        if ns.UI and ns.UI.Init then
            ns.UI.Init()
        end
        ns.ApplyUIMode()
        ns.state.initialized = true
        self:UnregisterEvent("PLAYER_LOGIN")
    end
end)

-- Register /xloot cleanly without overwriting any existing SLASH_ entries
if not _G.SlashCmdList["XIUSLOOT"] then
    _G.SLASH_XIUSLOOT1 = "/xloot"
    _G.SLASH_XIUSLOOT2 = "/xiusloot"
    _G.SlashCmdList["XIUSLOOT"] = function(msg)
        ns.HandleSlash(msg)
    end
end

---------------------------------------------------------------------------
-- Public Suite API (_G.XiusLoot) for XiusMaps & XiusCore
---------------------------------------------------------------------------

local PublicAPI = _G.XiusLoot or {}
_G.XiusLoot = PublicAPI

function PublicAPI:IsPerCharacterProfile()
    return ns.IsPerCharacterProfile and ns.IsPerCharacterProfile() or false
end

function PublicAPI.IsModuleEnabled(key)
    return ns.IsModuleEnabled and ns.IsModuleEnabled(key) == true
end

function PublicAPI:OpenBoss(instanceID, bossID, fallbackMeta)
    if ns.Browser and ns.Browser.OpenBoss then
        ns.Browser.OpenBoss(instanceID, bossID, fallbackMeta)
    end
end

function PublicAPI:OpenBrowser(category, instanceID, bossID)
    if ns.Browser and ns.Browser.Open then
        ns.Browser.Open(category, instanceID, bossID)
    end
end

function PublicAPI:OpenDistribution()
    if ns.Browser and ns.Browser.OpenDistribution then
        ns.Browser.OpenDistribution()
    elseif ns.UI and ns.UI.ShowRollWindow then
        ns.UI.ShowRollWindow()
    end
end

function PublicAPI:GetBossLoot()
    return nil
end

function PublicAPI:GetCategories()
    return {}
end

function PublicAPI:GetInstances()
    return {}
end

function PublicAPI:GetBosses()
    return {}
end

function PublicAPI:RegisterExternalSource()
end

function PublicAPI:MountInto(parentFrame, opts)
    if ns.Browser and ns.Browser.MountInto then
        return ns.Browser.MountInto(parentFrame, opts)
    end
    return false
end

function PublicAPI:Unmount()
    if ns.Browser and ns.Browser.Unmount then
        ns.Browser.Unmount()
    end
end

function PublicAPI:IsMounted()
    if ns.Browser and ns.Browser.IsMounted then
        return ns.Browser.IsMounted()
    end
    return false
end

function PublicAPI:RegisterMapHost(hostApi)
    if ns.Browser and ns.Browser.RegisterMapHost then
        ns.Browser.RegisterMapHost(hostApi)
    end
end
