----------------------------------------------------------------------------------------------------
--
--                                   Cum Effect (client side)
--
-- Paints the cum look onto ONE character at a time. The server says who is covered and with
-- which look (Server/Classes/CumEffect.lua); this file only paints.
--
--   skin materials     the dirt / sweat mask textures are swapped for the cum ones with
--                      AppliedMaterial:SetTexture2D, and DirtColor is tinted white
--   other materials    (hair, clothing, ...) their dirt is hidden while covered, since the status
--                      raises dirt on the whole character and it would show as brown dirt there
--
-- Every write goes to that character's own material instances, so the game's shared textures
-- and every other character are left alone. Blood masks are never touched. When the effect ends
-- the vanilla textures and color are put back.
--
-- The engine rebuilds material instances on armor swaps, level loads, LOD changes, dialog
-- cameras and the character sheet, which drops our changes. A loop re-applies them.
--
-- Based on CumFace's client script by Sindae (used with permission).
--
----------------------------------------------------------------------------------------------------

CumEffectClient = {}

local PREFIX = "[BG3SX][CumEffect:C] "
local REAPPLY_MS = 2000

-- The white tint. Each look uses a very slightly different value so the loop can tell, from the
-- live DirtColor alone, whether an instance is already painted with the right look. Different
-- by 0.002, invisible on screen.
local MARK = {
    Normal   = { 0.961, 0.959, 0.960 },
    Drenched = { 0.959, 0.961, 0.960 },
}

-- Vanilla texture resource ID -> slot. These are the ones CumFace used to overwrite for everyone.
-- The blood masks (DIRT_BloodMask_MSK, EPI_DU_BloodMask_*) are left out on purpose.
local VANILLA = {
    ["ae024059-8a8c-3e91-2b98-e6cbd4f808c4"] = "DirtMask",   -- DIRT_DirtMask_MSKA
    ["7c850182-9bbc-bdee-22f1-706d81d4d2cb"] = "DirtBody",   -- SKIN_Shared_Dirt_Body_MSK
    ["12e87a92-2595-9583-5c86-9e60dec03757"] = "DirtHead",   -- SKIN_Shared_Dirt_Head_MSKA
    ["b17053a6-dd9f-c21e-fffb-0952a0a3411f"] = "Sweat",      -- SKIN_Shared_Sweat_MSK
    ["dca2458a-a3d7-290b-f7cf-2b75c03a42ae"] = "BodySweat",  -- SKIN_Shared_Body_Sweat_MSK
}
local VANILLA_BY_SLOT = {}
for id, slot in pairs(VANILLA) do VANILLA_BY_SLOT[slot] = id end

-- Our copies, under their own IDs (Public/BG3SX/Content/Assets/Characters/Textures/[PAK]_CumEffect)
local REPLACEMENT = {
    Normal = {
        DirtMask  = "c6aa5590-f9ff-47ab-bfdc-280799097afc",
        DirtBody  = "89a29085-b224-49f9-9fbb-8c19e8c6865a",
        DirtHead  = "dce6eef2-f938-4b34-8a85-90c722fed794",
        Sweat     = "43d26fff-7008-48b2-85a9-e3748e53122d",
        BodySweat = "4d372dce-cb6d-4432-b102-d5d89db56cea",
    },
    Drenched = {
        DirtMask  = "c6aa5590-f9ff-47ab-bfdc-280799097afc",
        DirtBody  = "bf87af3d-97de-4cc9-a829-eaf6b6fc56e6",
        DirtHead  = "9c5df0ee-e65d-400a-9527-53a3a95c2fbc",
        Sweat     = "d1bd63fa-2126-4fb6-9b1a-1e2a851294fd",
        BodySweat = "167ba827-db43-4fd1-92a1-4842801c5cd4",
    },
}
local OURS = {}
for _, set in pairs(REPLACEMENT) do
    for slot, id in pairs(set) do OURS[id] = slot end
end

-- A material counts as skin when its resource's SourceFile contains one of these (lowercase) and
-- none of SKIN_EXCLUDE. Every character's skin traces back to a shared parent definition such as
-- "Public/Shared/Assets/Materials/Characters/CHAR_Skin_Head_v3.lsf".
local SKIN_SOURCES = { "char_skin_body", "char_skin_head" }
local SKIN_EXCLUDE = { "creature" }

-- guid -> "Normal" | "Drenched", as last sent by the server
local covered = {}
-- guid -> { [material name] = {r,g,b} } original DirtColor, for putting it back
local originals = {}
-- Render doubles (dialog dummies, character sheet paperdoll): { entity, kind, source }
local dummies = {}
-- One log line per failing material/param, not one every loop
local reportedFailures = {}

CumEffectClient.List = {}

local function log(msg)
    _P(PREFIX .. msg)
end

local function Try(fn, ...)
    local ok, v = pcall(fn, ...)
    if ok and v ~= nil then return v end
    return nil
end

local L = function (handle, fallback) return Locale.GetTranslatedString(handle, fallback) end

----------------------------------------------------------------------------------------------------
-- Materials
----------------------------------------------------------------------------------------------------

--- Calls fn(renderable, origin) for every renderable of a visual, attachments (head, hair,
--- equipment) included.
local function EachRenderable(visual, fn, origin)
    if not visual then return end
    origin = origin or "root"
    for _, desc in ipairs(visual.ObjectDescs) do
        if desc.Renderable then fn(desc.Renderable, origin) end
    end
    for i, att in ipairs(visual.Attachments) do
        local label = tostring(att.Attach or "")
        if label == "" then label = tostring(i) end
        EachRenderable(att.Visual, fn, "attach:" .. label)
    end
end

local function EntityVisual(entity)
    local comp = entity and entity.Visual
    return comp and comp.Visual
end

local function GetVisual(guid)
    return EntityVisual(Try(Ext.Entity.Get, guid))
end

local function FindVector3(mat, name)
    for _, p in ipairs(mat.Parameters.Vector3Parameters) do
        if p.ParameterName == name then return p end
    end
end

local function FindScalar(mat, name)
    for _, p in ipairs(mat.Parameters.ScalarParameters) do
        if p.ParameterName == name then return p end
    end
end

-- material GUID -> { path, skin, slots = { {Param, Slot}, ... } }. Resolved once per GUID.
local materialInfo = {}

local function MaterialInfo(mat)
    local key = tostring(mat.Name)
    local info = materialInfo[key]
    if info then return info end

    -- Unresolvable materials count as skin: tinting is the safe choice, hiding dirt is the risky one.
    info = { path = "?", skin = true, slots = {} }

    local ok, res = pcall(Ext.Resource.Get, key, "Material")
    if ok and res then
        local path = Try(function () return tostring(res.SourceFile) end)
        if path then
            info.path = path
            local lower = string.lower(path)
            info.skin = false
            for _, pattern in ipairs(SKIN_SOURCES) do
                if lower:find(pattern, 1, true) then info.skin = true break end
            end
            if info.skin then
                for _, pattern in ipairs(SKIN_EXCLUDE) do
                    if lower:find(pattern, 1, true) then info.skin = false break end
                end
            end
        end
    end

    -- Which texture parameters hold a dirt / sweat mask. Matched by texture ID, so the parameter
    -- names don't matter. Also accepts our own IDs in case this instance is already swapped.
    pcall(function ()
        for _, p in ipairs(mat.Parameters.Texture2DParameters) do
            local id = tostring(p.ID)
            local slot = VANILLA[id] or OURS[id]
            if slot then
                info.slots[#info.slots + 1] = { Param = p.ParameterName, Slot = slot }
            end
        end
    end)

    materialInfo[key] = info
    return info
end

local function SameColor(a, b)
    return a and b
        and math.abs(a[1] - b[1]) < 0.0004
        and math.abs(a[2] - b[2]) < 0.0004
        and math.abs(a[3] - b[3]) < 0.0004
end

local function SetTextures(applied, info, set, matKey)
    for _, entry in ipairs(info.slots) do
        local target = set[entry.Slot]
        local ok, result = pcall(applied.SetTexture2D, applied, entry.Param, target)
        if not ok or result == false then
            local id = matKey .. "/" .. tostring(entry.Param)
            if not reportedFailures[id] then
                reportedFailures[id] = true
                log(("SetTexture2D(%s -> %s) failed on material %s: %s"):format(
                    tostring(entry.Param), target, matKey, ok and "returned false" or tostring(result)))
            end
        end
    end
end

--- Paints one visual with `variant`. `saved` collects original DirtColors for undo; pass nil for
--- render doubles, which the engine destroys rather than us restoring.
local function PaintVisual(visual, variant, saved)
    local mark = MARK[variant]
    local set = REPLACEMENT[variant]
    if not mark or not set then return end

    EachRenderable(visual, function (renderable)
        for _, applied in ipairs(renderable.AppliedMaterials) do
            local mat = applied.Material
            if mat and FindVector3(mat, "DirtColor") then
                local key = tostring(mat.Name)
                local info = MaterialInfo(mat)
                if info.skin then
                    local live = applied:GetVector3("DirtColor")
                    -- Already painted with this look since the instance was last rebuilt: skip, so
                    -- the textures aren't re-bound every loop.
                    if not SameColor(live, mark) then
                        if saved and saved[key] == nil and not SameColor(live, MARK.Normal)
                            and not SameColor(live, MARK.Drenched) then
                            local color = live or Try(function () return FindVector3(mat, "DirtColor").BaseValue end)
                            if color then saved[key] = { color[1], color[2], color[3] } end
                        end
                        SetTextures(applied, info, set, key)
                        applied:SetVector3("DirtColor", mark)
                        -- The parameter block too: photo mode clones the character from it.
                        pcall(function () mat:SetVector3("DirtColor", mark) end)
                    end
                elseif FindScalar(mat, "Dirt") then
                    -- The engine keeps driving Dirt from the splatter value, so this is re-done
                    -- every loop. Not restored afterwards: the engine reconciles it by itself.
                    applied:SetScalar("Dirt", 0.0)
                end
            end
        end
    end)
end

local function PaintCharacter(guid)
    local variant = covered[guid]
    local visual = GetVisual(guid)
    if not variant or not visual then return end
    originals[guid] = originals[guid] or {}
    PaintVisual(visual, variant, originals[guid])
end

--- Puts vanilla textures and the original DirtColor back on whatever instances still exist.
local function RestoreCharacter(guid)
    local visual = GetVisual(guid)
    local saved = originals[guid] or {}
    if visual then
        EachRenderable(visual, function (renderable)
            for _, applied in ipairs(renderable.AppliedMaterials) do
                local mat = applied.Material
                if mat and FindVector3(mat, "DirtColor") then
                    local key = tostring(mat.Name)
                    local info = MaterialInfo(mat)
                    if info.skin then
                        local live = applied:GetVector3("DirtColor")
                        if SameColor(live, MARK.Normal) or SameColor(live, MARK.Drenched) then
                            SetTextures(applied, info, VANILLA_BY_SLOT, key)
                            local color = saved[key]
                            if color then
                                applied:SetVector3("DirtColor", color)
                                pcall(function () mat:SetVector3("DirtColor", color) end)
                            end
                        end
                    end
                end
            end
        end)
    end
    originals[guid] = nil
end

----------------------------------------------------------------------------------------------------
-- Render doubles (dialog dummies, character sheet paperdoll)
--
-- The engine renders characters through separate entities in dialogs (TLPreviewDummy) and the
-- character sheet (ClientPaperdoll), each with fresh material instances. They don't link back to
-- the character by guid, so both sides are matched by root template and visual resource.
----------------------------------------------------------------------------------------------------

local DOUBLE_KINDS = { "TLPreviewDummy", "ClientPaperdoll" }

local function IdentityKeys(entity)
    local keys = {}
    local function add(v)
        if v ~= nil then
            local s = tostring(v)
            if s ~= "" and s ~= "NULL_00000000-0000-0000-0000-000000000000" then keys[s] = true end
        end
    end
    add(Try(function () return entity.GameObjectVisual.RootTemplateId end))
    add(Try(function () return entity.Visual.Visual.VisualResource.Guid end))
    add(Try(function () return entity.TLPreviewDummy.OriginalCharacterTemplate end))
    add(Try(function () return entity.TLPreviewDummy.SourceTemplateOverride end))
    add(Try(function () return entity.TLPreviewDummy.VisualResourceId end))
    return keys
end

local coveredKeys = {}
local function RefreshCoveredKeys()
    coveredKeys = {}
    for guid in pairs(covered) do
        local entity = Try(Ext.Entity.Get, guid)
        if entity then
            for key in pairs(IdentityKeys(entity)) do coveredKeys[key] = guid end
        end
    end
end

local function PaintDouble(d)
    local visual = EntityVisual(d.entity)
    if not visual then return end
    d.source = nil
    for key in pairs(IdentityKeys(d.entity)) do
        if coveredKeys[key] then d.source = coveredKeys[key] break end
    end
    if d.source and covered[d.source] then
        pcall(PaintVisual, visual, covered[d.source], nil)
    end
end

local function TrackDouble(entity, kind)
    for _, d in ipairs(dummies) do
        if d.entity == entity then return d end
    end
    local d = { entity = entity, kind = kind, source = nil }
    dummies[#dummies + 1] = d
    return d
end

--- A level holds ~1000 TLPreviewDummy placeholders, nearly all without a visual; only the ones
--- with a visual are rendering anything.
local function SweepDoubles()
    for _, kind in ipairs(DOUBLE_KINDS) do
        local handles = Try(Ext.Entity.GetAllEntitiesWithComponent, kind)
        if handles then
            for _, entity in ipairs(handles) do
                if EntityVisual(entity) then TrackDouble(entity, kind) end
            end
        end
    end
end

for _, kind in ipairs(DOUBLE_KINDS) do
    Ext.Entity.OnCreateDeferred(kind, function (entity)
        if not next(covered) then return end
        local d = TrackDouble(entity, kind)
        -- Dialog cameras cut straight to the character; a few quick retries beat the loop.
        for _, delay in ipairs({ 100, 400, 1000 }) do
            Ext.Timer.WaitFor(delay, function ()
                RefreshCoveredKeys()
                PaintDouble(d)
            end)
        end
    end)
end

----------------------------------------------------------------------------------------------------
-- Reapply loop
----------------------------------------------------------------------------------------------------

local function Reapply()
    if not next(covered) then
        dummies = {}
        return
    end
    for guid in pairs(covered) do
        pcall(PaintCharacter, guid)
    end
    RefreshCoveredKeys()
    SweepDoubles()
    local alive = {}
    for _, d in ipairs(dummies) do
        if Try(function () return d.entity[d.kind] ~= nil end) and EntityVisual(d.entity) then
            alive[#alive + 1] = d
            PaintDouble(d)
        end
    end
    dummies = alive
end

local function StartLoop()
    Ext.Timer.WaitFor(REAPPLY_MS, function ()
        pcall(Reapply)
        StartLoop()
    end)
end
StartLoop()

----------------------------------------------------------------------------------------------------
-- Server messages and settings
----------------------------------------------------------------------------------------------------

Event.CumEffectState:SetHandler(function (payload)
    if type(payload) ~= "table" then return end
    local list = payload.Covered or {}
    local new = {}
    for _, e in ipairs(list) do
        if e.Guid and REPLACEMENT[e.Variant] then new[e.Guid] = e.Variant end
    end
    for guid in pairs(covered) do
        if not new[guid] then pcall(RestoreCharacter, guid) end
    end
    covered = new
    CumEffectClient.List = list
    for guid in pairs(covered) do pcall(PaintCharacter, guid) end
    pcall(CumEffectClient.RefreshList)
end)

---@return {Enabled:boolean, Style:"Normal"|"Drenched"}
function CumEffectClient.GetSettings()
    local s = LocalSettings:GetOr({ Enabled = false, Style = "Normal" }, "CumEffect")
    return { Enabled = s.Enabled == true, Style = (s.Style == "Drenched") and "Drenched" or "Normal" }
end

function CumEffectClient.PushSettings()
    pcall(function () Event.CumEffectSettings:SendToServer(CumEffectClient.GetSettings()) end)
end

function CumEffectClient.SetSetting(field, value)
    local s = LocalSettings:GetOr({ Enabled = false, Style = "Normal" }, "CumEffect")
    s[field] = value
    LocalSettings:AddOrChange("CumEffect", s)
    CumEffectClient.PushSettings()
end

Ext.Events.SessionLoaded:Subscribe(function ()
    -- Several spaced attempts: a request that lands while the server is still restoring the save
    -- gets an incomplete answer.
    for _, delay in ipairs({ 2000, 6000, 15000 }) do
        Ext.Timer.WaitFor(delay, function ()
            -- Only the host's settings decide; other players change them through the UI.
            local isHost = Try(Ext.Net.IsHost)
            if isHost ~= false then CumEffectClient.PushSettings() end
            pcall(function () Event.CumEffectRequestState:SendToServer({}) end)
        end)
    end
end)

----------------------------------------------------------------------------------------------------
-- Settings tab section (called from Client/Tabs/SettingsTab.lua)
----------------------------------------------------------------------------------------------------

local function VariantLabel(variant)
    if variant == "Drenched" then return L("h65077090g51e9g4ffdga020g0bf6a1aaa0e9", "Drenched") end
    return L("h137ae4d4g893fg4e04gaa61gc711c55f0d02", "Normal")
end

---@param tab ExtuiTabItem
function CumEffectClient.BuildSettingsUI(tab)
    local group = tab:AddGroup("CumEffectSettings")
    group:AddSeparatorText(L("hfdbaee50g6202g425egbafegaa40b8660ba3", "Cum Effect"))

    local settings = CumEffectClient.GetSettings()

    local enable = group:AddCheckbox(L("hfd1d3531g7abdg4872gbe77g2f2c5b4beaf9", "Cover characters after a scene"))
    enable.Checked = settings.Enabled
    enable:Tooltip():AddText(L("h91b12bb5ga0adg49afga61cg90f197ab19d5",
        "When a scene that has a penis in it ends, every partner without one is left covered in cum."))
    enable.OnChange = function ()
        CumEffectClient.SetSetting("Enabled", enable.Checked)
    end

    local style = group:AddCombo(L("h12540ca4gdc44g44fdga1a3g504954212d4c", "Look"))
    style.Options = { VariantLabel("Normal"), VariantLabel("Drenched") }
    style.SelectedIndex = settings.Style == "Drenched" and 1 or 0
    style.OnChange = function ()
        CumEffectClient.SetSetting("Style", style.SelectedIndex == 1 and "Drenched" or "Normal")
    end

    group:AddText(L("h00ef20aeg0ec5g4e77g9fbag05e16ffeb4d4", "Covered right now:"))
    CumEffectClient.ListGroup = group:AddGroup("CumEffectCovered")
    CumEffectClient.RefreshList()

    pcall(function () Event.CumEffectRequestState:SendToServer({}) end)
end

function CumEffectClient.RefreshList()
    local holder = CumEffectClient.ListGroup
    if not holder then return end
    UI.DestroyChildren(holder)

    local list = CumEffectClient.List or {}
    if #list == 0 then
        holder:AddText(L("h1fc871bcg40e3g4adcg9116g587841f1d752", "Nobody is covered right now."))
        return
    end

    for _, e in ipairs(list) do
        local guid = e.Guid
        local clean = holder:AddButton(L("h30532a67g6e7bg4dd9g905dg0ba8bd52a195", "Clean"))
        clean.IDContext = "BG3SX_CumClean_" .. guid
        clean.OnClick = function ()
            Event.CumEffectClean:SendToServer({ Guid = guid })
        end
        local label = holder:AddText(("%s (%s)"):format(e.Name or guid, VariantLabel(e.Variant)))
        label.SameLine = true
    end

    local all = holder:AddButton(L("he297b993g4333g4f38gbd6cg881f4921584a", "Clean Everyone"))
    all.IDContext = "BG3SX_CumCleanAll"
    all.OnClick = function ()
        Event.CumEffectClean:SendToServer({ All = true })
    end
end

----------------------------------------------------------------------------------------------------
-- Console (client context: type `client` in the SE console first)
--   !bg3sxcumc dump [guid]                 list the dirt/sweat texture slots on a character's
--                                          materials and whether they are swapped
--   !bg3sxcumc test <normal|drenched|off>  paint the controlled character locally, no status.
--                                          A pure visual test of the per-character swap.
----------------------------------------------------------------------------------------------------

local function ControlledGuid()
    local c = Try(_C)
    local guid = c and Try(function () return c.Uuid.EntityUuid end)
    if guid then return guid end
    local handles = Try(Ext.Entity.GetAllEntitiesWithComponent, "ClientControl") or {}
    for _, entity in ipairs(handles) do
        guid = Try(function () return entity.Uuid.EntityUuid end)
        if guid then return guid end
    end
end

Ext.RegisterConsoleCommand("bg3sxcumc", function (_, cmd, arg)
    if cmd == "dump" then
        local guid = arg or ControlledGuid()
        local visual = guid and GetVisual(guid)
        if not visual then log("no visual - pass a character guid") return end
        log(("%s covered=%s"):format(guid, tostring(covered[guid])))
        local seen = {}
        EachRenderable(visual, function (renderable, origin)
            for _, applied in ipairs(renderable.AppliedMaterials) do
                local mat = applied.Material
                local key = mat and tostring(mat.Name)
                if key and not seen[key] and FindVector3(mat, "DirtColor") then
                    seen[key] = true
                    local info = MaterialInfo(mat)
                    local live = applied:GetVector3("DirtColor")
                    local state = "vanilla"
                    if SameColor(live, MARK.Normal) then state = "PAINTED Normal"
                    elseif SameColor(live, MARK.Drenched) then state = "PAINTED Drenched" end
                    log(("%s (%s) %s <%s> %s"):format(key, origin, info.skin and "SKIN" or "other",
                        info.path, state))
                    for _, entry in ipairs(info.slots) do
                        log(("    slot %-9s param %s"):format(entry.Slot, tostring(entry.Param)))
                    end
                    if #info.slots == 0 and info.skin then
                        -- Nothing matched: print every texture param so we can see where the
                        -- dirt / sweat masks actually are on this material.
                        pcall(function ()
                            for _, p in ipairs(mat.Parameters.Texture2DParameters) do
                                log(("    (no slot) %s = %s"):format(tostring(p.ParameterName), tostring(p.ID)))
                            end
                        end)
                    end
                end
            end
        end)
    elseif cmd == "test" then
        local guid = ControlledGuid()
        if not guid then log("no controlled character") return end
        local variant = arg and string.lower(arg)
        if variant == "off" then
            covered[guid] = nil
            RestoreCharacter(guid)
            log("test off (the next server update decides again)")
        else
            covered[guid] = (variant == "drenched") and "Drenched" or "Normal"
            PaintCharacter(guid)
            log("test painted " .. covered[guid] .. " on " .. guid .. " - dirt/sweat values come from the status, so")
            log("for the full look use the server command `!bg3sxcum apply` instead")
        end
    else
        log("usage: !bg3sxcumc dump [guid] | !bg3sxcumc test <normal|drenched|off>")
    end
end)

return CumEffectClient
