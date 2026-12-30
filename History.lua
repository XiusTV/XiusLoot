--[[
    Xius Loot  -  Loot History & Export
    Timestamped log of awarded items, winners, specs (MS/OS/SR/DE/AUTO),
    rolls, and raid zone with CSV and plain-text export.
]]

local _, ns = ...

local type = type
local tostring = tostring
local tonumber = tonumber
local lower = string.lower
local gsub = string.gsub
local find = string.find
local format = string.format
local insert = table.insert
local remove = table.remove
local concat = table.concat

local Hist = {}
ns.History = Hist

local function DB()
    return ns.db and ns.db.history or nil
end

function Hist.Record(entry)
    if not ns.IsModuleEnabled("history") then
        return
    end
    local db = DB()
    if not db or type(entry) ~= "table" then
        return
    end
    db.entries = db.entries or {}

    local row = {
        timestamp = entry.timestamp or ns.Timestamp(),
        itemLink = entry.itemLink or "",
        itemID = entry.itemID or ns.ExtractItemID(entry.itemLink) or 0,
        itemName = entry.itemName or ns.ExtractItemName(entry.itemLink) or "Unknown",
        winner = ns.ShortName(entry.winner or "Unknown"),
        spec = entry.spec or "MS",
        roll = tonumber(entry.roll) or 0,
        zone = entry.zone or ns.CurrentZone(),
    }

    insert(db.entries, 1, row)
    local cap = tonumber(db.maxEntries) or 500
    while #db.entries > cap do
        remove(db.entries)
    end
end

function Hist.GetEntries(filterText, limit)
    local db = DB()
    local out = {}
    if not db or type(db.entries) ~= "table" then
        return out
    end
    local q = lower(ns.Trim(filterText or ""))
    local maxN = tonumber(limit) or #db.entries
    for i = 1, #db.entries do
        local row = db.entries[i]
        if type(row) == "table" then
            local ok = (q == "")
                or find(lower(row.itemName or ""), q, 1, true)
                or find(lower(row.winner or ""), q, 1, true)
                or find(lower(row.spec or ""), q, 1, true)
                or find(lower(row.zone or ""), q, 1, true)
            if ok then
                insert(out, row)
                if #out >= maxN then
                    break
                end
            end
        end
    end
    return out
end

function Hist.GetCount()
    local db = DB()
    if not db or type(db.entries) ~= "table" then
        return 0
    end
    return #db.entries
end

function Hist.Clear()
    local db = DB()
    if db then
        db.entries = {}
    end
    ns.Log("Loot history cleared.")
end

local function EscapeCSV(str)
    str = tostring(str or "")
    if find(str, '[,"\r\n]') then
        return '"' .. gsub(str, '"', '""') .. '"'
    end
    return str
end

function Hist.ExportCSV(filterText)
    local rows = Hist.GetEntries(filterText)
    local lines = { "Timestamp,ItemID,ItemName,Winner,Spec,Roll,Zone" }
    for i = 1, #rows do
        local r = rows[i]
        insert(lines, concat({
            EscapeCSV(r.timestamp),
            tostring(r.itemID or 0),
            EscapeCSV(r.itemName),
            EscapeCSV(r.winner),
            EscapeCSV(r.spec),
            tostring(r.roll or 0),
            EscapeCSV(r.zone),
        }, ","))
    end
    return concat(lines, "\n")
end

function Hist.ExportText(filterText)
    local rows = Hist.GetEntries(filterText)
    local lines = {}
    for i = 1, #rows do
        local r = rows[i]
        insert(lines, format("[%s] %s -> %s (%s, Roll: %s) @ %s",
            tostring(r.timestamp or ""),
            tostring(r.itemName or "Unknown"),
            tostring(r.winner or "Unknown"),
            tostring(r.spec or "MS"),
            tostring(r.roll or 0),
            tostring(r.zone or "")
        ))
    end
    if #lines == 0 then
        return "No loot history recorded yet."
    end
    return concat(lines, "\n")
end

-- Pure data module: registers zero events.
function Hist:OnEnable() end
function Hist:OnDisable() end

ns.RegisterModule("history", Hist)
