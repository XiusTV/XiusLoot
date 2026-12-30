--[[
    Xius Loot — Settings (XiusCore Sidebar Integration + Standalone Fallback)
    Supports live-switchable Interface Modes:
      - Raider Mode (Minimal): Overview, Rolls & Auto-Roll, Trade & History
      - Raid Leader Mode (Full): Modules, Rolls & Lists, +1 & Rules, Trade & Raid
      - Optional Auto (Raid Leader / Assist) mode synced on GROUP_ROSTER_UPDATE
]]

local _, ns = ...

local type = type
local tostring = tostring
local tonumber = tonumber
local insert = table.insert

local CreateFrame = CreateFrame
local UIParent = UIParent
local C_Timer = C_Timer

local Settings = {}
ns.Settings = Settings

local fallbackFrame = nil
local ruleSearch = ""
local newRuleItem = ""
local newRuleAction = "GREED"
local plusOnePlayer = ""

local LEADER_SUB_TABS = {
    { id = "modules", text = "Modules" },
    { id = "rolls", text = "Rolls & Lists" },
    { id = "rules", text = "+1 & Rules" },
    { id = "trade", text = "Trade & Raid" },
}

local RAIDER_SUB_TABS = {
    { id = "modules", text = "Overview" },
    { id = "rolls", text = "Rolls & Auto-Roll" },
    { id = "trade", text = "Trade & History" },
}

local UI_MODES = {
    { value = "raider", text = "Raider (Minimal)" },
    { value = "leader", text = "Raid Leader (Full)" },
}

local ANNOUNCE_CHANNELS = {
    { value = "AUTO", text = "Auto (RW > Raid > Party > Local)" },
    { value = "RAID_WARNING", text = "Raid Warning" },
    { value = "RAID", text = "Raid" },
    { value = "PARTY", text = "Party" },
    { value = "SAY", text = "Say" },
    { value = "SELF", text = "Local Print Only" },
    { value = "NONE", text = "Silent (None)" },
}

local TRADE_CHANNELS = {
    { value = "AUTO", text = "Auto (Raid > Party > Local)" },
    { value = "RAID", text = "Raid" },
    { value = "PARTY", text = "Party" },
    { value = "SAY", text = "Say" },
    { value = "WHISPER", text = "Whisper Trade Partner" },
    { value = "SELF", text = "Local Print Only" },
    { value = "NONE", text = "Silent (None)" },
}

local HOTKEY_MODS = {
    { value = "ALT", text = "Alt + Click" },
    { value = "ALT_SHIFT", text = "Alt + Shift + Click" },
    { value = "CTRL_SHIFT", text = "Ctrl + Shift + Click" },
    { value = "CTRL_ALT", text = "Ctrl + Alt + Click" },
    { value = "NONE", text = "Disabled" },
}

local ROLL_ACTIONS = {
    { value = "NEED", text = "Need" },
    { value = "GREED", text = "Greed" },
    { value = "PASS", text = "Pass" },
    { value = "DE", text = "Disenchant" },
}

local MODULE_META = {
    { key = "rollTracker", label = "Roll Tracker & Countdown", tip = "Captures /roll results and displays the roll tracker window.", leaderOnly = false },
    { key = "softRes", label = "Soft Reserve (softres.it)", tip = "Import softres.it lists and highlight reserved items on loot & bags.", leaderOnly = false },
    { key = "priority", label = "Wishlist & Priority Lists", tip = "Import TMB / DFT / PRIO3 lists and display notes on the roll window.", leaderOnly = false },
    { key = "plusOne", label = "Plus-One (+1) & Boosted Rolls", tip = "Track MS > OS +1 session counts and optional roll bonuses for regulars.", leaderOnly = true },
    { key = "tradeTimers", label = "Trade Timers", tip = "Scan bags for BoP tradeable items and show expiration timer bars.", leaderOnly = false },
    { key = "autoLoot", label = "Auto-Looting Rules (ML)", tip = "Automatically distribute greens to DE or rares/epics to Master Looter.", leaderOnly = true },
    { key = "fastLoot", label = "Gathering-Safe Fast Loot", tip = "Takes every loot slot after the window opens. Waits one frame so herbalism, mining, and gathering trackers still see the loot. Hold Shift to look first.", leaderOnly = false },
    { key = "autoRoll", label = "Auto-Rolling Rules", tip = "Automatically roll Need, Greed, Pass, or DE on configured items.", leaderOnly = false },
    { key = "hotkeys", label = "Quick Loot Hotkeys", tip = "Modifier-click bag items, loot slots, or chat links to roll, award, or DE.", leaderOnly = true },
    { key = "tradeAnnounce", label = "Trade Announcements", tip = "Announce completed trades involving items, gold, or enchants.", leaderOnly = false },
    { key = "history", label = "Loot History & Export", tip = "Keep a timestamped log of awarded loot with CSV and plain-text export.", leaderOnly = false },
    { key = "roster", label = "Raid Auto-Invite & Group Sorter", tip = "Import signup rosters to auto-invite players and sort raid groups.", leaderOnly = true },
}

local function RefreshSettingsPage()
    local lib = ns.SettingsLib()
    if lib and lib.RefreshPage then
        lib:RefreshPage()
    end
end

local function ActiveSubTabs()
    return ns.IsLeaderMode() and LEADER_SUB_TABS or RAIDER_SUB_TABS
end

local function ModuleDisabled(key)
    return function()
        return not ns.IsModuleActive(key)
    end
end

---------------------------------------------------------------------------
-- Shared Reusable Sections
---------------------------------------------------------------------------

local function AddInterfaceModeSection(api)
    api:AddSection("Interface Mode")
    api:AddDropdown("Mode", UI_MODES, function()
        return ns.GetEffectiveUIMode()
    end, function(val)
        ns.SetUIMode(val)
    end, "Raider shows a minimal interface (rolls, reserves, auto-roll, trade timers, read-only history). Raid Leader unlocks full ML, +1, hotkey, and roster management.")

    api:AddCheckbox("Auto (Raid Leader / Assist)", function()
        return ns.IsAutoUIMode()
    end, function(val)
        ns.SetAutoUIMode(val)
    end, "Automatically switches to Raid Leader mode when you are raid/party leader or assistant, and Raider mode otherwise. Selecting a mode above overrides Auto.")

    local activeLabel = ns.IsLeaderMode() and "Raid Leader (Full)" or "Raider (Minimal)"
    if ns.IsAutoUIMode() then
        activeLabel = activeLabel .. " — Auto"
    end
    api:AddNote("Active Mode: " .. activeLabel)
end

local function AddSoftResAndPrioritySection(api, leader)
    local sr = ns.db.softRes
    local srDis = { disabled = ModuleDisabled("softRes") }
    local prioDis = { disabled = ModuleDisabled("priority") }

    api:AddSection("Soft Reserve (softres.it)")
    local srItems, srEntries = ns.SoftRes and ns.SoftRes.GetReserveCount() or 0, 0
    api:AddNote("Loaded reserves: " .. tostring(srItems) .. " items (" .. tostring(srEntries) .. " total reserves).")

    api:AddCheckbox("Highlight reserved items in loot window", function()
        return sr.highlightLoot ~= false
    end, function(v)
        sr.highlightLoot = v and true or false
        if ns.SoftRes then ns.SoftRes.RefreshLootHighlights() end
    end, nil, srDis)

    api:AddCheckbox("Highlight reserved items in bags", function()
        return sr.highlightBags ~= false
    end, function(v)
        sr.highlightBags = v and true or false
        if ns.SoftRes then ns.SoftRes.RefreshBagHighlights() end
    end, nil, srDis)

    api:AddButtonGroup({
        gap = 6,
        disabled = srDis.disabled,
        buttons = {
            {
                text = leader and "Import SoftRes" or "Import / View SR",
                width = 120,
                onClick = function()
                    if ns.UI then ns.UI.OpenImportDialog("softres") end
                end,
            },
            {
                text = "Clear SoftRes",
                width = 104,
                onClick = function()
                    if ns.SoftRes then ns.SoftRes.Clear() end
                    RefreshSettingsPage()
                end,
            },
        },
    })

    api:AddSection("Wishlist & Priority Lists (TMB / DFT / PRIO3)")
    local prioCount = ns.Priority and ns.Priority.GetCount() or 0
    api:AddNote("Loaded priority items: " .. tostring(prioCount))
    api:AddButtonGroup({
        gap = 6,
        disabled = prioDis.disabled,
        buttons = {
            {
                text = leader and "Import Priority" or "Import / View Prio",
                width = 124,
                onClick = function()
                    if ns.UI then ns.UI.OpenImportDialog("priority") end
                end,
            },
            {
                text = "Clear Priority",
                width = 104,
                onClick = function()
                    if ns.Priority then ns.Priority.Clear() end
                    RefreshSettingsPage()
                end,
            },
        },
    })
end

local function AddAutoRollSection(api)
    local ar = ns.db.autoRoll
    local arDis = { disabled = ModuleDisabled("autoRoll") }

    api:AddSection("Auto-Rolling Rules (Need / Greed / Pass)")
    api:AddCheckbox("Auto-confirm BoP loot rolls", function()
        return ar.confirmBoP == true
    end, function(v)
        ar.confirmBoP = v and true or false
    end, "Automatically confirm the Bind-on-Pickup popup when an Auto-Roll rule triggers.", arDis)

    api:AddEditBox("Add rule (Item ID or Name)", function()
        return newRuleItem
    end, function(v)
        newRuleItem = ns.Trim(v)
    end, nil, arDis)

    api:AddDropdown("Rule action", ROLL_ACTIONS, function()
        return newRuleAction
    end, function(v)
        newRuleAction = v
    end, nil, arDis)

    api:AddButton("Add Rule", function()
        if newRuleItem ~= "" and ns.AutoRoll then
            ns.AutoRoll.AddRule(newRuleItem, newRuleAction)
            newRuleItem = ""
            RefreshSettingsPage()
        end
    end, arDis)

    api:AddEditBox("Search rules", function()
        return ruleSearch
    end, function(v)
        ruleSearch = v
        RefreshSettingsPage()
    end, nil, arDis)

    local rules = ns.AutoRoll and ns.AutoRoll.GetRules(ruleSearch) or {}
    for i = 1, #rules do
        local r = rules[i]
        api:AddButtonRow(r.name .. " (" .. r.action .. ")", "Remove", function()
            if ns.AutoRoll then
                ns.AutoRoll.RemoveRule(r.key)
                RefreshSettingsPage()
            end
        end, nil, arDis)
    end
end

---------------------------------------------------------------------------
-- Sub-Tab 1: Modules / Overview
---------------------------------------------------------------------------

local function BuildModulesTab(api)
    local leader = ns.IsLeaderMode()

    AddInterfaceModeSection(api)

    api:AddSection(leader and "Sub-Modules (Disabled modules register zero events)" or "Raider Modules (Leader modules stay inactive)")
    for i = 1, #MODULE_META do
        local m = MODULE_META[i]
        if leader or not m.leaderOnly then
            api:AddCheckbox(m.label, function()
                return ns.IsModuleEnabled(m.key)
            end, function(val)
                ns.SetModuleEnabled(m.key, val)
                RefreshSettingsPage()
            end, m.tip)
        end
    end

    api:AddSection("Quick Actions")
    api:AddButtonGroup({
        gap = 6,
        buttons = {
            {
                text = "Xius Dungeons",
                width = 110,
                onClick = function()
                    if ns.Browser then ns.Browser.Open() end
                end,
            },
            {
                text = "Roll Window",
                width = 96,
                onClick = function()
                    if ns.UI then ns.UI.ToggleRollWindow() end
                end,
            },
            {
                text = "Trade Timers",
                width = 96,
                onClick = function()
                    if ns.TradeTimers then ns.TradeTimers.ScanBags(true) end
                    if ns.UI then ns.UI.ToggleTradeTimers() end
                end,
            },
            {
                text = "Reset Positions",
                width = 108,
                onClick = function()
                    if ns.UI then ns.UI.ResetPositions() end
                end,
            },
        },
    })
end

---------------------------------------------------------------------------
-- Sub-Tab 2: Rolls & Lists (Leader) / Rolls & Auto-Roll (Raider)
---------------------------------------------------------------------------

local function BuildRollsTab(api)
    local leader = ns.IsLeaderMode()
    local roll = ns.db.roll
    local rollDis = { disabled = ModuleDisabled("rollTracker") }

    if leader then
        api:AddSection("Roll Tracker")
        api:AddSlider("Default roll duration (seconds)", 5, 60, 1, function()
            return tonumber(roll.duration) or 20
        end, function(v)
            roll.duration = v
            local rt = ns.RollTracker
            local sess = rt and rt.session
            if sess and sess.active then
                sess.duration = v
                if (sess.remaining or 0) > v then
                    sess.remaining = v
                end
                if ns.UI and ns.UI.RefreshRollWindow then
                    ns.UI.RefreshRollWindow()
                end
            end
        end, "Countdown length when starting a new roll.", rollDis)

        api:AddSlider("Off-Spec (OS) roll max", 50, 99, 1, function()
            return tonumber(roll.osMax) or 99
        end, function(v)
            roll.osMax = v
        end, "Players rolling 1 to this number are flagged as Off-Spec (OS).", rollDis)

        api:AddDropdown("Announcement channel", ANNOUNCE_CHANNELS, function()
            return roll.announceChannel or "AUTO"
        end, function(v)
            roll.announceChannel = v
        end, "Where roll start, countdown, and winner messages are sent.", rollDis)

        api:AddSlider("Countdown alert seconds", 0, 10, 1, function()
            return tonumber(roll.countdownSeconds) or 3
        end, function(v)
            roll.countdownSeconds = v
        end, "Announce final N seconds of the countdown (0 to disable).", rollDis)

        api:AddCheckbox("Announce winner in chat", function()
            return roll.announceWinner ~= false
        end, function(v)
            roll.announceWinner = v and true or false
        end, nil, rollDis)

        api:AddCheckbox("Show Soft Reserve callout on roll window", function()
            return roll.showSRCallout ~= false
        end, function(v)
            roll.showSRCallout = v and true or false
        end, nil, rollDis)

        api:AddCheckbox("Show Priority notes on roll window", function()
            return roll.showPrioNotes ~= false
        end, function(v)
            roll.showPrioNotes = v and true or false
        end, nil, rollDis)

        api:AddCheckbox("Auto-increment +1 on MS award", function()
            return roll.autoIncrementPlusOne ~= false
        end, function(v)
            roll.autoIncrementPlusOne = v and true or false
        end, nil, rollDis)
    end

    api:AddSection("Raid Roll Prompt")
    api:AddCheckbox("Show Gargul Roll Window", function()
        return roll.showGargulRollWindow ~= false
    end, function(v)
        roll.showGargulRollWindow = v and true or false
        if ns.RollPopup and ns.RollPopup.ApplyState then
            ns.RollPopup.ApplyState()
        end
    end, "Automatically displays a movable MS / OS / Pass popup when a raid leader announces a Gargul roll in raid or party chat.", rollDis)

    AddSoftResAndPrioritySection(api, leader)

    if not leader then
        AddAutoRollSection(api)
    end
end

---------------------------------------------------------------------------
-- Sub-Tab 3 (Leader Only): +1, Auto-Loot, Auto-Roll & Hotkeys
---------------------------------------------------------------------------

local function BuildRulesTab(api)
    local p1 = ns.db.plusOne
    local al = ns.db.autoLoot
    local hk = ns.db.hotkeys

    local p1Dis = { disabled = ModuleDisabled("plusOne") }
    local alDis = { disabled = ModuleDisabled("autoLoot") }
    local hkDis = { disabled = ModuleDisabled("hotkeys") }

    api:AddSection("Plus-One (+1) & Boosted Rolls")
    api:AddEditBox("Player name (for manual +1/-1)", function()
        return plusOnePlayer
    end, function(v)
        plusOnePlayer = ns.Trim(v)
    end, "Enter a player name, then click +1 or -1 below.", p1Dis)

    api:AddButtonGroup({
        gap = 6,
        disabled = p1Dis.disabled,
        buttons = {
            {
                text = "Add +1",
                width = 76,
                onClick = function()
                    if plusOnePlayer ~= "" and ns.PlusOne then
                        ns.PlusOne.Adjust(plusOnePlayer, 1)
                        RefreshSettingsPage()
                    end
                end,
            },
            {
                text = "Remove -1",
                width = 84,
                onClick = function()
                    if plusOnePlayer ~= "" and ns.PlusOne then
                        ns.PlusOne.Adjust(plusOnePlayer, -1)
                        RefreshSettingsPage()
                    end
                end,
            },
            {
                text = "Reset Session",
                width = 104,
                onClick = function()
                    if ns.PlusOne then
                        ns.PlusOne.ResetSession()
                        RefreshSettingsPage()
                    end
                end,
            },
        },
    })

    local p1Rows = ns.PlusOne and ns.PlusOne.GetAllCounts() or {}
    if #p1Rows > 0 and api.AddCompactTable then
        local tableRows = {}
        for i = 1, #p1Rows do
            insert(tableRows, { p1Rows[i].name, "+" .. tostring(p1Rows[i].count) })
        end
        api:AddCompactTable({ "Player", "+1 Count" }, tableRows)
    end

    api:AddCheckbox("Enable Boosted Rolls for regulars", function()
        return p1.boostEnabled == true
    end, function(v)
        p1.boostEnabled = v and true or false
    end, "Adds a configurable roll bonus to listed regular raiders on MS/SR rolls.", p1Dis)

    api:AddSlider("Regular roll bonus", 1, 50, 1, function()
        return tonumber(p1.boostAmount) or 10
    end, function(v)
        p1.boostAmount = v
    end, nil, p1Dis)

    api:AddEditBox("Regulars (comma-separated)", function()
        return ns.PlusOne and ns.PlusOne.GetRegularsString() or ""
    end, function(v)
        if ns.PlusOne then
            ns.PlusOne.SetRegularsFromString(v)
        end
    end, nil, p1Dis)

    api:AddSection("Auto-Looting Rules (Master Looter)")
    api:AddEditBox("Disenchant player name", function()
        return al.disenchanter or ""
    end, function(v)
        al.disenchanter = ns.ShortName(ns.Trim(v))
    end, "Target player for automatic Uncommon (green) distribution and DE hotkey.", alDis)

    api:AddCheckbox("Auto-send Uncommon (green) to Disenchanter", function()
        return al.sendGreensToDE ~= false
    end, function(v)
        al.sendGreensToDE = v and true or false
    end, nil, alDis)

    api:AddCheckbox("Auto-send Rare (blue) to Master Looter", function()
        return al.sendBluesToML == true
    end, function(v)
        al.sendBluesToML = v and true or false
    end, nil, alDis)

    api:AddCheckbox("Auto-send Epic+ to Master Looter", function()
        return al.sendEpicsToML ~= false
    end, function(v)
        al.sendEpicsToML = v and true or false
    end, nil, alDis)

    api:AddCheckbox("Protect Recipes & Quest Items", function()
        return al.protectRecipes ~= false and al.protectQuestItems ~= false
    end, function(v)
        al.protectRecipes = v and true or false
        al.protectQuestItems = v and true or false
    end, "Never auto-loot recipes or quest items.", alDis)

    api:AddEditBox("Protected exceptions (item IDs or names)", function()
        return ns.AutoLoot and ns.AutoLoot.GetExceptionsString() or ""
    end, function(v)
        if ns.AutoLoot then
            ns.AutoLoot.SetExceptionsFromString(v)
        end
    end, nil, alDis)

    AddAutoRollSection(api)

    api:AddSection("Quick Loot Hotkeys")
    api:AddDropdown("Start Roll hotkey", HOTKEY_MODS, function()
        return hk.startRoll or "ALT"
    end, function(v)
        hk.startRoll = v
    end, nil, hkDis)

    api:AddDropdown("Award to Target/Selected hotkey", HOTKEY_MODS, function()
        return hk.awardTarget or "ALT_SHIFT"
    end, function(v)
        hk.awardTarget = v
    end, nil, hkDis)

    api:AddDropdown("Mark / Assign Disenchant hotkey", HOTKEY_MODS, function()
        return hk.disenchant or "CTRL_SHIFT"
    end, function(v)
        hk.disenchant = v
    end, nil, hkDis)
end

---------------------------------------------------------------------------
-- Sub-Tab 4: Trade & Raid (Leader) / Trade & History (Raider)
---------------------------------------------------------------------------

local function BuildTradeAndRaidTab(api)
    local leader = ns.IsLeaderMode()
    local tt = ns.db.tradeTimers
    local ta = ns.db.tradeAnnounce
    local roster = ns.db.roster

    local ttDis = { disabled = ModuleDisabled("tradeTimers") }
    local taDis = { disabled = ModuleDisabled("tradeAnnounce") }
    local histDis = { disabled = ModuleDisabled("history") }
    local rosterDis = { disabled = ModuleDisabled("roster") }

    api:AddSection("Trade Timers")
    api:AddSlider("Warning threshold (minutes)", 1, 60, 1, function()
        return tonumber(tt.warnThreshold) and (tt.warnThreshold / 60) or 10
    end, function(v)
        tt.warnThreshold = v * 60
        if ns.UI then ns.UI.RefreshTradeTimers(false) end
    end, "Bars turn red when remaining trade time falls below this threshold.", ttDis)

    api:AddSlider("Max visible timer bars", 2, 8, 1, function()
        return tonumber(tt.maxBars) or 8
    end, function(v)
        tt.maxBars = v
        if ns.UI then ns.UI.RefreshTradeTimers(false) end
    end, nil, ttDis)

    api:AddCheckbox("Lock Trade Timers window", function()
        return tt.locked == true
    end, function(v)
        tt.locked = v and true or false
    end, nil, ttDis)

    api:AddSection("Trade Announcements")
    api:AddDropdown("Announcement channel", TRADE_CHANNELS, function()
        return ta.channel or "AUTO"
    end, function(v)
        ta.channel = v
    end, nil, taDis)

    api:AddCheckbox("Include traded items", function()
        return ta.includeItems ~= false
    end, function(v)
        ta.includeItems = v and true or false
    end, nil, taDis)

    api:AddCheckbox("Include traded gold", function()
        return ta.includeGold ~= false
    end, function(v)
        ta.includeGold = v and true or false
    end, nil, taDis)

    api:AddCheckbox("Include traded enchants", function()
        return ta.includeEnchants ~= false
    end, function(v)
        ta.includeEnchants = v and true or false
    end, nil, taDis)

    api:AddSection(leader and "Loot History & Export" or "Loot History (Read-Only)")
    local hCount = ns.History and ns.History.GetCount() or 0
    api:AddNote("Recorded loot history entries: " .. tostring(hCount))
    local histButtons = {
        {
            text = "Export CSV",
            width = 96,
            onClick = function()
                if ns.UI then ns.UI.OpenExportDialog("csv") end
            end,
        },
        {
            text = "Export Text",
            width = 96,
            onClick = function()
                if ns.UI then ns.UI.OpenExportDialog("text") end
            end,
        },
    }
    if leader then
        insert(histButtons, {
            text = "Clear History",
            width = 104,
            onClick = function()
                if ns.History then ns.History.Clear() end
                RefreshSettingsPage()
            end,
        })
    end
    api:AddButtonGroup({ gap = 6, disabled = histDis.disabled, buttons = histButtons })

    if leader then
        api:AddSection("Raid Signup Auto-Invite & Group Sorter")
        local rCount = ns.Roster and ns.Roster.GetCount() or 0
        api:AddNote("Imported roster signups: " .. tostring(rCount))

        api:AddCheckbox("Auto-convert party to raid during invites", function()
            return roster.autoConvertRaid ~= false
        end, function(v)
            roster.autoConvertRaid = v and true or false
        end, nil, rosterDis)

        api:AddButtonGroup({
            gap = 6,
            disabled = rosterDis.disabled,
            buttons = {
                {
                    text = "Import Roster",
                    width = 104,
                    onClick = function()
                        if ns.UI then ns.UI.OpenImportDialog("roster") end
                    end,
                },
                {
                    text = "Invite All",
                    width = 88,
                    onClick = function()
                        if ns.Roster then ns.Roster.InviteAll() end
                    end,
                },
                {
                    text = "Sort Groups",
                    width = 96,
                    onClick = function()
                        if ns.Roster then ns.Roster.SortGroups() end
                    end,
                },
                {
                    text = "Clear Roster",
                    width = 96,
                    onClick = function()
                        if ns.Roster then ns.Roster.Clear() end
                        RefreshSettingsPage()
                    end,
                },
            },
        })
    end
end

---------------------------------------------------------------------------
-- Registration, Live Mode Switching & Fallback
---------------------------------------------------------------------------

local function RegisterSpec()
    local lib = ns.SettingsLib()
    if not lib or type(lib.RegisterModule) ~= "function" then
        return
    end
    local existing = lib.GetModule and lib:GetModule("Loot")
    local currentTab = existing and existing.activeSubTab or "modules"
    if not ns.IsLeaderMode() and currentTab == "rules" then
        currentTab = "modules"
    end

    lib:RegisterModule({
        id = "Loot",
        title = "Xius Loot",
        menuTitle = "Loot",
        group = "Utilities & System",
        order = 59,
        hidePageTitle = true,
        activeSubTab = currentTab,
        subTabs = ActiveSubTabs(),
        defaults = ns.DEFAULTS,
        getDB = function()
            return ns.db
        end,
        onResetDefaults = function()
            ns.ResetDefaults()
        end,
        buildContent = function(_, api, spec, tabId)
            if not ns.db then
                api:AddNote("Xius Loot is initializing...")
                return
            end
            local tab = tabId or (spec and spec.activeSubTab) or "modules"
            if tab == "rolls" then
                BuildRollsTab(api)
            elseif tab == "rules" and ns.IsLeaderMode() then
                BuildRulesTab(api)
            elseif tab == "trade" then
                BuildTradeAndRaidTab(api)
            else
                BuildModulesTab(api)
            end
        end,
    })
    Settings.registered = true
end

function Settings.Setup()
    if Settings.registered then
        return
    end
    RegisterSpec()
end

function Settings.ApplyUIMode()
    local lib = ns.SettingsLib()
    if not lib or type(lib.RegisterModule) ~= "function" then
        return
    end
    -- Defer rebuild by 1 frame so any open dropdown menu closes cleanly first
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            RegisterSpec()
        end)
    else
        RegisterSpec()
    end
end

local function EnsureFallback()
    if fallbackFrame then
        return fallbackFrame
    end
    local f = CreateFrame("Frame", "XiusLootFallbackOptions", UIParent, _G.BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(360, 170)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        f:SetBackdropColor(0.06, 0.06, 0.08, 0.90)
        f:SetBackdropBorderColor(0.29, 0.29, 0.31, 0.95)
    end
    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -16)
    title:SetText("Xius Loot")
    title:SetTextColor(1.0, 0.82, 0.0)
    local note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    note:SetPoint("TOP", 0, -48)
    note:SetWidth(320)
    note:SetText("Enable XiusCore for the full tabbed settings panel.\n\nCommands: /xloot mode [raider|leader|auto], /xloot roll [item], /xloot sr, /xloot prio, /xloot timers, /xloot history, /xloot roster")
    f:Hide()
    fallbackFrame = f
    return f
end

function Settings.Open(subTab)
    local lib = ns.SettingsLib()
    if lib then
        if not Settings.registered then
            Settings.Setup()
        end
        if lib.OpenModule then
            lib:OpenModule("Loot", subTab)
            return
        end
    end
    EnsureFallback():Show()
end
