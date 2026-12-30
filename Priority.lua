--[[
    Xius Loot  -  Wishlist & Priority Lists (Priority)
    Imports TMB (CSV/JSON), DFT, and PRIO3 pasted text formats.
    Provides fast lookup of priority notes for the Roll Tracker window.
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local lower = string.lower
local gsub = string.gsub
local match = string.match
local gmatch = string.gmatch
local find = string.find
local sub = string.sub
local concat = table.concat
local insert = table.insert

local Prio = {}
ns.Priority = Prio

---------------------------------------------------------------------------
-- Parsers (TMB CSV/JSON, DFT, PRIO3)
---------------------------------------------------------------------------

local function SplitCSV(line)
    local out = {}
    local pos = 1
    local len = #line
    while pos <= len do
        local c = sub(line, pos, pos)
        if c == '"' then
            local buf = {}
            pos = pos + 1
            while pos <= len do
                local ch = sub(line, pos, pos)
                if ch == '"' then
                    if sub(line, pos + 1, pos + 1) == '"' then
                        insert(buf, '"')
                        pos = pos + 2
                    else
                        pos = pos + 1
                        break
                    end
                else
                    insert(buf, ch)
                    pos = pos + 1
                end
            end
            insert(out, ns.Trim(concat(buf)))
            if sub(line, pos, pos) == "," then
                pos = pos + 1
            end
        else
            local comma = find(line, ",", pos, true)
            if comma then
                insert(out, ns.Trim(sub(line, pos, comma - 1)))
                pos = comma + 1
            else
                insert(out, ns.Trim(sub(line, pos)))
                break
            end
        end
    end
    return out
end

local function AddPrio(map, itemID, itemName, note, playerName, rank)
    itemID = tonumber(itemID)
    itemName = ns.Trim(itemName or "")
    note = ns.Trim(note or "")
    playerName = ns.ShortName(ns.Trim(playerName or ""))

    local key
    if itemID and itemID > 0 then
        key = "id:" .. tostring(itemID)
        if itemName == "" then
            local n = ns.GetItemInfoSafe(itemID)
            if n then
                itemName = n
            end
        end
    elseif itemName ~= "" then
        key = "name:" .. lower(itemName)
    else
        return false
    end

    local entry = map[key]
    if not entry then
        entry = {
            itemID = itemID,
            itemName = itemName ~= "" and itemName or ("Item #" .. tostring(itemID)),
            note = "",
            players = {},
        }
        map[key] = entry
    end

    if note ~= "" then
        if entry.note == "" then
            entry.note = note
        elseif not find(entry.note, note, 1, true) then
            entry.note = entry.note .. " | " .. note
        end
    end

    if playerName ~= "" then
        local label = playerName
        if rank and rank ~= "" then
            label = label .. " (#" .. tostring(rank) .. ")"
        end
        insert(entry.players, label)
    end
    return true
end

local function ParseJSONPrio(text, map)
    local count = 0
    for obj in gmatch(text, "%b{}") do
        local itemID = tonumber(match(obj, '"item_id"%s*:%s*(%d+)'))
            or tonumber(match(obj, '"itemId"%s*:%s*(%d+)'))
            or tonumber(match(obj, '"id"%s*:%s*(%d+)'))
        local itemName = match(obj, '"item_name"%s*:%s*"([^"]*)"')
            or match(obj, '"itemName"%s*:%s*"([^"]*)"')
            or match(obj, '"item"%s*:%s*"([^"]*)"')
        local player = match(obj, '"character_name"%s*:%s*"([^"]*)"')
            or match(obj, '"character"%s*:%s*"([^"]*)"')
            or match(obj, '"player"%s*:%s*"([^"]*)"')
            or match(obj, '"name"%s*:%s*"([^"]*)"')
        local note = match(obj, '"note"%s*:%s*"([^"]*)"')
            or match(obj, '"prio"%s*:%s*"([^"]*)"')
            or match(obj, '"priority"%s*:%s*"([^"]*)"')
            or ""
        local rank = match(obj, '"order"%s*:%s*(%d+)')
            or match(obj, '"rank"%s*:%s*(%d+)')
            or ""
        if (itemID or itemName) and (note ~= "" or (player and player ~= "")) then
            if AddPrio(map, itemID, itemName, note, player, rank) then
                count = count + 1
            end
        end
    end
    return count
end

local function ParseTMBCSV(lines, map)
    local count = 0
    local hdr
    for i = 1, #lines do
        local line = ns.Trim(lines[i])
        if line ~= "" then
            local cols = SplitCSV(line)
            if i == 1 then
                local low = lower(line)
                if find(low, "item", 1, true) and (find(low, "prio", 1, true) or find(low, "character", 1, true) or find(low, "note", 1, true) or find(low, "name", 1, true)) then
                    hdr = {}
                    for idx, col in ipairs(cols) do
                        hdr[lower(gsub(col, "[%s_]+", ""))] = idx
                    end
                end
            end
            if not (i == 1 and hdr) then
                local itemID, itemName, note, player, rank
                if hdr then
                    local idIdx = hdr["itemid"] or hdr["id"]
                    local itemIdx = hdr["itemname"] or hdr["item"]
                    local charIdx = hdr["charactername"] or hdr["character"] or hdr["player"] or hdr["name"]
                    local prioIdx = hdr["prio"] or hdr["priority"] or hdr["note"] or hdr["officer_note"] or hdr["officernote"]
                    local rankIdx = hdr["order"] or hdr["rank"] or hdr["sortorder"]
                    itemID = idIdx and tonumber(cols[idIdx]) or nil
                    itemName = itemIdx and cols[itemIdx] or ""
                    player = charIdx and cols[charIdx] or ""
                    note = prioIdx and cols[prioIdx] or ""
                    rank = rankIdx and cols[rankIdx] or ""
                else
                    -- Fallback: Item, PrioNote, Player
                    if tonumber(cols[1]) then
                        itemID, note, player = tonumber(cols[1]), cols[2], cols[3]
                    else
                        itemName, note, player = cols[1], cols[2], cols[3]
                    end
                end
                if AddPrio(map, itemID, itemName, note, player, rank) then
                    count = count + 1
                end
            end
        end
    end
    return count
end

local function ParsePrioLines(lines, map)
    local count = 0
    for i = 1, #lines do
        local line = ns.Trim(lines[i])
        if line ~= "" and sub(line, 1, 1) ~= "#" then
            -- PRIO3 pipe format: "ItemName | Prio1 > Prio2 | Extra Note" or "ItemID | Prio"
            if find(line, "|", 1, true) then
                local parts = {}
                for part in gmatch(line, "[^|]+") do
                    insert(parts, ns.Trim(part))
                end
                if #parts >= 2 then
                    local id = ns.ExtractItemID(parts[1])
                    local iName = id and "" or ns.ExtractItemName(parts[1])
                    local noteParts = {}
                    for p = 2, #parts do
                        if parts[p] ~= "" then
                            insert(noteParts, parts[p])
                        end
                    end
                    if AddPrio(map, id, iName, concat(noteParts, "  -  ")) then
                        count = count + 1
                    end
                end
            elseif find(line, "\t", 1, true) then
                -- DFT / spreadsheet tab-separated: "Item\tPriority\tNote"
                local parts = {}
                for part in gmatch(line, "[^\t]+") do
                    insert(parts, ns.Trim(part))
                end
                if #parts >= 2 then
                    local id = ns.ExtractItemID(parts[1])
                    local iName = id and "" or ns.ExtractItemName(parts[1])
                    local note = parts[2]
                    if parts[3] and parts[3] ~= "" then
                        note = note .. " (" .. parts[3] .. ")"
                    end
                    if AddPrio(map, id, iName, note) then
                        count = count + 1
                    end
                end
            else
                -- Colon or dash format: "ItemName: Tank > Melee" or "19364 - Hunter > Warrior"
                local left, right = match(line, "^([^:%-]+)%s*[:%-]+%s*(.+)$")
                if left and right then
                    local id = ns.ExtractItemID(ns.Trim(left))
                    local iName = id and "" or ns.ExtractItemName(ns.Trim(left))
                    if AddPrio(map, id, iName, ns.Trim(right)) then
                        count = count + 1
                    end
                end
            end
        end
    end
    return count
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------

function Prio.Import(rawText)
    rawText = ns.Trim(rawText or "")
    if rawText == "" then
        ns.Log("Priority list import text is empty.", true)
        return 0
    end

    local map = {}
    local count = 0
    local firstChar = sub(rawText, 1, 1)

    if firstChar == "{" or firstChar == "[" then
        count = ParseJSONPrio(rawText, map)
    else
        local lines = {}
        for line in gmatch(rawText .. "\n", "([^\r\n]*)\r?\n") do
            if ns.Trim(line) ~= "" then
                insert(lines, line)
            end
        end
        if #lines > 0 and find(lines[1], ",", 1, true) and not find(lines[1], "|", 1, true) then
            count = ParseTMBCSV(lines, map)
        else
            count = ParsePrioLines(lines, map)
        end
    end

    if ns.db and ns.db.priority then
        ns.db.priority.entries = map
        ns.db.priority.rawImport = rawText
    end

    ns.Log("Imported " .. tostring(count) .. " Priority / Wishlist entries.")
    return count
end

function Prio.Clear()
    if ns.db and ns.db.priority then
        ns.db.priority.entries = {}
        ns.db.priority.rawImport = ""
    end
    ns.Log("Priority list cleared.")
end

function Prio.GetCount()
    local entries = ns.db and ns.db.priority and ns.db.priority.entries
    if type(entries) ~= "table" then
        return 0
    end
    local n = 0
    for _ in pairs(entries) do
        n = n + 1
    end
    return n
end

function Prio.GetNote(itemLinkOrID, itemName)
    if not ns.IsModuleEnabled("priority") then
        return nil
    end
    local entries = ns.db and ns.db.priority and ns.db.priority.entries
    if type(entries) ~= "table" then
        return nil
    end
    local id = ns.ExtractItemID(itemLinkOrID)
    local hit = id and entries["id:" .. tostring(id)] or nil
    if not hit then
        local name = itemName or ns.ExtractItemName(itemLinkOrID)
        if name == "" and id then
            name = ns.GetItemInfoSafe(id) or ""
        end
        name = lower(ns.Trim(name))
        if name ~= "" then
            hit = entries["name:" .. name]
            if not hit then
                for _, entry in pairs(entries) do
                    if entry.itemName and lower(entry.itemName) == name then
                        hit = entry
                        break
                    end
                end
            end
        end
    end
    if not hit then
        return nil
    end
    local parts = {}
    if hit.note and hit.note ~= "" then
        insert(parts, hit.note)
    end
    if hit.players and #hit.players > 0 then
        insert(parts, "Wishlist: " .. concat(hit.players, ", "))
    end
    if #parts == 0 then
        return nil
    end
    return concat(parts, "  -  ")
end

-- Pure data module: registers zero events.
function Prio:OnEnable() end
function Prio:OnDisable() end

ns.RegisterModule("priority", Prio)
