--[[
    Xius Loot  -  Auto-Rolling Rules
    Searchable item rule list that automatically rolls Need, Greed, Pass, or Disenchant
    on configured items when group loot rolls start.
]]

local _, ns = ...

local type = type
local pairs = pairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local lower = string.lower
local find = string.find
local insert = table.insert
local sort = table.sort

local CreateFrame = CreateFrame

local AR = {}
ns.AutoRoll = AR

local eventFrame = CreateFrame("Frame")

local ACTION_TO_ROLL = {
    PASS = 0,
    NEED = 1,
    GREED = 2,
    DE = 3,
}

local function DB()
    return ns.db and ns.db.autoRoll or nil
end

function AR.AddRule(itemInput, action)
    local db = DB()
    if not db then
        return false
    end
    db.rules = db.rules or {}
    action = ACTION_TO_ROLL[action] and action or "GREED"

    local id = ns.ExtractItemID(itemInput)
    local name = ns.ExtractItemName(itemInput)
    if id and (name == "" or tostring(id) == name) then
        name = ns.GetItemInfoSafe(id) or ("Item #" .. tostring(id))
    end
    local key = ns.ItemKey(id or itemInput, name)
    if not key then
        return false
    end

    db.rules[key] = {
        key = key,
        itemID = id,
        name = name ~= "" and name or tostring(itemInput),
        action = action,
    }
    ns.Log("Auto-Roll rule added: " .. db.rules[key].name .. " -> " .. action)
    return true
end

function AR.RemoveRule(key)
    local db = DB()
    if not db or type(db.rules) ~= "table" then
        return false
    end
    if db.rules[key] then
        db.rules[key] = nil
        return true
    end
    return false
end

function AR.GetRules(searchFilter)
    local db = DB()
    local out = {}
    if not db or type(db.rules) ~= "table" then
        return out
    end
    local q = lower(ns.Trim(searchFilter or ""))
    for key, rule in pairs(db.rules) do
        if type(rule) == "table" then
            local matchQ = (q == "")
                or (rule.name and find(lower(rule.name), q, 1, true))
                or (rule.itemID and find(tostring(rule.itemID), q, 1, true))
                or (rule.action and find(lower(rule.action), q, 1, true))
            if matchQ then
                insert(out, {
                    key = key,
                    itemID = rule.itemID,
                    name = rule.name or key,
                    action = rule.action or "GREED",
                })
            end
        end
    end
    sort(out, function(a, b)
        return lower(a.name) < lower(b.name)
    end)
    return out
end

function AR.FindRule(itemLink, itemName)
    local db = DB()
    if not db or type(db.rules) ~= "table" then
        return nil
    end
    local id = ns.ExtractItemID(itemLink)
    if id and db.rules["id:" .. tostring(id)] then
        return db.rules["id:" .. tostring(id)]
    end
    local lowName = lower(ns.Trim(itemName or ns.ExtractItemName(itemLink)))
    if lowName ~= "" then
        if db.rules["name:" .. lowName] then
            return db.rules["name:" .. lowName]
        end
        for _, rule in pairs(db.rules) do
            if rule.name and lower(rule.name) == lowName then
                return rule
            end
        end
    end
    return nil
end

local function OnStartLootRoll(rollID)
    if not AR.enabled or not rollID then
        return
    end
    local getRollInfo = _G.GetLootRollItemInfo
    local getRollLink = _G.GetLootRollItemLink
    local rollOnLoot = _G.RollOnLoot
    if type(getRollInfo) ~= "function" or type(rollOnLoot) ~= "function" then
        return
    end

    local okInfo, _, name, _, _, _, canNeed, canGreed, canDE = pcall(getRollInfo, rollID)
    if not okInfo then
        return
    end
    local link = type(getRollLink) == "function" and select(2, pcall(getRollLink, rollID)) or nil
    local rule = AR.FindRule(link, name)
    if not rule then
        return
    end

    local rollType = ACTION_TO_ROLL[rule.action]
    if rollType == nil then
        return
    end
    if rollType == 1 and not canNeed then
        return
    elseif rollType == 2 and not canGreed then
        return
    elseif rollType == 3 and not canDE then
        if canGreed then
            rollType = 2
        else
            return
        end
    end

    local okRoll = pcall(rollOnLoot, rollID, rollType)
    if okRoll then
        ns.Log("Auto-Rolled " .. rule.action .. " on " .. (link or name or "item") .. ".")
    end
end

local function OnConfirmLootRoll(rollID, rollType)
    if not AR.enabled then
        return
    end
    local db = DB()
    if not db or not db.confirmBoP then
        return
    end
    local confirmFn = _G.ConfirmLootRoll
    if type(confirmFn) == "function" then
        pcall(confirmFn, rollID, rollType)
    end
end

eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if not AR.enabled then
        return
    end
    if event == "START_LOOT_ROLL" then
        OnStartLootRoll(arg1)
    elseif event == "CONFIRM_LOOT_ROLL" then
        OnConfirmLootRoll(arg1, arg2)
    end
end)

function AR:OnEnable()
    eventFrame:RegisterEvent("START_LOOT_ROLL")
    eventFrame:RegisterEvent("CONFIRM_LOOT_ROLL")
end

function AR:OnDisable()
    eventFrame:UnregisterAllEvents()
end

ns.RegisterModule("autoRoll", AR)
