----------------------------------------------------------------------------------------------------
--
--                                   Cum Effect (server side)
--
-- When an NSFW scene that has at least one penis in it ends, every participant without one gets
-- BG3SX_CUM_NORMAL or BG3SX_CUM_DRENCHED, whichever "Look" is picked in the Settings tab.
--
-- The status only raises that character's own dirt and sweat amount. The cum look itself is
-- painted by Client/CumEffect.lua, which swaps the cum textures onto that one character's skin.
-- The game's shared dirt / sweat / blood textures are never replaced, so everyone else (and this
-- character, once cleaned) keeps normal dirt, sweat and blood.
--
-- Cleaned by: the Cum Towel item, the "Clean" buttons in the Settings tab, or the console.
--
-- Visuals, and the approach of guarding the splatter values, come from CumFace /
-- CumFace Drenched by Sindae, used with permission.
--
----------------------------------------------------------------------------------------------------

CumEffect = {}

CumEffect.Status = {
    Normal   = "BG3SX_CUM_NORMAL",
    Drenched = "BG3SX_CUM_DRENCHED",
}
CumEffect.TowelTemplate = "51e539e3-1c2f-4550-a443-126791f1676b"

-- Must match SplatterDirtAmount / SplatterSweatAmount in Stats/Generated/Data/CumEffect.txt
local DIRT_AMOUNT  = 0.8
local SWEAT_AMOUNT = 1.0

-- How often covered characters are checked, in ms. A few float reads per covered character.
local GUARD_INTERVAL = 3000

local PREFIX = "[BG3SX][CumEffect] "

-- The host's choice from the Settings tab (stored client side in LocalSettings and pushed here).
-- Also kept in a mod variable so the last known choice is there right after loading a save.
CumEffect.Settings = { Enabled = false, Style = "Normal" }
local settingsFromClient = false

-- guid -> "Normal" | "Drenched"
local covered = {}

Ext.Vars.RegisterModVariable(ModuleUUID, "BG3SX_CumEffect", {
    Server = true, Client = false, SyncToClient = false, Persistent = true,
})

local function log(msg)
    _P(PREFIX .. msg)
end

--- Osiris hands characters back as "Name_<guid>" or as a bare guid depending on where the value
--- came from. Everything here keys on the bare guid.
local function Key(character)
    if type(character) == "string" then
        local guid = character:match("(%x+%-%x+%-%x+%-%x+%-%x+)$")
        if guid then return guid end
    end
    return character
end

local function VariantOf(status)
    if type(status) ~= "string" then return nil end
    status = string.upper(status)
    for variant, name in pairs(CumEffect.Status) do
        if status == name then return variant end
    end
    return nil
end

---@param character string
---@return "Normal"|"Drenched"|nil
function CumEffect.ActiveVariant(character)
    if Osi.HasActiveStatus(character, CumEffect.Status.Drenched) == 1 then return "Drenched" end
    if Osi.HasActiveStatus(character, CumEffect.Status.Normal) == 1 then return "Normal" end
    return nil
end

----------------------------------------------------------------------------------------------------
-- Persistence and client sync
----------------------------------------------------------------------------------------------------

local function Save()
    pcall(function ()
        local copy = {}
        for guid, variant in pairs(covered) do copy[guid] = variant end
        Ext.Vars.GetModVariables(ModuleUUID).BG3SX_CumEffect = {
            Settings = { Enabled = CumEffect.Settings.Enabled, Style = CumEffect.Settings.Style },
            Covered = copy,
        }
    end)
end

local function Load()
    local ok, data = pcall(function () return Ext.Vars.GetModVariables(ModuleUUID).BG3SX_CumEffect end)
    if not ok or type(data) ~= "table" then return end

    if not settingsFromClient and type(data.Settings) == "table" then
        CumEffect.Settings.Enabled = data.Settings.Enabled == true
        CumEffect.Settings.Style = CumEffect.Status[data.Settings.Style] and data.Settings.Style or "Normal"
    end
    if type(data.Covered) == "table" then
        for guid, variant in pairs(data.Covered) do
            if CumEffect.Status[variant] then covered[guid] = variant end
        end
    end
end

local function DisplayName(guid)
    local ok, name = pcall(function () return Locale.GetTranslatedString(Osi.GetDisplayName(guid)) end)
    if ok and type(name) == "string" and name ~= "" then return name end
    return guid
end

function CumEffect.BroadcastState()
    local list = {}
    for guid, variant in pairs(covered) do
        list[#list + 1] = { Guid = guid, Variant = variant, Name = DisplayName(guid) }
    end
    table.sort(list, function (a, b) return a.Name < b.Name end)
    pcall(function () Event.CumEffectState:Broadcast({ Covered = list }) end)
end

----------------------------------------------------------------------------------------------------
-- Splatter values
--
-- Dirt and sweat are floats on the character (bg3se Visual.h):
--   SplatterBaseState   esv::splatter::BaseStateComponent   .State.{Dirt,Sweat,...}  server only
--   SplatterState       eoc::splatter::StateComponent       .State.{Dirt,Sweat,...}  replicated
--   SplatterSweatChange eoc::splatter::SweatChangeComponent .Sweat                   server only
-- A wash (soap, long rest, scripted scenes) can drive them below zero, after which the status's
-- amount never climbs back to a visible value. The guard below puts them back.
----------------------------------------------------------------------------------------------------

local function ReadChannel(entity, channel)
    local base, current
    local c = entity.SplatterBaseState
    if c then base = c.State[channel] end
    c = entity.SplatterState
    if c then current = c.State[channel] end
    return base, current
end

local function WriteChannels(entity, values)
    for _, component in ipairs({ "SplatterBaseState", "SplatterState" }) do
        local c = entity[component]
        if c then
            for channel, value in pairs(values) do
                c.State[channel] = value
            end
            -- Only eoc::splatter::StateComponent replicates; flagging the others logs an error.
            if component == "SplatterState" then
                entity:Replicate(component)
            end
        end
    end
end

local function ClearPendingSweat(entity)
    local change = entity.SplatterSweatChange
    if change then change.Sweat = 0.0 end
end

--- Puts dirt and sweat back up to the status's amount if something washed them off.
local function GuardCharacter(guid)
    local entity = Ext.Entity.Get(guid)
    if not entity then return end -- not loaded right now (other region); nothing to do

    if not CumEffect.ActiveVariant(guid) then return end

    local fixes = {}
    for channel, expected in pairs({ Dirt = DIRT_AMOUNT, Sweat = SWEAT_AMOUNT }) do
        local base, current = ReadChannel(entity, channel)
        local lowest = math.min(base or 0, current or 0)
        if lowest < expected * 0.5 then
            fixes[channel] = expected
        end
    end
    if next(fixes) then
        ClearPendingSweat(entity)
        WriteChannels(entity, fixes)
    end
end

local function StartGuard()
    Ext.Timer.WaitFor(GUARD_INTERVAL, function ()
        for guid in pairs(covered) do
            pcall(GuardCharacter, guid)
        end
        StartGuard()
    end)
end

----------------------------------------------------------------------------------------------------
-- Covering and cleaning
----------------------------------------------------------------------------------------------------

--- The effect is gone: leave the character clean (exactly 0, never negative) and tell clients
--- to put the vanilla textures back.
local function Uncover(guid)
    local entity = Ext.Entity.Get(guid)
    if entity then
        ClearPendingSweat(entity)
        WriteChannels(entity, { Dirt = 0.0, Sweat = 0.0 })
    end
    if covered[guid] then
        covered[guid] = nil
        Save()
        CumEffect.BroadcastState()
    end
end

--- Re-reads the statuses and updates the covered list to match.
local function Recheck(guid)
    local variant = CumEffect.ActiveVariant(guid)
    if variant then
        if covered[guid] ~= variant then
            covered[guid] = variant
            Save()
            CumEffect.BroadcastState()
        end
    elseif Ext.Entity.Get(guid) then
        Uncover(guid)
    end
end

--- Makes sure the party has a towel to clean up with. Covered NPCs hand theirs to the host.
function CumEffect.EnsureTowel(character)
    pcall(function ()
        local holder = character
        if Osi.IsPartyMember(holder, 1) ~= 1 then
            holder = Osi.GetHostCharacter()
        end
        if not holder then return end
        if (Osi.TemplateIsInPartyInventory(CumEffect.TowelTemplate, holder, 0) or 0) > 0 then return end
        Osi.TemplateAddTo(CumEffect.TowelTemplate, holder, 1, 1)
    end)
end

---@param character string
---@param variant? "Normal"|"Drenched"
function CumEffect.Apply(character, variant)
    if not CumEffect.Status[variant] then variant = "Normal" end
    local guid = Key(character)
    -- Both statuses share a StackId with StackType Overwrite, so this replaces the other look.
    Osi.ApplyStatus(guid, CumEffect.Status[variant], -1, 1)
    CumEffect.EnsureTowel(guid)
end

---@param character string
function CumEffect.Clean(character)
    local guid = Key(character)
    Osi.RemoveStatus(guid, CumEffect.Status.Normal)
    Osi.RemoveStatus(guid, CumEffect.Status.Drenched)

    if Ext.Entity.Get(guid) then
        -- StatusRemoved normally does the rest; this also covers a stale entry with no status.
        Ext.Timer.WaitFor(600, function () Recheck(guid) end)
    elseif covered[guid] then
        -- Not loaded (other region): drop it from the list now, the status goes when they load.
        covered[guid] = nil
        Save()
        CumEffect.BroadcastState()
    end
end

function CumEffect.CleanAll()
    local guids = {}
    for guid in pairs(covered) do guids[#guids + 1] = guid end
    for _, guid in ipairs(guids) do CumEffect.Clean(guid) end
end

--- Called from Scene:Destroy.
---@param sceneType string - "SFW" or "NSFW"
---@param entities string[] - the characters that were in the scene
function CumEffect.OnSceneEnded(sceneType, entities)
    if not CumEffect.Settings.Enabled then return end
    if sceneType ~= "NSFW" then return end
    if type(entities) ~= "table" or #entities < 2 then return end

    local hasPenis = false
    local receivers = {}
    for _, character in ipairs(entities) do
        local ok, penis = pcall(Entity.HasPenis, Entity, character)
        if ok then
            if penis then
                hasPenis = true
            else
                receivers[#receivers + 1] = character
            end
        end
    end
    if not hasPenis or #receivers == 0 then return end

    local style = CumEffect.Settings.Style
    -- Scene:Destroy teleports everyone back and cancels their animations first; give that a
    -- moment so the status lands once they are back to normal.
    Ext.Timer.WaitFor(1000, function ()
        for _, character in ipairs(receivers) do
            local ok, err = pcall(CumEffect.Apply, character, style)
            if not ok then log("could not apply to " .. tostring(character) .. ": " .. tostring(err)) end
        end
    end)
end

----------------------------------------------------------------------------------------------------
-- Listeners
----------------------------------------------------------------------------------------------------

Ext.Osiris.RegisterListener("StatusApplied", 4, "after", function (object, status)
    local variant = VariantOf(status)
    if not variant then return end
    local guid = Key(object)
    if covered[guid] ~= variant then
        covered[guid] = variant
        Save()
        CumEffect.BroadcastState()
    end
end)

-- Delayed: the engine applies a removal's splatter change after this event fires, and a look
-- switch (Normal <-> Drenched) removes the old status right before the new one lands.
Ext.Osiris.RegisterListener("StatusRemoved", 4, "after", function (object, status)
    if not VariantOf(status) then return end
    local guid = Key(object)
    Ext.Timer.WaitFor(500, function () Recheck(guid) end)
end)

local function ScanParty()
    local ok, rows = pcall(function () return Osi.DB_PartyMembers:Get(nil) end)
    if not ok or not rows then return end
    for _, row in pairs(rows) do
        local guid = row[1] and Key(row[1])
        local variant = guid and CumEffect.ActiveVariant(guid)
        if variant then covered[guid] = variant end
    end
end

Ext.Osiris.RegisterListener("LevelGameplayStarted", 2, "after", function ()
    Load()
    ScanParty()
    -- Drop saved entries whose character is here but no longer has the status.
    for guid in pairs(covered) do
        if Ext.Entity.Get(guid) and not CumEffect.ActiveVariant(guid) then
            covered[guid] = nil
        end
    end
    Save()
    -- Twice, in case a client's Lua is still starting when the first one goes out.
    Ext.Timer.WaitFor(1500, CumEffect.BroadcastState)
    Ext.Timer.WaitFor(8000, CumEffect.BroadcastState)
end)

Event.CumEffectSettings:SetHandler(function (payload)
    if type(payload) ~= "table" then return end
    CumEffect.Settings.Enabled = payload.Enabled == true
    CumEffect.Settings.Style = CumEffect.Status[payload.Style] and payload.Style or "Normal"
    settingsFromClient = true
    Save()
end)

Event.CumEffectClean:SetHandler(function (payload)
    if type(payload) ~= "table" then return end
    if payload.All then
        CumEffect.CleanAll()
    elseif type(payload.Guid) == "string" then
        CumEffect.Clean(payload.Guid)
    end
end)

Event.CumEffectRequestState:SetHandler(function ()
    CumEffect.BroadcastState()
end)

-- Started at bootstrap so it also survives the console's `reset`.
StartGuard()

----------------------------------------------------------------------------------------------------
-- Console (server context)
--   !bg3sxcum apply [normal|drenched]   cover the host character
--   !bg3sxcum clean [all]               clean the host character (or everyone)
--   !bg3sxcum show                      print settings, covered characters and their dirt/sweat
----------------------------------------------------------------------------------------------------

Ext.RegisterConsoleCommand("bg3sxcum", function (_, cmd, arg)
    local host = Osi.GetHostCharacter()
    if cmd == "apply" then
        local variant = (arg and string.lower(arg) == "drenched") and "Drenched" or "Normal"
        CumEffect.Apply(host, variant)
        log("applied " .. variant .. " to " .. tostring(host))
    elseif cmd == "clean" then
        if arg == "all" then CumEffect.CleanAll() else CumEffect.Clean(host) end
        log("cleaning")
    elseif cmd == "show" then
        log(("settings: Enabled=%s Style=%s (from client this session: %s)"):format(
            tostring(CumEffect.Settings.Enabled), CumEffect.Settings.Style, tostring(settingsFromClient)))
        local any = false
        for guid, variant in pairs(covered) do
            any = true
            local entity = Ext.Entity.Get(guid)
            local line = ("%s %s [%s]"):format(DisplayName(guid), guid, variant)
            if entity then
                for _, channel in ipairs({ "Dirt", "Sweat", "Blood" }) do
                    local base, current = ReadChannel(entity, channel)
                    line = line .. (" %s base=%s current=%s"):format(channel, tostring(base), tostring(current))
                end
            else
                line = line .. " (not loaded)"
            end
            log(line)
        end
        if not any then log("nobody is covered") end
    else
        log("usage: !bg3sxcum apply [normal|drenched] | !bg3sxcum clean [all] | !bg3sxcum show")
    end
end)
