--[[
    Xius Loot  -  Plus-One (+1) & Boosted Rolls
    Tracks MS > OS +1 session counts per player and optional roll bonuses for regulars.
]]

local _, ns = ...

local type = type
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local lower = string.lower
local gmatch = string.gmatch
local insert = table.insert
local sort = table.sort
local concat = table.concat

local PlusOne = {}
ns.PlusOne = PlusOne

local function DB()
    return ns.db and ns.db.plusOne or nil
end

function PlusOne.GetCount(playerName)
    if not ns.IsModuleEnabled("plusOne") then
        return 0
    end
    local db = DB()
    if not db or type(db.counts) ~= "table" then
        return 0
    end
    local norm = ns.NormName(playerName)
    local row = db.counts[norm]
    return row and (tonumber(row.count) or 0) or 0
end

function PlusOne.SetCount(playerName, value)
    local db = DB()
    if not db then
        return 0
    end
    db.counts = db.counts or {}
    local short = ns.ShortName(ns.Trim(playerName or ""))
    if short == "" then
        return 0
    end
    local norm = lower(short)
    local count = tonumber(value) or 0
    if count < 0 then
        count = 0
    end
    if count == 0 then
        db.counts[norm] = nil
    else
        db.counts[norm] = { name = short, count = count }
    end
    return count
end

function PlusOne.Adjust(playerName, delta)
    local current = PlusOne.GetCount(playerName)
    return PlusOne.SetCount(playerName, current + (tonumber(delta) or 0))
end

function PlusOne.ResetSession()
    local db = DB()
    if db then
        db.counts = {}
    end
    ns.Log("Plus-One (+1) session counts reset.")
end

function PlusOne.GetAllCounts()
    local db = DB()
    local list = {}
    if db and type(db.counts) == "table" then
        for _, row in pairs(db.counts) do
            if row and (row.count or 0) > 0 then
                insert(list, { name = row.name, count = row.count })
            end
        end
    end
    sort(list, function(a, b)
        if a.count ~= b.count then
            return a.count > b.count
        end
        return a.name < b.name
    end)
    return list
end

---------------------------------------------------------------------------
-- Boosted Rolls for Regulars
---------------------------------------------------------------------------

function PlusOne.IsRegular(playerName)
    local db = DB()
    if not db or type(db.regulars) ~= "table" then
        return false
    end
    local norm = ns.NormName(playerName)
    return db.regulars[norm] == true
end

function PlusOne.GetRollBonus(playerName)
    if not ns.IsModuleEnabled("plusOne") then
        return 0
    end
    local db = DB()
    if not db or not db.boostEnabled then
        return 0
    end
    if PlusOne.IsRegular(playerName) then
        return tonumber(db.boostAmount) or 0
    end
    return 0
end

function PlusOne.SetRegularsFromString(text)
    local db = DB()
    if not db then
        return 0
    end
    local map = {}
    local count = 0
    for token in gmatch(tostring(text or ""), "[^,;\r\n]+") do
        local norm = ns.NormName(token)
        if norm ~= "" and not map[norm] then
            map[norm] = true
            count = count + 1
        end
    end
    db.regulars = map
    return count
end

function PlusOne.GetRegularsString()
    local db = DB()
    if not db or type(db.regulars) ~= "table" then
        return ""
    end
    local list = {}
    for norm in pairs(db.regulars) do
        insert(list, norm)
    end
    sort(list)
    return concat(list, ", ")
end

-- Pure state module: registers zero events.
function PlusOne:OnEnable() end
function PlusOne:OnDisable() end

ns.RegisterModule("plusOne", PlusOne)
