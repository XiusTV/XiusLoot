--[[
    Xius Loot — Raid distribution hub
    Loot tables and dungeon maps live in XiusMaps. This window keeps the
    raid-lead workflows: rolls, soft reserves, priority, trade timers,
    history, and roster.
]]

local _, ns = ...

local type = type
local pcall = pcall
local floor = math.floor
local insert = table.insert

local CreateFrame = CreateFrame
local UIParent = UIParent
local C_Timer = C_Timer

local Browser = {}
ns.Browser = Browser

local frame = nil

local function BackdropTemplate()
    return _G.BackdropTemplateMixin and "BackdropTemplate" or nil
end

local function ApplyTheme(target, role, opts)
    local lib = ns.SettingsLib and ns.SettingsLib()
    if lib and lib.ApplyFrameTheme then
        lib:ApplyFrameTheme(target, role or "dialog", opts)
        return
    end
    if target and target.SetBackdrop then
        target:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        target:SetBackdropColor(0.06, 0.06, 0.08, (opts and opts.alpha) or 0.94)
        target:SetBackdropBorderColor(0.29, 0.29, 0.31, 0.95)
    end
end

local function OpenMapsDungeons(category, instanceID, bossID)
    if WorldMapFrame and not WorldMapFrame:IsShown() then
        if type(_G.ToggleWorldMap) == "function" then
            pcall(_G.ToggleWorldMap)
        elseif WorldMapFrame.Show then
            pcall(WorldMapFrame.Show, WorldMapFrame)
        end
    end
    local mapFrame = WorldMapFrame
    local openDungeons = mapFrame and mapFrame["_xiusShowDungeons"]
    if type(openDungeons) == "function" then
        pcall(openDungeons, category, instanceID, bossID)
        return true
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            local laterFrame = WorldMapFrame
            local later = laterFrame and laterFrame["_xiusShowDungeons"]
            if type(later) == "function" then
                pcall(later, category, instanceID, bossID)
            end
        end)
    end
    return false
end

local function EnsureFrame()
    if frame then
        return frame
    end
    local f = CreateFrame("Frame", "XiusLootBrowserFrame", UIParent, BackdropTemplate())
    f:SetSize(520, 280)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not (ns.InCombat and ns.InCombat()) then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    ApplyTheme(f, "dialog", { title = "Xius Loot", alpha = 0.94 })
    if type(_G.UISpecialFrames) == "table" then
        insert(_G.UISpecialFrames, "XiusLootBrowserFrame")
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    title:SetText("Xius Loot")
    title:SetTextColor(1.0, 0.82, 0.0)

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)

    local desc = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -40)
    desc:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    desc:SetJustifyH("LEFT")
    desc:SetText("Raid loot distribution and rolls. Dungeon maps and loot tables are on the Xius Dungeons map tab.")

    local actions = {
        { text = "Open Roll Window", fn = function() if ns.UI then ns.UI.ShowRollWindow() end end },
        { text = "Toggle Trade Timers", fn = function() if ns.TradeTimers then ns.TradeTimers.ScanBags(true) end if ns.UI then ns.UI.ToggleTradeTimers() end end },
        { text = "Import Soft Reserves", fn = function() if ns.UI then ns.UI.OpenImportDialog("softres") end end },
        { text = "Import Priority List", fn = function() if ns.UI then ns.UI.OpenImportDialog("priority") end end },
        { text = "Export Loot History", fn = function() if ns.UI then ns.UI.OpenExportDialog("csv") end end },
        { text = "Import / Invite Roster", fn = function() if ns.UI then ns.UI.OpenImportDialog("roster") end end },
        { text = "Open Xius Loot Settings", fn = function() if ns.Settings then ns.Settings.Open() end end },
        { text = "Open Xius Dungeons", fn = function() OpenMapsDungeons() end },
    }
    for i = 1, #actions do
        local act = actions[i]
        local col = (i - 1) % 2
        local rowIdx = floor((i - 1) / 2)
        local btn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        btn:SetSize(230, 26)
        btn:SetPoint("TOPLEFT", f, "TOPLEFT", 16 + (col * 244), -78 - (rowIdx * 34))
        btn:SetText(act.text)
        btn:SetScript("OnClick", act.fn)
    end

    local lib = ns.SettingsLib and ns.SettingsLib()
    if lib and lib.AttachSuiteSideTabs then
        lib:AttachSuiteSideTabs(f, "loot", {
            corePage = "Loot",
            yOffset = -44,
        })
    end
    if lib and lib.RegisterThemeCallback then
        lib:RegisterThemeCallback("XiusLootDistributionShell", function()
            ApplyTheme(f, "dialog", { title = "Xius Loot", alpha = 0.94 })
        end)
    end

    f:Hide()
    frame = f
    return f
end

function Browser.RegisterMapHost(hostApi)
end

function Browser.IsMounted()
    return false
end

function Browser.MountInto(parentFrame, opts)
    return false
end

function Browser.Unmount()
end

function Browser.Refresh()
end

function Browser.Open(category, instanceID, bossID)
    OpenMapsDungeons(category, instanceID, bossID)
end

function Browser.OpenBoss(instanceID, bossID, fallbackMeta)
    OpenMapsDungeons(nil, instanceID, bossID)
end

function Browser.OpenDistribution()
    local f = EnsureFrame()
    f:Show()
    if ns.UI and ns.UI.ShowRollWindow and ns.RollTracker and ns.RollTracker.session then
        ns.UI.ShowRollWindow()
    end
end
