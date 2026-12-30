--[[
    Xius Loot  -  Auto-Looting Rules (Master Loot Distribution)
    Rule-based Master Loot automation: sends greens to designated Disenchanter,
    rares/epics to Master Looter (self), while protecting recipes, quest items,
    and user-configured exceptions.
]]

local _, ns = ...

local type = type
local pairs = pairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local lower = string.lower
local gmatch = string.gmatch
local insert = table.insert
local sort = table.sort
local concat = table.concat

local CreateFrame = CreateFrame

local AL = {}
ns.AutoLoot = AL

local eventFrame = CreateFrame("Frame")
local ITEM_CLASS_RECIPE = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9
local ITEM_CLASS_QUEST = (Enum and Enum.ItemClass and Enum.ItemClass.Questitem) or 12

local function DB()
    return ns.db and ns.db.autoLoot or nil
end

function AL.IsException(itemID, itemName)
    local db = DB()
    if not db or type(db.exceptions) ~= "table" then
        return false
    end
    if itemID and db.exceptions[tostring(itemID)] then
        return true
    end
    local low = lower(ns.Trim(itemName or ""))
    if low ~= "" and db.exceptions[low] then
        return true
    end
    return false
end

function AL.SetExceptionsFromString(text)
    local db = DB()
    if not db then
        return 0
    end
    local map = {}
    local count = 0
    for token in gmatch(tostring(text or ""), "[^,;\r\n]+") do
        local clean = lower(ns.Trim(token))
        if clean ~= "" and not map[clean] then
            map[clean] = true
            count = count + 1
        end
    end
    db.exceptions = map
    return count
end

function AL.GetExceptionsString()
    local db = DB()
    if not db or type(db.exceptions) ~= "table" then
        return ""
    end
    local out = {}
    for k in pairs(db.exceptions) do
        insert(out, k)
    end
    sort(out)
    return concat(out, ", ")
end

local function FindMasterLootCandidate(slot, targetName)
    local getCand = _G.GetMasterLootCandidate
    if type(getCand) ~= "function" then
        return nil
    end
    local targetNorm = ns.NormName(targetName)
    if targetNorm == "" then
        return nil
    end
    for i = 1, 40 do
        local ok, cand = pcall(getCand, slot, i)
        if ok and cand and ns.NormName(cand) == targetNorm then
            return i
        end
    end
    return nil
end

local function ProcessMasterLoot()
    if not AL.enabled or ns.InCombat() then
        return
    end
    if not ns.IsMasterLooter() then
        return
    end
    local db = DB()
    if not db then
        return
    end

    local getNum = _G.GetNumLootItems
    local getInfo = _G.GetLootSlotInfo
    local getLink = _G.GetLootSlotLink
    local giveML = _G.GiveMasterLoot
    if type(getNum) ~= "function" or type(getInfo) ~= "function" or type(getLink) ~= "function" or type(giveML) ~= "function" then
        return
    end

    local num = getNum() or 0
    local selfName = ns.PlayerName()
    local deName = ns.ShortName(ns.Trim(db.disenchanter or ""))

    for slot = 1, num do
        local okInfo, _, _, _, _, quality, locked, isQuestItem = pcall(getInfo, slot)
        local okLink, link = pcall(getLink, slot)
        if okInfo and okLink and link and not locked then
            local itemID = ns.ExtractItemID(link)
            local itemName, _, _, _, _, _, _, _, _, _, _, classID = ns.GetItemInfoSafe(link)
            itemName = itemName or ns.ExtractItemName(link)

            local skip = false
            if db.protectQuestItems ~= false and (isQuestItem or classID == ITEM_CLASS_QUEST) then
                skip = true
            elseif db.protectRecipes ~= false and classID == ITEM_CLASS_RECIPE then
                skip = true
            elseif AL.IsException(itemID, itemName) then
                skip = true
            end

            if not skip then
                local recipient, specTag
                if quality == 2 and db.sendGreensToDE and deName ~= "" then
                    recipient = deName
                    specTag = "DE"
                elseif quality == 3 and db.sendBluesToML and selfName ~= "" then
                    recipient = selfName
                    specTag = "AUTO"
                elseif quality and quality >= 4 and db.sendEpicsToML and selfName ~= "" then
                    recipient = selfName
                    specTag = "AUTO"
                end

                if recipient then
                    local candIdx = FindMasterLootCandidate(slot, recipient)
                    if candIdx then
                        local okGive = pcall(giveML, slot, candIdx)
                        if okGive then
                            ns.Log("Auto-looted " .. link .. " -> " .. recipient .. " (" .. specTag .. ").")
                            if ns.History and ns.IsModuleEnabled("history") then
                                ns.History.Record({
                                    itemLink = link,
                                    itemID = itemID,
                                    itemName = itemName,
                                    winner = recipient,
                                    spec = specTag,
                                    roll = 0,
                                    zone = ns.CurrentZone(),
                                })
                            end
                        end
                    end
                end
            end
        end
    end
end

eventFrame:SetScript("OnEvent", function(_, event)
    if not AL.enabled then
        return
    end
    if event == "LOOT_OPENED" or event == "LOOT_READY" then
        ProcessMasterLoot()
    end
end)

function AL:OnEnable()
    eventFrame:RegisterEvent("LOOT_OPENED")
    eventFrame:RegisterEvent("LOOT_READY")
end

function AL:OnDisable()
    eventFrame:UnregisterAllEvents()
end

ns.RegisterModule("autoLoot", AL)
