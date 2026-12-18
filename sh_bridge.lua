--[[
GM:FM PAC3 Bridge — shared helpers (Phase 1: reading the PAC3 part tree of a scene object).

Everything here is read-only and defensive:
  * GMFM (SPeditor) is loaded by the Workshop addon as lua/autorun/speditor_init.lua — it may or
    may not be present, so every entry point checks for it instead of assuming;
  * PAC3 parts are plain Lua tables created by pac.CreatePart (base_part.lua) with IsValid(),
    GetName(), GetChildren(); their public fields are read through pcall so that a part class
    that throws in GetName cannot break the editor's interface;
  * root parts come from two sources (PB.Roots): ent.pac_outfits (GMFM's saved outfits and
    previews attached through pac.SetupENT / AttachPACPart in integration_tools.lua) and
    PAC3's own outfits — parts applied with PAC3's editor on an entity live in the local
    player's part pool with their root group targeting the entity index (OwnerName), not in
    ent.pac_outfits at all (PB.PacRoots).
]]
GMFMPB = GMFMPB or {}
local PB = GMFMPB

PB.COMP_ID  = "pacbridge"          -- id of the SPeditor component (must match init file)
PB.PAGE_ID  = "pacbridge_tree"     -- id of the left-panel page (sheet id in the left window)
PB.MAX_DEPTH = 32                  -- a guard against a part tree that points at itself

-- Console message with the addon's prefix (client console)
function PB.Log(...)
	MsgC(Color(120, 200, 255), "[GMFM PAC Bridge] ", ...)
	MsgC("\n")
end

-- GMFM core is loaded (SPeditor.Component exists only after speditor_init.lua ran)
function PB.Ready()
	local S = rawget(_G, "SPeditor")
	return istable(S) and isfunction(S.Component)
end

-- PAC3 is loaded far enough to have parts. If it is absent, the tree simply stays empty: the
-- addon must not depend on PAC3 to start (GMFM itself keeps working without it).
function PB.PACReady()
	local p = rawget(_G, "pac")
	return istable(p) and isfunction(p.CreatePart)
end

-- The object selected in the editor (SPeditor.Client.selected is GMFM's own selection state)
function PB.Selected()
	local S = rawget(_G, "SPeditor")
	local C = istable(S) and S.Client
	local ent = istable(C) and C.selected
	if IsValid(ent) then return ent end
end

-- The name GMFM shows for an object (C.DisplayName). GMFM may answer "—" for an object it does
-- not list (a mis-timed selection right after the editor state changed), so a broken answer is
-- ignored and the object's own networked name / model file / class is used instead.
function PB.Display(ent)
	if not IsValid(ent) then return "—" end
	local S = rawget(_G, "SPeditor")
	local C = istable(S) and S.Client
	if istable(C) and isfunction(C.DisplayName) then
		local ok, name = pcall(C.DisplayName, C, ent)
		if ok and isstring(name) and name ~= "" and name ~= "—" then return name end
	end
	-- GMFM keeps the name given in the editor in SPeditor_Name (cl_scene.lua, BuildEntityList)
	local okC, custom = pcall(ent.GetNW2String, ent, "SPeditor_Name", "")
	if okC and isstring(custom) and custom ~= "" then return custom end
	local okM, model = pcall(ent.GetModel, ent)
	if okM and isstring(model) and model ~= "" then
		local base = string.StripExtension(string.GetFileFromFilename(model) or "")
		if isstring(base) and base ~= "" then return base .. " " .. ent:EntIndex() end
	end
	return ent:GetClass() .. " " .. ent:EntIndex()
end

-- A live PAC3 part is a table with IsValid() (base_part.lua); stale slots may hold NULL or
-- an invalid part, both are rejected. Every probe is a pcall so one broken part class cannot
-- break the editor interface.
local function partValid(part)
	if not istable(part) or not isfunction(part.IsValid) then return false end
	local ok, valid = pcall(part.IsValid, part)
	return ok and valid and true or false
end

local function partIsRoot(part)
	if isfunction(part.HasParent) then
		local ok, has = pcall(part.HasParent, part)
		return ok and not has
	end
	return true
end

-- Whether a part from PAC3's own outfit system (a player's part pool) targets this entity.
-- Such parts are created by PAC3's editor: the part's player owner is the player, while its
-- root group names the target entity in OwnerName ("274" / 274) and UpdateOwnerName/SetOwner
-- resolves it into part.Owner (group.lua, owner_name.lua). Both are accepted; the OwnerName
-- test also catches a target replaced under the same entity index (Make Animatable replaces
-- the prop with a new prop_animatable, which often gets the freed index back).
local function pacPartOwns(part, ent)
	local idx = ent:EntIndex()
	if isfunction(part.GetOwner) then
		local ok, owner = pcall(part.GetOwner, part)
		if ok and owner == ent then return true end
	end
	if part.OwnerName ~= nil then
		local n = tonumber(part.OwnerName)
		if n and n == idx then return true end
	end
	return false
end

-- Root parts of `ent` that live in PAC3's own outfit system rather than in ent.pac_outfits:
--   * the local player's part pool (pac.GetLocalParts) holds every part created in PAC3's
--     editor, including outfits the player wore on an entity (root group with OwnerName =
--     entity index / Owner resolved to the entity); works in singleplayer and multiplayer;
--   * PAC3's render registry is exposed as _G.pac_local_parts in singleplayer / solo
--     superadmin (part_pool.lua); its [ent] table holds every root part drawn on the entity.
-- Read-only and defensive: missing PAC3 functions simply yield no parts.
function PB.PacRoots(ent)
	local out, seen = {}, {}
	if not IsValid(ent) then return out end

	local function add(part)
		if not partValid(part) or not partIsRoot(part) then return end
		local key = (isstring(part.UniqueID) and part.UniqueID ~= "") and part.UniqueID or part
		if seen[key] then return end
		seen[key] = true
		out[#out + 1] = part
	end

	local render = rawget(_G, "pac_local_parts")
	if istable(render) and istable(render[ent]) then
		for part in pairs(render[ent]) do add(part) end
	end

	local p = rawget(_G, "pac")
	if istable(p) and isfunction(p.GetLocalParts) then
		local ok, pool = pcall(p.GetLocalParts)
		if ok and istable(pool) then
			for _, part in pairs(pool) do
				if istable(part) and pacPartOwns(part, ent) then add(part) end
			end
		end
	end
	return out
end

-- v0.6.2: two roots that render the same (a saved outfit can contain the same root tree
-- twice, or PAC3's editor pool can hold an identical root next to the saved one) are shown
-- once, the GMFM-attached root first. The look signature is PB.NodeSig (cl_outfit.lua),
-- computed from the live part's ToTable and cached briefly per part table.
local rootSigCache = setmetatable({}, { __mode = "k" })
local function liveRootSig(part)
	if not isfunction(PB.NodeSig) or not isfunction(part.ToTable) then return "" end
	local now = RealTime()
	local c = rootSigCache[part]
	if c and (now - c.t) < 0.5 then return c.sig end
	local sig = ""
	local ok, tbl = pcall(part.ToTable, part)
	if ok and istable(tbl) and istable(tbl.self) then
		if not istable(tbl.children) then tbl.children = {} end
		sig = PB.NodeSig(tbl) or ""
	end
	rootSigCache[part] = { sig = sig, t = now }
	return sig
end

-- Root PAC3 parts worn by an entity: the values of ent.pac_outfits (GMFM's saved outfits and
-- previews) plus PAC3's own editor outfits (PB.PacRoots). Deduplicated by UniqueID with the
-- GMFM-attached part winning, then by look signature (v0.6.2), sorted by name so the tree
-- does not jump around between frames (pairs order is not stable).
function PB.Roots(ent)
	local cands, seen = {}, {}
	if not IsValid(ent) then return cands end

	local function add(part)
		if not partValid(part) then return end
		local key = (isstring(part.UniqueID) and part.UniqueID ~= "") and part.UniqueID or part
		if seen[key] then return end
		seen[key] = true
		cands[#cands + 1] = part
	end

	if type(ent.pac_outfits) == "table" then
		for _, part in pairs(ent.pac_outfits) do add(part) end
	end
	for _, part in ipairs(PB.PacRoots(ent)) do add(part) end

	local out = cands
	if #cands > 1 then
		out = {}
		local seenSig = {}
		for _, part in ipairs(cands) do
			local sig = liveRootSig(part)
			if sig == "" or not seenSig[sig] then
				if sig ~= "" then seenSig[sig] = true end
				out[#out + 1] = part
			end
		end
	end
	table.sort(out, function(a, b) return PB.PartName(a) < PB.PartName(b) end)
	return out
end

-- Display name of a part: GetName() gives the name typed in PAC3, or the class's nice name
function PB.PartName(part)
	if not istable(part) then return "?" end
	if isfunction(part.GetName) then
		local ok, name = pcall(part.GetName, part)
		if ok and isstring(name) and name ~= "" then return name end
	end
	return tostring(part.ClassName or "part")
end

-- Direct children of a part (GetChildren returns the live Children array). The array is copied
-- into a dense list: PAC3's RemoveChildren nils entries in place (base_part.lua:512), so the
-- live array can have holes, and ipairs() would stop at the first one and hide every later
-- child. Stale slots holding a removed part are skipped as well (IsValid() == false).
function PB.Children(part)
	if not istable(part) then return {} end
	local kids
	if isfunction(part.GetChildren) then
		local ok, res = pcall(part.GetChildren, part)
		if ok and istable(res) then kids = res end
	end
	if not kids and istable(part.Children) then kids = part.Children end
	if not kids then return {} end

	local out, max = {}, 0
	for k in pairs(kids) do
		if type(k) == "number" and k > max then max = k end
	end
	for i = 1, max do
		local child = kids[i]
		if istable(child) then
			local ok, valid = pcall(child.IsValid, child)
			if not ok or valid ~= false then out[#out + 1] = child end
		end
	end
	return out
end

-- First 8 characters of the UniqueID (PAC3's own short form, base_part.lua GetPrintUniqueID)
function PB.PartUID(part)
	if not istable(part) or not isstring(part.UniqueID) then return "—" end
	return part.UniqueID:sub(1, 8)
end

-- The part of an entity whose UniqueID matches uid (recursive, cycle-safe). Parts are recreated
-- by PAC3 on outfit re-attach, so a track stores a UID and resolves to the live part each frame
-- instead of keeping a raw reference that may have gone stale.
function PB.FindPart(ent, uid)
	if not IsValid(ent) or not isstring(uid) then return end
	local seen = {}
	local function find(part, depth)
		if depth > PB.MAX_DEPTH or seen[part] or not istable(part) then return end
		seen[part] = true
		if part.UniqueID == uid then return part end
		for _, child in ipairs(PB.Children(part)) do
			local r = find(child, depth + 1)
			if r then return r end
		end
	end
	for _, root in ipairs(PB.Roots(ent)) do
		local r = find(root, 0)
		if r then return r end
	end
end

-- An icon per part class; unknown classes get a brick (GMod ships these silk icons)
local ICONS = {
	group            = "icon16/folder.png",
	model            = "icon16/brick.png",
	model2           = "icon16/brick.png",
	model_additive   = "icon16/brick_add.png",
	light            = "icon16/lightbulb.png",
	effect           = "icon16/lightning.png",
	particle         = "icon16/weather_sun.png",
	text             = "icon16/text_align_center.png",
	text_3d          = "icon16/text_align_center.png",
	sprite           = "icon16/image.png",
	animation        = "icon16/user_go.png",
	bone             = "icon16/user.png",
	flex             = "icon16/emoticon_smile.png",
	eye              = "icon16/eye.png",
	entity           = "icon16/cog.png",
	hitbox           = "icon16/page_white.png",
}
function PB.PartIcon(part)
	local icon = istable(part) and ICONS[part.ClassName]
	return icon or "icon16/brick.png"
end
