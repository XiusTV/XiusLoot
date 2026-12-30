--[[
    Xius Loot  -  Quick Loot Hotkeys
    Configurable modifier clicks on bag items, loot window slots, and chat item links:
      - Alt+Click: Start roll
      - Alt+Shift+Click: Award to targeted/selected player
      - Ctrl+Shift+Click: Mark/assign for disenchant
]]

local _, ns = ...

local type = type
local pcall = pcall
local find = string.find

local IsAltKeyDown = IsAltKeyDown
local IsShiftKeyDown = IsShiftKeyDown
local IsControlKeyDown = IsControlKeyDown
local UnitName = UnitName
local UnitExists = UnitExists
local UnitIsPlayer = UnitIsPlayer
local hooksecurefunc = hooksecurefunc

local HK = {}
ns.Hotkeys = HK

local hooksInstalled = false

local function GetActiveCombo()
    local alt = IsAltKeyDown and IsAltKeyDown() and true or false
    local shift = IsShiftKeyDown and IsShiftKeyDown() and true or false
    local ctrl = IsControlKeyDown and IsControlKeyDown() and true or false

    if alt and shift and not ctrl then
        return "ALT_SHIFT"
    elseif ctrl and shift and not alt then
        return "CTRL_SHIFT"
    elseif ctrl and alt and not shift then
        return "CTRL_ALT"
    elseif alt and not shift and not ctrl then
        return "ALT"
    end
    return "NONE"
end

local function ResolveTargetPlayer()
    if UnitExists and UnitExists("target") and UnitIsPlayer and UnitIsPlayer("target") then
        local name = ns.UnitFullNameSafe("target")
        if name ~= "" then
            return name
        end
    end
    if ns.RollTracker and ns.RollTracker.session and ns.RollTracker.session.selectedPlayer then
        return ns.RollTracker.session.selectedPlayer
    end
    return nil
end

function HK.HandleItemClick(itemLink, lootSlot)
    if not HK.enabled then
        return false
    end
    itemLink = ns.SafeString(itemLink, "")
    if itemLink == "" or not find(itemLink, "item:", 1, true) then
        return false
    end

    local combo = GetActiveCombo()
    if combo == "NONE" then
        return false
    end

    local cfg = ns.db and ns.db.hotkeys or {}

    if cfg.startRoll ~= "NONE" and combo == (cfg.startRoll or "ALT") then
        if ns.RollTracker and ns.IsModuleEnabled("rollTracker") then
            ns.RollTracker.StartRoll(itemLink, { lootSlot = lootSlot })
            return true
        end
    elseif cfg.awardTarget ~= "NONE" and combo == (cfg.awardTarget or "ALT_SHIFT") then
        local target = ResolveTargetPlayer()
        if not target then
            ns.Log("Select a player target or roll winner before using Award hotkey.", true)
            return true
        end
        if ns.RollTracker then
            ns.RollTracker.AwardDirect(itemLink, target, "MS", lootSlot)
            return true
        end
    elseif cfg.disenchant ~= "NONE" and combo == (cfg.disenchant or "CTRL_SHIFT") then
        local dePlayer = ns.db and ns.db.autoLoot and ns.ShortName(ns.Trim(ns.db.autoLoot.disenchanter or "")) or ""
        if dePlayer ~= "" and ns.RollTracker then
            ns.RollTracker.AwardDirect(itemLink, dePlayer, "DE", lootSlot)
        else
            local ch = ns.db and ns.db.roll and ns.db.roll.announceChannel or "AUTO"
            ns.SendChat(itemLink .. " marked for Disenchant.", ch)
        end
        return true
    end

    return false
end

local function HookLootButtons()
    local numButtons = _G.LOOTFRAME_NUMBUTTONS or 4
    local getLootLink = _G.GetLootSlotLink
    for i = 1, numButtons do
        local btn = _G["LootButton" .. i]
        if btn and not btn._xiusLootHotkeyHooked and btn.HookScript then
            btn._xiusLootHotkeyHooked = true
            btn:HookScript("OnClick", function(self)
                if not HK.enabled then
                    return
                end
                local slot = self.slot or i
                if type(getLootLink) == "function" then
                    local ok, link = pcall(getLootLink, slot)
                    if ok and link then
                        HK.HandleItemClick(link, slot)
                    end
                end
            end)
        end
    end
end

local function InstallHooks()
    if hooksInstalled then
        return
    end
    hooksInstalled = true

    -- Covers bag items and chat item links cleanly without tainting secure handlers
    if type(_G.HandleModifiedItemClick) == "function" then
        hooksecurefunc("HandleModifiedItemClick", function(link)
            if HK.enabled and link then
                HK.HandleItemClick(link, nil)
            end
        end)
    end

    -- Fallback for chat hyperlinks when HandleModifiedItemClick is not invoked
    if type(_G.ChatFrame_OnHyperlinkShow) == "function" then
        hooksecurefunc("ChatFrame_OnHyperlinkShow", function(_, link)
            if HK.enabled and link and find(tostring(link), "item:", 1, true) then
                if GetActiveCombo() ~= "NONE" then
                    HK.HandleItemClick(link, nil)
                end
            end
        end)
    end

    HookLootButtons()
end

function HK:OnEnable()
    InstallHooks()
    HookLootButtons()
end

-- Hook-only module: registers zero events.
function HK:OnDisable() end

ns.RegisterModule("hotkeys", HK)
