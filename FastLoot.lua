--[[
    Xius Loot — Gathering-Safe Fast Loot
    Takes every unlocked loot slot after the loot window opens.
    The take waits one frame so gathering, herbalism, and mining trackers
    still see LOOT_READY / LOOT_OPENED and the slot list. Loot events are
    never unregistered or suppressed.
]]

local _, ns = ...

local type = type
local pcall = pcall
local CreateFrame = CreateFrame

local FL = {}
ns.FastLoot = FL

local eventFrame = CreateFrame("Frame")
local session = 0
local busy = false

local function DB()
    return ns.db
end

local function Enabled()
    return ns.IsModuleEnabled and ns.IsModuleEnabled("fastLoot")
end

local function ShiftHeld()
    if type(IsShiftKeyDown) == "function" then
        local ok, down = pcall(IsShiftKeyDown)
        if ok and down then
            return true
        end
    end
    if type(IsModifiedClick) == "function" then
        local ok, held = pcall(IsModifiedClick, "AUTOLOOTTOGGLE")
        if ok and held then
            return true
        end
    end
    return false
end

local function MasterLootActive()
    local method
    if C_PartyInfo and type(C_PartyInfo.GetLootMethod) == "function" then
        local ok, value = pcall(C_PartyInfo.GetLootMethod)
        if ok then
            method = value
        end
    elseif type(GetLootMethod) == "function" then
        local ok, value = pcall(GetLootMethod)
        if ok then
            method = value
        end
    end
    return method == "master" or method == 2
end

local function SlotOpen(slot)
    if type(LootSlotHasItem) == "function" then
        local ok, has = pcall(LootSlotHasItem, slot)
        if ok and not has then
            return false
        end
    end
    if type(GetLootSlotInfo) == "function" then
        local ok, _, _, _, _, _, locked = pcall(GetLootSlotInfo, slot)
        if ok and locked then
            return false
        end
    end
    return true
end

local function TakeAll(token)
    if token ~= session or not Enabled() or busy then
        return
    end
    if ShiftHeld() or MasterLootActive() then
        return
    end
    local getNum = GetNumLootItems
    local lootSlot = LootSlot
    if type(getNum) ~= "function" or type(lootSlot) ~= "function" then
        return
    end
    local okCount, count = pcall(getNum)
    count = (okCount and tonumber(count)) or 0
    if count <= 0 then
        return
    end
    busy = true
    for slot = count, 1, -1 do
        if SlotOpen(slot) then
            pcall(lootSlot, slot)
        end
    end
    busy = false
end

local function QueueTake()
    if not Enabled() or ShiftHeld() or MasterLootActive() then
        return
    end
    session = session + 1
    local token = session
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(0, function()
            TakeAll(token)
        end)
    else
        TakeAll(token)
    end
end

eventFrame:SetScript("OnEvent", function(_, event)
    if event == "LOOT_CLOSED" then
        session = session + 1
        busy = false
        return
    end
    if event == "LOOT_READY" or event == "LOOT_OPENED" then
        QueueTake()
    end
end)

function FL:OnEnable()
    eventFrame:RegisterEvent("LOOT_READY")
    eventFrame:RegisterEvent("LOOT_OPENED")
    eventFrame:RegisterEvent("LOOT_CLOSED")
end

function FL:OnDisable()
    session = session + 1
    busy = false
    eventFrame:UnregisterAllEvents()
end

ns.RegisterModule("fastLoot", FL)
