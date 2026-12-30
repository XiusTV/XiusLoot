--[[
    Xius Loot  -  Raid Signup Auto-Invite & Group Sorter (Roster)
    Parses Raid-Helper JSON/CSV/text and spreadsheet formats.
    Throttled auto-invite queue via C_Timer.NewTicker (active ONLY while inviting)
    and combat-safe raid group sorting.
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
local insert = table.insert
local remove = table.remove

local IsInRaid = IsInRaid
local IsInGroup = IsInGroup
local GetNumGroupMembers = GetNumGroupMembers
local UnitIsGroupLeader = UnitIsGroupLeader
local UnitIsGroupAssistant = UnitIsGroupAssistant
local UnitName = UnitName
local C_PartyInfo = C_PartyInfo
local C_Timer = C_Timer

local Roster = {}
ns.Roster = Roster

local inviteTicker = nil
local inviteQueue = {}

local function DB()
    return ns.db and ns.db.roster or nil
end

local function StopInviteTicker()
    if inviteTicker and inviteTicker.Cancel then
        pcall(inviteTicker.Cancel, inviteTicker)
    end
    inviteTicker = nil
end

---------------------------------------------------------------------------
-- Parsers (Raid-Helper JSON / CSV / Discord text & Spreadsheet TSV/CSV)
---------------------------------------------------------------------------

local function AddRosterEntry(list, seen, name, groupNum, role, className)
    name = ns.ShortName(ns.Trim(name or ""))
    -- Strip leading Discord numbering/bullets/symbols
    name = gsub(name, "^[%d%.%)%-%*•>%s]+", "")
    name = ns.Trim(name)
    if name == "" or #name < 2 then
        return false
    end
    local norm = lower(name)
    if seen[norm] then
        if groupNum and groupNum >= 1 and groupNum <= 8 then
            seen[norm].group = groupNum
        end
        return false
    end
    local grp = tonumber(groupNum)
    if grp and (grp < 1 or grp > 8) then
        grp = nil
    end
    local entry = {
        name = name,
        norm = norm,
        group = grp,
        role = ns.Trim(role or ""),
        class = ns.Trim(className or ""),
    }
    seen[norm] = entry
    insert(list, entry)
    return true
end

local function ParseRosterJSON(text, list, seen)
    for obj in gmatch(text, "%b{}") do
        local name = match(obj, '"name"%s*:%s*"([^"]+)"')
            or match(obj, '"character"%s*:%s*"([^"]+)"')
            or match(obj, '"player"%s*:%s*"([^"]+)"')
        local status = lower(match(obj, '"status"%s*:%s*"([^"]*)"') or "")
        local role = match(obj, '"roleName"%s*:%s*"([^"]*)"')
            or match(obj, '"role"%s*:%s*"([^"]*)"')
            or ""
        local className = match(obj, '"className"%s*:%s*"([^"]*)"')
            or match(obj, '"class"%s*:%s*"([^"]*)"')
            or ""
        local grp = tonumber(match(obj, '"group"%s*:%s*(%d+)'))
            or tonumber(match(obj, '"partyId"%s*:%s*(%d+)'))
        local skip = (status == "absence" or status == "tentative" or status == "bench" or lower(className) == "absence" or lower(className) == "bench")
        if name and not skip then
            AddRosterEntry(list, seen, name, grp, role, className)
        end
    end
end

local function ParseRosterLines(text, list, seen)
    local currentGroup = nil
    for line in gmatch(text .. "\n", "([^\r\n]*)\r?\n") do
        local clean = ns.Trim(line)
        if clean ~= "" and sub(clean, 1, 1) ~= "#" then
            -- Header line like "Group 1" or "Group 2: Alice, Bob"
            local gHeader, gRest = match(clean, "^[Gg]roup%s*(%d+)%s*:?%s*(.*)$")
            if gHeader then
                currentGroup = tonumber(gHeader)
                if gRest and gRest ~= "" then
                    for tok in gmatch(gRest, "[^,;\t]+") do
                        AddRosterEntry(list, seen, tok, currentGroup)
                    end
                end
            elseif find(clean, "\t", 1, true) then
                -- Tab-separated spreadsheet: Name \t Group \t Role \t Class
                local cols = {}
                for part in gmatch(clean, "[^\t]+") do
                    insert(cols, ns.Trim(part))
                end
                if lower(cols[1] or "") ~= "name" and lower(cols[1] or "") ~= "player" then
                    AddRosterEntry(list, seen, cols[1], tonumber(cols[2]) or currentGroup, cols[3], cols[4])
                end
            elseif find(clean, ",", 1, true) then
                -- CSV: Name,Group,Role,Class OR comma-separated names
                local cols = {}
                for part in gmatch(clean, "[^,]+") do
                    insert(cols, ns.Trim(gsub(part, '^"(.*)"$', "%1")))
                end
                local lowFirst = lower(cols[1] or "")
                if lowFirst ~= "name" and lowFirst ~= "player" and lowFirst ~= "character" then
                    if tonumber(cols[2]) then
                        AddRosterEntry(list, seen, cols[1], tonumber(cols[2]), cols[3], cols[4])
                    else
                        for i = 1, #cols do
                            AddRosterEntry(list, seen, cols[i], currentGroup)
                        end
                    end
                end
            else
                -- Plain single player per line (optionally "Player - Group 2" or "Player (G2)")
                local pName, pGrp = match(clean, "^(%S+)%s*[%-%(]%s*[Gg]r?o?u?p?%s*(%d+)%)?")
                if pName then
                    AddRosterEntry(list, seen, pName, tonumber(pGrp))
                else
                    AddRosterEntry(list, seen, clean, currentGroup)
                end
            end
        end
    end
end

function Roster.Import(rawText)
    rawText = ns.Trim(rawText or "")
    if rawText == "" then
        ns.Log("Roster import text is empty.", true)
        return 0
    end
    local list = {}
    local seen = {}
    local firstChar = sub(rawText, 1, 1)
    if firstChar == "{" or firstChar == "[" then
        ParseRosterJSON(rawText, list, seen)
    else
        ParseRosterLines(rawText, list, seen)
    end

    local db = DB()
    if db then
        db.entries = list
        db.rawImport = rawText
    end
    ns.Log("Imported " .. tostring(#list) .. " raid roster signups.")
    return #list
end

function Roster.Clear()
    StopInviteTicker()
    inviteQueue = {}
    local db = DB()
    if db then
        db.entries = {}
        db.rawImport = ""
    end
    ns.Log("Roster list cleared.")
end

function Roster.GetCount()
    local db = DB()
    if not db or type(db.entries) ~= "table" then
        return 0
    end
    return #db.entries
end

---------------------------------------------------------------------------
-- Auto-Invite Queue
---------------------------------------------------------------------------

local function CurrentGroupMembers()
    local members = {}
    local selfNorm = ns.NormName(ns.PlayerName())
    if selfNorm ~= "" then
        members[selfNorm] = true
    end
    local total = GetNumGroupMembers and GetNumGroupMembers() or 0
    local inRaid = IsInRaid and IsInRaid()
    for i = 1, total do
        local unit = inRaid and ("raid" .. i) or ("party" .. i)
        local n = ns.UnitFullNameSafe(unit)
        if n ~= "" then
            members[ns.NormName(n)] = true
        end
    end
    return members
end

function Roster.InviteAll()
    if not ns.IsModuleActive("roster") then
        ns.Log("Roster auto-invite requires Raid Leader mode with Roster enabled.", true)
        return 0
    end
    local db = DB()
    if not db or type(db.entries) ~= "table" or #db.entries == 0 then
        ns.Log("No roster entries imported. Use /xloot roster to import.", true)
        return 0
    end

    StopInviteTicker()
    inviteQueue = {}

    local inGroupNow = CurrentGroupMembers()
    for i = 1, #db.entries do
        local e = db.entries[i]
        if e and e.name and not inGroupNow[e.norm or lower(e.name)] then
            insert(inviteQueue, e.name)
        end
    end

    if #inviteQueue == 0 then
        ns.Log("All imported roster players are already in the group.")
        return 0
    end

    local totalQueued = #inviteQueue
    local delay = tonumber(db.inviteDelay) or 0.35
    if delay < 0.15 then
        delay = 0.15
    end

    ns.Log("Sending raid invites to " .. tostring(totalQueued) .. " players...")

    local function SendNext()
        if not Roster.enabled or #inviteQueue == 0 then
            StopInviteTicker()
            ns.Log("Roster invite queue complete.")
            return
        end
        if db.autoConvertRaid ~= false and IsInGroup and IsInGroup() and not (IsInRaid and IsInRaid()) then
            local num = GetNumGroupMembers and GetNumGroupMembers() or 0
            if num >= 4 and C_PartyInfo and C_PartyInfo.ConvertToRaid then
                pcall(C_PartyInfo.ConvertToRaid)
            end
        end
        local nextPlayer = remove(inviteQueue, 1)
        if nextPlayer and nextPlayer ~= "" then
            local inviteTarget = ns.WhisperTargetName(nextPlayer)
            if inviteTarget ~= "" then
                if C_PartyInfo and C_PartyInfo.InviteUnit then
                    pcall(C_PartyInfo.InviteUnit, inviteTarget)
                elseif _G.InviteUnit then
                    pcall(_G.InviteUnit, inviteTarget)
                end
            end
        end
        if #inviteQueue == 0 then
            StopInviteTicker()
            ns.Log("Roster invite queue complete.")
        end
    end

    SendNext()
    if #inviteQueue > 0 and C_Timer and C_Timer.NewTicker then
        inviteTicker = C_Timer.NewTicker(delay, SendNext)
    end
    return totalQueued
end

---------------------------------------------------------------------------
-- Raid Group Sorter (combat-guarded)
---------------------------------------------------------------------------

function Roster.SortGroups()
    if not ns.IsModuleActive("roster") then
        ns.Log("Raid group sorting requires Raid Leader mode with Roster enabled.", true)
        return false
    end
    if ns.InCombat() then
        ns.Log(ns.L.COMBAT_BLOCKED, true)
        return false
    end
    if not (IsInRaid and IsInRaid()) then
        ns.Log("You must be in a raid to sort groups.", true)
        return false
    end
    local canSort = (UnitIsGroupLeader and UnitIsGroupLeader("player")) or (UnitIsGroupAssistant and UnitIsGroupAssistant("player"))
    if not canSort then
        ns.Log(ns.L.NOT_LEADER, true)
        return false
    end

    local getRaidInfo = _G.GetRaidRosterInfo
    local setSubgroup = _G.SetRaidSubgroup
    local swapSubgroup = _G.SwapRaidSubgroup
    if type(getRaidInfo) ~= "function" or type(setSubgroup) ~= "function" then
        ns.Log("Raid sorting APIs are unavailable on this client.", true)
        return false
    end

    local db = DB()
    if not db or type(db.entries) ~= "table" or #db.entries == 0 then
        ns.Log("No roster entries with group assignments imported.", true)
        return false
    end

    local desiredGroup = {}
    for i = 1, #db.entries do
        local e = db.entries[i]
        if e and e.group and e.group >= 1 and e.group <= 8 then
            desiredGroup[e.norm or lower(e.name)] = e.group
        end
    end

    local numRaid = GetNumGroupMembers and GetNumGroupMembers() or 0
    local groupCounts = { 0, 0, 0, 0, 0, 0, 0, 0 }
    local raidMap = {}

    for i = 1, numRaid do
        local name, _, subgroup = getRaidInfo(i)
        if name and subgroup then
            local norm = ns.NormName(name)
            groupCounts[subgroup] = (groupCounts[subgroup] or 0) + 1
            raidMap[i] = { index = i, name = name, norm = norm, subgroup = subgroup }
        end
    end

    local moved = 0
    for i = 1, numRaid do
        local member = raidMap[i]
        if member then
            local targetG = desiredGroup[member.norm]
            if targetG and targetG ~= member.subgroup then
                if (groupCounts[targetG] or 0) < 5 then
                    local ok = pcall(setSubgroup, member.index, targetG)
                    if ok then
                        groupCounts[member.subgroup] = groupCounts[member.subgroup] - 1
                        groupCounts[targetG] = groupCounts[targetG] + 1
                        member.subgroup = targetG
                        moved = moved + 1
                    end
                elseif type(swapSubgroup) == "function" then
                    -- Find someone in targetG who does not belong in targetG and swap
                    for j = 1, numRaid do
                        local other = raidMap[j]
                        if other and other.subgroup == targetG and desiredGroup[other.norm] ~= targetG then
                            local ok = pcall(swapSubgroup, member.index, other.index)
                            if ok then
                                other.subgroup = member.subgroup
                                member.subgroup = targetG
                                moved = moved + 1
                            end
                            break
                        end
                    end
                end
            end
        end
    end

    ns.Log("Raid group sort complete (" .. tostring(moved) .. " moves).")
    return true
end

function Roster:OnEnable() end

function Roster:OnDisable()
    StopInviteTicker()
    inviteQueue = {}
end

ns.RegisterModule("roster", Roster)
