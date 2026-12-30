--[[
    Xius Loot  -  Soft Reserve (SoftRes)
    Imports softres.it JSON, CSV, and plain-text lists.
    Highlights reserved items on loot windows and bags, and provides
    compact SR lookups for the Roll Tracker window.
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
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
local sort = table.sort

local CreateFrame = CreateFrame
local C_Container = C_Container
local hooksecurefunc = hooksecurefunc

local SR = {}
ns.SoftRes = SR

local eventFrame = CreateFrame("Frame")
local hooksInstalled = false
local glowPool = {}

---------------------------------------------------------------------------
-- Minimal JSON / CSV / text parsers (zero external library dependency)
---------------------------------------------------------------------------

local function SplitCSVLine(line)
    local fields = {}
    local pos = 1
    local len = #line
    while pos <= len do
        local c = sub(line, pos, pos)
        if c == '"' then
            local val = {}
            pos = pos + 1
            while pos <= len do
                local ch = sub(line, pos, pos)
                if ch == '"' then
                    if sub(line, pos + 1, pos + 1) == '"' then
                        insert(val, '"')
                        pos = pos + 2
                    else
                        pos = pos + 1
                        break
                    end
                else
                    insert(val, ch)
                    pos = pos + 1
                end
            end
            insert(fields, ns.Trim(concat(val)))
            if sub(line, pos, pos) == "," then
                pos = pos + 1
            end
        else
            local comma = find(line, ",", pos, true)
            if comma then
                insert(fields, ns.Trim(sub(line, pos, comma - 1)))
                pos = comma + 1
            else
                insert(fields, ns.Trim(sub(line, pos)))
                break
            end
        end
    end
    return fields
end

local function AddReserveEntry(map, itemID, itemName, playerName, classFile, note, plus)
    playerName = ns.ShortName(ns.Trim(playerName or ""))
    if playerName == "" then
        return false
    end
    itemID = tonumber(itemID)
    itemName = ns.Trim(itemName or "")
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

    local bucket = map[key]
    if not bucket then
        bucket = {
            itemID = itemID,
            itemName = itemName ~= "" and itemName or ("Item #" .. tostring(itemID)),
            players = {},
        }
        map[key] = bucket
    elseif itemName ~= "" and (not bucket.itemName or find(bucket.itemName, "^Item #")) then
        bucket.itemName = itemName
    end

    insert(bucket.players, {
        name = playerName,
        norm = ns.NormName(playerName),
        class = classFile or "",
        note = ns.Trim(note or ""),
        plus = tonumber(plus) or 0,
    })
    return true
end

local function ParseSoftResJSON(text, map)
    local count = 0
    -- Match object blocks in softres.it exports:
    -- {"name":"Alice","items":[19364,19364],"class":"Warrior","note":"...","plus":1}
    -- or {"itemId":19364,"name":"Alice","note":"..."}
    for obj in gmatch(text, "%b{}") do
        local pName = match(obj, '"name"%s*:%s*"([^"]+)"')
            or match(obj, '"character"%s*:%s*"([^"]+)"')
            or match(obj, '"player"%s*:%s*"([^"]+)"')
        local pClass = match(obj, '"class"%s*:%s*"([^"]*)"') or ""
        local pNote = match(obj, '"note"%s*:%s*"([^"]*)"') or ""
        local pPlus = tonumber(match(obj, '"plus"%s*:%s*(%d+)'))
            or tonumber(match(obj, '"srPlus"%s*:%s*(%d+)'))
            or 0

        local itemsBlock = match(obj, '"items"%s*:%s*(%b[])')
        if pName and itemsBlock then
            for idStr in gmatch(itemsBlock, "(%d+)") do
                if AddReserveEntry(map, tonumber(idStr), "", pName, pClass, pNote, pPlus) then
                    count = count + 1
                end
            end
        else
            local singleID = tonumber(match(obj, '"itemId"%s*:%s*(%d+)'))
                or tonumber(match(obj, '"itemID"%s*:%s*(%d+)'))
                or tonumber(match(obj, '"item_id"%s*:%s*(%d+)'))
            local singleName = match(obj, '"itemName"%s*:%s*"([^"]*)"')
                or match(obj, '"item"%s*:%s*"([^"]*)"')
            if pName and (singleID or singleName) then
                if AddReserveEntry(map, singleID, singleName, pName, pClass, pNote, pPlus) then
                    count = count + 1
                end
            end
        end
    end
    return count
end

local function ParseSoftResCSV(lines, map)
    local count = 0
    local headerCols
    for i = 1, #lines do
        local line = ns.Trim(lines[i])
        if line ~= "" then
            local cols = SplitCSVLine(line)
            if i == 1 then
                local lowLine = lower(line)
                if find(lowLine, "item", 1, true) and (find(lowLine, "name", 1, true) or find(lowLine, "character", 1, true) or find(lowLine, "player", 1, true)) then
                    headerCols = {}
                    for idx, col in ipairs(cols) do
                        headerCols[lower(gsub(col, "%s+", ""))] = idx
                    end
                end
            end
            if not (i == 1 and headerCols) then
                local itemID, itemName, playerName, classFile, note, plus
                if headerCols then
                    local idIdx = headerCols["itemid"] or headerCols["item_id"] or headerCols["id"]
                    local itemIdx = headerCols["item"] or headerCols["itemname"]
                    local nameIdx = headerCols["name"] or headerCols["character"] or headerCols["player"] or headerCols["attendee"]
                    local classIdx = headerCols["class"]
                    local noteIdx = headerCols["note"] or headerCols["comment"]
                    local plusIdx = headerCols["plus"] or headerCols["srplus"] or headerCols["+"]
                    itemID = idIdx and tonumber(cols[idIdx]) or nil
                    itemName = itemIdx and cols[itemIdx] or ""
                    playerName = nameIdx and cols[nameIdx] or ""
                    classFile = classIdx and cols[classIdx] or ""
                    note = noteIdx and cols[noteIdx] or ""
                    plus = plusIdx and tonumber(cols[plusIdx]) or 0
                else
                    -- Heuristic fallback: Item, ItemId, Name, Class, Note, Plus
                    if tonumber(cols[2]) then
                        itemName, itemID, playerName, classFile, note, plus = cols[1], tonumber(cols[2]), cols[3], cols[4], cols[5], tonumber(cols[6])
                    elseif tonumber(cols[1]) then
                        itemID, playerName, note, plus = tonumber(cols[1]), cols[2], cols[3], tonumber(cols[4])
                    elseif #cols >= 2 then
                        playerName, itemName, note = cols[1], cols[2], cols[3]
                    end
                end
                if AddReserveEntry(map, itemID, itemName, playerName, classFile, note, plus) then
                    count = count + 1
                end
            end
        end
    end
    return count
end

local function ParseSoftResText(lines, map)
    local count = 0
    for i = 1, #lines do
        local line = ns.Trim(lines[i])
        if line ~= "" and sub(line, 1, 1) ~= "#" then
            -- Format 1: "19364: Alice, Bob" or "Ashkandi: Alice, Bob"
            local left, right = match(line, "^([^:]+):%s*(.+)$")
            if left and right then
                local itemID = tonumber(ns.Trim(left))
                local itemName = itemID and "" or ns.Trim(left)
                for p in gmatch(right, "[^,]+") do
                    if AddReserveEntry(map, itemID, itemName, ns.Trim(p)) then
                        count = count + 1
                    end
                end
            else
                -- Format 2: "Player - Item" or tab-separated "Player\tItem"
                local pName, iPart = match(line, "^([^\t%-]+)%s*[\t%-]+%s*(.+)$")
                if pName and iPart then
                    local id = ns.ExtractItemID(iPart)
                    local iName = id and "" or ns.ExtractItemName(iPart)
                    if AddReserveEntry(map, id, iName, ns.Trim(pName)) then
                        count = count + 1
                    end
                end
            end
        end
    end
    return count
end

---------------------------------------------------------------------------
-- Public API: Import / Clear / Lookup
---------------------------------------------------------------------------

function SR.Import(rawText)
    rawText = ns.Trim(rawText or "")
    if rawText == "" then
        ns.Log("Soft Reserve import text is empty.", true)
        return 0
    end

    local map = {}
    local count = 0
    local firstChar = sub(rawText, 1, 1)

    if firstChar == "{" or firstChar == "[" then
        count = ParseSoftResJSON(rawText, map)
    else
        local lines = {}
        for line in gmatch(rawText .. "\n", "([^\r\n]*)\r?\n") do
            if ns.Trim(line) ~= "" then
                insert(lines, line)
            end
        end
        if #lines > 0 and find(lines[1], ",", 1, true) then
            count = ParseSoftResCSV(lines, map)
        else
            count = ParseSoftResText(lines, map)
        end
    end

    if ns.db and ns.db.softRes then
        ns.db.softRes.reserves = map
        ns.db.softRes.rawImport = rawText
    end

    SR.RefreshAllHighlights()
    ns.Log("Imported " .. tostring(count) .. " Soft Reserve entries.")
    return count
end

function SR.Clear()
    if ns.db and ns.db.softRes then
        ns.db.softRes.reserves = {}
        ns.db.softRes.rawImport = ""
    end
    SR.RefreshAllHighlights()
    ns.Log("Soft Reserve list cleared.")
end

function SR.GetReserveCount()
    local reserves = ns.db and ns.db.softRes and ns.db.softRes.reserves
    if type(reserves) ~= "table" then
        return 0, 0
    end
    local items, entries = 0, 0
    for _, bucket in pairs(reserves) do
        items = items + 1
        entries = entries + #(bucket.players or {})
    end
    return items, entries
end

function SR.GetReserves(itemLinkOrID, itemName)
    if not ns.IsModuleEnabled("softRes") then
        return nil
    end
    local reserves = ns.db and ns.db.softRes and ns.db.softRes.reserves
    if type(reserves) ~= "table" then
        return nil
    end
    local id = ns.ExtractItemID(itemLinkOrID)
    if id and reserves["id:" .. tostring(id)] then
        return reserves["id:" .. tostring(id)]
    end
    local name = itemName or ns.ExtractItemName(itemLinkOrID)
    if name == "" and id then
        name = ns.GetItemInfoSafe(id) or ""
    end
    name = lower(ns.Trim(name))
    if name ~= "" then
        if reserves["name:" .. name] then
            return reserves["name:" .. name]
        end
        for _, bucket in pairs(reserves) do
            if bucket.itemName and lower(bucket.itemName) == name then
                return bucket
            end
        end
    end
    return nil
end

function SR.IsReserved(itemLinkOrID, itemName)
    local bucket = SR.GetReserves(itemLinkOrID, itemName)
    return bucket ~= nil and #(bucket.players or {}) > 0
end

function SR.IsReservedBy(itemLinkOrID, playerName, itemName)
    local bucket = SR.GetReserves(itemLinkOrID, itemName)
    if not bucket or not bucket.players then
        return false, nil
    end
    local norm = ns.NormName(playerName)
    for i = 1, #bucket.players do
        if bucket.players[i].norm == norm then
            return true, bucket.players[i]
        end
    end
    return false, nil
end

function SR.FormatCallout(itemLinkOrID, itemName)
    local bucket = SR.GetReserves(itemLinkOrID, itemName)
    if not bucket or not bucket.players or #bucket.players == 0 then
        return nil
    end
    local seen = {}
    local names = {}
    for i = 1, #bucket.players do
        local p = bucket.players[i]
        local key = p.norm or lower(p.name)
        if not seen[key] then
            seen[key] = { name = p.name, count = 1, plus = p.plus or 0 }
            insert(names, seen[key])
        else
            seen[key].count = seen[key].count + 1
            if (p.plus or 0) > seen[key].plus then
                seen[key].plus = p.plus
            end
        end
    end
    sort(names, function(a, b) return a.name < b.name end)
    local out = {}
    for i = 1, #names do
        local entry = names[i]
        local lbl = entry.name
        if entry.count > 1 then
            lbl = lbl .. " (x" .. tostring(entry.count) .. ")"
        end
        if entry.plus > 0 then
            lbl = lbl .. " [+" .. tostring(entry.plus) .. "]"
        end
        insert(out, lbl)
    end
    return concat(out, ", ")
end

---------------------------------------------------------------------------
-- Visual Border Glow (Loot Window & Bags)
---------------------------------------------------------------------------

local function EnsureGlow(button)
    if type(button) ~= "table" then
        return nil
    end
    local glow = glowPool[button]
    if glow then
        return glow
    end
    glow = CreateFrame("Frame", nil, button)
    glow:SetAllPoints(button)
    glow:SetFrameLevel((button:GetFrameLevel() or 1) + 4)
    glow:EnableMouse(false)

    local edges = {}
    local r, g, b, a = 1.0, 0.82, 0.0, 0.95
    for i = 1, 4 do
        local tex = glow:CreateTexture(nil, "OVERLAY")
        if tex.SetColorTexture then
            tex:SetColorTexture(r, g, b, a)
        else
            tex:SetTexture("Interface\\Buttons\\WHITE8X8")
            tex:SetVertexColor(r, g, b, a)
        end
        edges[i] = tex
    end
    edges[1]:SetPoint("TOPLEFT", glow, "TOPLEFT", -1, 1)
    edges[1]:SetPoint("TOPRIGHT", glow, "TOPRIGHT", 1, 1)
    edges[1]:SetHeight(2)
    edges[2]:SetPoint("BOTTOMLEFT", glow, "BOTTOMLEFT", -1, -1)
    edges[2]:SetPoint("BOTTOMRIGHT", glow, "BOTTOMRIGHT", 1, -1)
    edges[2]:SetHeight(2)
    edges[3]:SetPoint("TOPLEFT", glow, "TOPLEFT", -1, 1)
    edges[3]:SetPoint("BOTTOMLEFT", glow, "BOTTOMLEFT", -1, -1)
    edges[3]:SetWidth(2)
    edges[4]:SetPoint("TOPRIGHT", glow, "TOPRIGHT", 1, 1)
    edges[4]:SetPoint("BOTTOMRIGHT", glow, "BOTTOMRIGHT", 1, -1)
    edges[4]:SetWidth(2)

    local badge = glow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    badge:SetPoint("TOPRIGHT", glow, "TOPRIGHT", -2, -2)
    badge:SetText("SR")
    badge:SetTextColor(1.0, 0.82, 0.0)
    glow.badge = badge

    glow:Hide()
    glowPool[button] = glow
    return glow
end

local function SetButtonGlow(button, shown)
    if not button then
        return
    end
    local glow = glowPool[button]
    if shown then
        glow = EnsureGlow(button)
        if glow then
            glow:Show()
        end
    elseif glow then
        glow:Hide()
    end
end

function SR.RefreshLootHighlights()
    local enabled = ns.IsModuleEnabled("softRes") and ns.db and ns.db.softRes and ns.db.softRes.highlightLoot
    local getLootLink = _G.GetLootSlotLink
    local numButtons = _G.LOOTFRAME_NUMBUTTONS or 4
    for i = 1, numButtons do
        local btn = _G["LootButton" .. i]
        if btn then
            local showGlow = false
            if enabled and btn:IsShown() and type(getLootLink) == "function" then
                local slot = btn.slot or i
                local ok, link = pcall(getLootLink, slot)
                if ok and link and SR.IsReserved(link) then
                    showGlow = true
                end
            end
            SetButtonGlow(btn, showGlow)
        end
    end
end

local bagRefreshPending = false

local function HasAnyReserves()
    local reserves = ns.db and ns.db.softRes and ns.db.softRes.reserves
    return type(reserves) == "table" and next(reserves) ~= nil
end

function SR.RefreshBagHighlights()
    local enabled = ns.IsModuleEnabled("softRes") and ns.db and ns.db.softRes and ns.db.softRes.highlightBags and HasAnyReserves()
    if not (C_Container and C_Container.GetContainerItemInfo) then
        return
    end
    if not enabled then
        for btn, glow in pairs(glowPool) do
            if btn and glow and glow:IsShown() then
                glow:Hide()
            end
        end
        return
    end
    local maxFrames = _G.NUM_CONTAINER_FRAMES or 13
    for fIdx = 1, maxFrames do
        local frame = _G["ContainerFrame" .. fIdx]
        if frame and frame:IsShown() and frame.GetID then
            local bagID = frame:GetID()
            local size = frame.size or (C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bagID)) or 0
            for bIdx = 1, size do
                local btn = _G["ContainerFrame" .. fIdx .. "Item" .. bIdx]
                if btn and btn.GetID then
                    local showGlow = false
                    if enabled and btn:IsShown() then
                        local slotID = btn:GetID()
                        local info = C_Container.GetContainerItemInfo(bagID, slotID)
                        if info and info.hyperlink and SR.IsReserved(info.hyperlink) then
                            showGlow = true
                        end
                    end
                    SetButtonGlow(btn, showGlow)
                end
            end
        end
    end
end

function SR.RefreshAllHighlights()
    SR.RefreshLootHighlights()
    SR.RefreshBagHighlights()
end

local function InstallHooks()
    if hooksInstalled then
        return
    end
    hooksInstalled = true
    if type(_G.LootFrame_Update) == "function" then
        hooksecurefunc("LootFrame_Update", function()
            if SR.enabled then
                SR.RefreshLootHighlights()
            end
        end)
    end
    if type(_G.ContainerFrame_Update) == "function" then
        hooksecurefunc("ContainerFrame_Update", function()
            if not SR.enabled then
                return
            end
            if _G.InCombatLockdown then
                local ok, locked = pcall(_G.InCombatLockdown)
                if ok and locked then
                    SR._combatBagDirty = true
                    return
                end
            end
            SR.RefreshBagHighlights()
        end)
    end
end

---------------------------------------------------------------------------
-- Module Lifecycle
---------------------------------------------------------------------------

local function ScheduleBagRefresh()
    if not SR.enabled or not HasAnyReserves() then
        return
    end
    if bagRefreshPending then
        return
    end
    bagRefreshPending = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0.15, function()
            bagRefreshPending = false
            if SR.enabled then
                SR.RefreshBagHighlights()
            end
        end)
    else
        bagRefreshPending = false
        SR.RefreshBagHighlights()
    end
end

eventFrame:SetScript("OnEvent", function(_, event)
    if not SR.enabled then
        return
    end
    if event == "LOOT_OPENED" then
        eventFrame:RegisterEvent("LOOT_SLOT_CLEARED")
        eventFrame:RegisterEvent("LOOT_CLOSED")
        SR.RefreshLootHighlights()
    elseif event == "LOOT_SLOT_CLEARED" then
        SR.RefreshLootHighlights()
    elseif event == "LOOT_CLOSED" then
        eventFrame:UnregisterEvent("LOOT_SLOT_CLEARED")
        eventFrame:UnregisterEvent("LOOT_CLOSED")
        SR.RefreshLootHighlights()
    elseif event == "BAG_UPDATE_DELAYED" then
        if _G.InCombatLockdown then
            local ok, locked = pcall(_G.InCombatLockdown)
            if ok and locked then
                SR._combatBagDirty = true
                return
            end
        end
        ScheduleBagRefresh()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if SR._combatBagDirty then
            SR._combatBagDirty = nil
            ScheduleBagRefresh()
        end
    end
end)

function SR:OnEnable()
    InstallHooks()
    eventFrame:RegisterEvent("LOOT_OPENED")
    local core = ns.Core and ns.Core() or nil
    if core and core.RegisterCallback then
        core:RegisterCallback("XIUS_INVENTORY_UPDATED", "XiusLoot_SoftRes", function()
            if _G.InCombatLockdown then
                local ok, locked = pcall(_G.InCombatLockdown)
                if ok and locked then
                    SR._combatBagDirty = true
                    return
                end
            end
            ScheduleBagRefresh()
        end)
    else
        eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
    end
    eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    SR.RefreshAllHighlights()
end

function SR:OnDisable()
    eventFrame:UnregisterAllEvents()
    local core = ns.Core and ns.Core() or nil
    if core and core.UnregisterCallback then
        core:UnregisterCallback("XIUS_INVENTORY_UPDATED", "XiusLoot_SoftRes")
    end
    bagRefreshPending = false
    for btn, glow in pairs(glowPool) do
        if btn and glow then
            glow:Hide()
        end
    end
end

ns.RegisterModule("softRes", SR)
