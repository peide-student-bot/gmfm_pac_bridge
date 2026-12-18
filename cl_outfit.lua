--[[
GM:FM PAC3 Bridge — editing the PAC3 outfits of an object (Phase 4).

GMFM keeps the outfits an object wears as compressed PAC3 outfit text:
  ent.SPeditor_PAC = { { name = "label", data = compressed luadata text }, ... }   (sv_pac.lua)
and puts them on through PAC3's public AttachPACPart. That function is meant to re-hash every
part UniqueID with the object's entity index (pac.GenerateNewUniqueID:
pac.Hash(entIndex .. origUID)), but the PAC3 version GMFM ships against defines its fixpart
helper without ever calling it, so attached parts keep the outfit-file UniqueID unchanged.
Both cases are supported (see PB.LiveUIDCandidates), so a live PAC3 part can be traced back
to the decoded outfit file whether or not PAC3 ends up hashing the UniqueID.

This file decodes an object's outfit items, locates the node of the selected live part,
mutates the decoded table (add a part / remove a subtree), and hands the re-encoded text
back to the server (sv_outfit.lua -> GMFMPB_OutfitSet), which stores it in ent.SPeditor_PAC
and calls GMFM's own S.PACSync. Every client then re-puts the outfit on through GMFM's
existing cl_pac.lua timer — nothing in GMFM or PAC3 is modified.

Unchanged parts keep their original UniqueID in the file, so their live UniqueIDs (and any
proxy links / tracks keyed by them) survive the re-attach.

v0.6.2: an outfit file (or the live outfit next to it) can carry the same root tree twice with
different UniqueIDs / OwnerName. Roots are compared by a look signature (PB.NodeSig: class +
storable properties, UniqueID / OwnerName / Name ignored), duplicates are never captured into a
new outfit item, a live duplicate maps onto its saved node in PB.EnsureSaved, and already saved
duplicates are rewritten out by PB.CleanSavedDuplicates.
]]
GMFMPB = GMFMPB or {}
local PB = GMFMPB

-- Localized string with optional format arguments (safe if the key or format is missing)
function PB.L(key, ...)
	local S = rawget(_G, "SPeditor")
	local L = istable(S) and S.L
	local text = (isfunction(L) and L(key)) or key
	if select("#", ...) > 0 then
		local ok, res = pcall(string.format, text, ...)
		if ok then return res end
	end
	return text
end

-- Notification in the editor's own toast/hint style, falling back to the console
function PB.Notify(text, kind)
	local S = rawget(_G, "SPeditor")
	if istable(S) and isfunction(S.Notify) then
		if pcall(S.Notify, text, kind or 0) then return end
	end
	PB.Log(text)
end

-- PAC3's luadata reader/writer (encoded outfit files): GMFM's own accessor first, then
-- PAC3's editor module, then including the library file directly. nil when PAC3 is absent.
function PB.LuaData()
	local S = rawget(_G, "SPeditor")
	local PAC = istable(S) and S.PAC
	if istable(PAC) and isfunction(PAC.LuaData) then
		local ok, ld = pcall(PAC.LuaData)
		if ok and istable(ld) and isfunction(ld.Decode) and isfunction(ld.Encode) then return ld end
	end
	local p = rawget(_G, "pace")
	if istable(p) and istable(p.luadata) then return p.luadata end
	if not PB.ld and file.Exists("pac3/libraries/luadata.lua", "LUA") then
		local ok, ld = pcall(include, "pac3/libraries/luadata.lua")
		if ok and istable(ld) then PB.ld = ld end
	end
	return PB.ld
end

-- The outfit items an object wears, as GMFM's client cache knows them
function PB.PACItems(ent)
	local S = rawget(_G, "SPeditor")
	local PAC = istable(S) and S.PAC
	if not IsValid(ent) or not istable(PAC) or not isfunction(PAC.List) then return {} end
	local ok, list = pcall(PAC.List, ent)
	if ok and istable(list) then return list end
	return {}
end

-- A fresh UniqueID for a new part (GMFM's own PAC window uses the same recipe)
function PB.NewUID()
	return util.SHA256(tostring(SysTime()) .. tostring(math.random()) .. tostring(FrameNumber()))
end

-- The runtime UniqueIDs a part whose outfit-file UniqueID is origUID can have on this entity.
-- AttachPACPart calls pac.GenerateNewUniqueID(root, ent:EntIndex()), which is supposed to hash
-- each part's UniqueID with the entity index in front of it (integration_tools.lua fixpart),
-- but in the shipped PAC3 fixpart is never called so the original UniqueID is kept. Try the
-- original first (current behaviour) and the hashed form second (if PAC3 is ever fixed).
function PB.LiveUIDCandidates(ent, origUID)
	local out = {}
	if not IsValid(ent) or not isstring(origUID) or origUID == "" then return out end
	out[1] = origUID
	local base = tostring(ent:EntIndex()) .. origUID
	local hashed
	local p = rawget(_G, "pac")
	if istable(p) and isfunction(p.Hash) then
		local ok, h = pcall(p.Hash, base)
		if ok and isstring(h) and h ~= "" then hashed = h end
	end
	hashed = hashed or util.SHA256(base)
	if hashed ~= origUID then out[2] = hashed end
	return out
end

-- Whether `live` is one of the runtime UniqueIDs origUID can take on this entity.
function PB.LiveUIDIs(ent, origUID, live)
	if not isstring(live) then return false end
	for _, uid in ipairs(PB.LiveUIDCandidates(ent, origUID)) do
		if uid == live then return true end
	end
	return false
end

-- Find the attached part that belongs to an outfit-file UniqueID.
-- Returns part, liveUID or nil.
function PB.FindLivePart(ent, origUID)
	if not IsValid(ent) then return nil end
	for _, uid in ipairs(PB.LiveUIDCandidates(ent, origUID)) do
		local part = PB.FindPart(ent, uid)
		if istable(part) then return part, uid end
	end
end

-- Make a decoded outfit node safe to edit: self and a dense children array at every level.
-- (luadata omits empty tables, so a leaf may decode without a children table at all.)
local function normalize(node, depth)
	if depth > PB.MAX_DEPTH or not istable(node) then return end
	if not istable(node.self) then node.self = {} end
	if not istable(node.children) then node.children = {} end
	local kids, max = {}, 0
	for k in pairs(node.children) do
		if type(k) == "number" and k > max then max = k end
	end
	for i = 1, max do
		local c = node.children[i]
		if istable(c) then kids[#kids + 1] = c end
	end
	node.children = kids
	for _, c in ipairs(kids) do normalize(c, depth + 1) end
end

-- Decode one outfit item into its list of root nodes. A file is either one outfit table
-- ({ self, children }) or a list of them — GMFM's cl_pac.lua putOn handles both.
function PB.DecodeItem(it)
	if not istable(it) or not isstring(it.data) then return nil, "bad item" end
	local ld = PB.LuaData()
	if not ld then return nil, PB.L("pb_edit_no_pac") end
	local text = util.Decompress(it.data, 1048576)
	if not isstring(text) or text == "" then return nil, "decompress failed" end
	local ok, tbl = pcall(ld.Decode, text)
	if not ok or not istable(tbl) then return nil, "decode failed" end
	local roots = {}
	if istable(tbl.self) then
		roots[1] = tbl
	else
		for _, r in pairs(tbl) do
			if istable(r) and istable(r.self) then roots[#roots + 1] = r end
		end
	end
	if #roots == 0 then return nil, "empty outfit" end
	for _, r in ipairs(roots) do normalize(r, 0) end
	return roots
end

---------------------------------------------------------------------
-- Duplicate-root detection (v0.6.2)
--
-- PAC3's editor can leave a saved outfit with the same root tree more than once: a root
-- targeting an old entity index next to a "self" root, an editor-pool root next to the saved
-- outfit, or an identical copy captured into a second outfit item. GMFM puts on every root,
-- so the model is drawn once per copy and the part tree shows each copy. PB.NodeSig() builds
-- a canonical string of what a root renders: every storable property with PAC3's class
-- defaults filled in (a saved file stores all properties, a live part's ToTable omits default
-- ones), ignoring UniqueID / *UID / OwnerName / Name, which never change the look.
---------------------------------------------------------------------
local function ignoreKey(k)
	if type(k) ~= "string" then return false end
	if k == "UniqueID" or k == "OwnerName" or k == "Name" then return true end
	return string.EndsWith(k, "UID")
end

local function sigVal(v, depth)
	local t = type(v)
	if t == "string" then return string.format("%q", v) end
	if t == "number" then
		if v ~= v then return "nan" end
		return string.format("%.6g", v)
	end
	if t == "boolean" then return v and "1" or "0" end
	if t == "Vector" then return string.format("V(%.6g,%.6g,%.6g)", v.x, v.y, v.z) end
	if t == "Angle" then return string.format("A(%.6g,%.6g,%.6g)", v.p, v.y, v.r) end
	if t == "Color" then return string.format("C(%.6g,%.6g,%.6g,%.6g)", v.r, v.g, v.b, v.a) end
	if t == "table" and (depth or 0) < 16 then
		local keys = {}
		for k in pairs(v) do
			if not ignoreKey(k) then keys[#keys + 1] = k end
		end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		local out = {}
		for _, k in ipairs(keys) do
			out[#out + 1] = tostring(k) .. "=" .. sigVal(v[k], depth + 1)
		end
		return "{" .. table.concat(out, ",") .. "}"
	end
	return "<" .. t .. ">"
end

-- Canonical description of a part's "self" table: every storable var, with the class default
-- filled in where the value is missing (so a file table and a live part ToTable agree)
local function selfSig(selfTbl)
	local cls = isstring(selfTbl.ClassName) and selfTbl.ClassName or ""
	local META
	local p = rawget(_G, "pac")
	if cls ~= "" and istable(p) and istable(p.registered_parts) then
		META = p.registered_parts[cls]
	end
	local keys, seen = {}, {}
	if istable(META) and istable(META.StorableVars) then
		for k in pairs(META.StorableVars) do
			if isstring(k) and not ignoreKey(k) then seen[k] = true; keys[#keys + 1] = k end
		end
	end
	for k in pairs(selfTbl) do
		if isstring(k) and k ~= "ClassName" and not ignoreKey(k) and not seen[k] then
			seen[k] = true
			keys[#keys + 1] = k
		end
	end
	table.sort(keys)
	local parts = { "C=" .. cls }
	for _, k in ipairs(keys) do
		local v = selfTbl[k]
		if v == nil and istable(META) then v = META[k] end
		if v ~= nil and type(v) ~= "function" then
			parts[#parts + 1] = k .. "=" .. sigVal(v, 0)
		end
	end
	return table.concat(parts, ",")
end

local function nodeSig(node, depth)
	if depth > PB.MAX_DEPTH or not istable(node) then return "" end
	local kids = {}
	for _, c in ipairs(istable(node.children) and node.children or {}) do
		kids[#kids + 1] = nodeSig(c, depth + 1)
	end
	local selfTbl = istable(node.self) and node.self or {}
	return selfSig(selfTbl) .. "[" .. table.concat(kids, ",") .. "]"
end

-- Look signature of a decoded root node ({ self = ..., children = ... })
function PB.NodeSig(node)
	if not istable(node) or not istable(node.self) then return "" end
	local ok, sig = pcall(nodeSig, node, 0)
	if ok and isstring(sig) then return sig end
	return ""
end

-- Remove root nodes whose look duplicates an earlier root (the first one wins).
-- Returns the kept list and the number removed.
function PB.DedupeRoots(roots)
	local out, seen, removed = {}, {}, 0
	for _, r in ipairs(istable(roots) and roots or {}) do
		local sig = PB.NodeSig(r)
		if sig ~= "" and seen[sig] then
			removed = removed + 1
		else
			if sig ~= "" then seen[sig] = true end
			out[#out + 1] = r
		end
	end
	return out, removed
end

-- Encode a list of root nodes back into the compressed form GMFM stores. Always writes the
-- list form (the way PAC3's own saved files are written); GMFM's putOn reads it the same.
function PB.EncodeItem(roots)
	if not istable(roots) or #roots == 0 then return nil, PB.L("pb_edit_encode", "empty") end
	local ld = PB.LuaData()
	if not ld then return nil, PB.L("pb_edit_no_pac") end
	local ok, text = pcall(ld.Encode, roots)
	if not ok or not isstring(text) or text == "" then
		return nil, PB.L("pb_edit_encode", tostring(text or "encode failed"))
	end
	local comp = util.Compress(text)
	if not comp or #comp == 0 then return nil, PB.L("pb_edit_encode", "compress failed") end
	if #comp > 60000 then return nil, PB.L("pb_edit_too_big") end
	return comp
end

-- Ask the server to store new outfit text: itemIdx 0 = append a new outfit named `name`,
-- 1..8 = replace the text of that item.
function PB.SendOutfit(ent, itemIdx, name, data)
	if not IsValid(ent) or not isstring(data) then return end
	-- v0.6.2: lets PB.CleanSavedDuplicates stay away while an outfit write is in flight
	PB.outfitBusyUntil = RealTime() + 1.5
	net.Start("GMFMPB_OutfitSet")
	net.WriteEntity(ent)
	net.WriteUInt(math.Clamp(math.floor(tonumber(itemIdx) or 0), 0, 255), 8)
	net.WriteString(tostring(name or ""))
	net.WriteUInt(#data, 16)
	net.WriteData(data, #data)
	net.SendToServer()
end

-- Depth-first search by outfit-file UniqueID (for adding a child to the selected part)
local function findNode(node, uid, depth)
	if depth > PB.MAX_DEPTH or not istable(node) then return nil end
	if istable(node.self) and node.self.UniqueID == uid then return node end
	for _, c in ipairs(istable(node.children) and node.children or {}) do
		local r = findNode(c, uid, depth + 1)
		if r then return r end
	end
end
function PB.FindNodeByUID(roots, uid)
	if not istable(roots) or not isstring(uid) or uid == "" then return nil end
	for _, r in ipairs(roots) do
		local n = findNode(r, uid, 0)
		if n then return n end
	end
end

-- Depth-first search by the LIVE UniqueID of a part (recomputed from the file UniqueID)
local function findLive(ent, node, parent, index, live, depth)
	if depth > PB.MAX_DEPTH or not istable(node) then return nil end
	local orig = istable(node.self) and node.self.UniqueID
	if isstring(orig) and orig ~= "" and PB.LiveUIDIs(ent, orig, live) then
		return node, parent, index
	end
	for i, c in ipairs(istable(node.children) and node.children or {}) do
		local n, p, ix = findLive(ent, c, node, i, live, depth + 1)
		if n then return n, p, ix end
	end
end

-- Map a live PAC3 part of `ent` back to its node in one of the saved outfit items.
-- Returns info = { item, roots, node, parent, index, uid, name } or nil, reason.
-- A part that belongs to a preview (GMFM's PAC window / PAC3 editor session, not saved)
-- cannot be found in ent.SPeditor_PAC and is reported as such.
function PB.LocatePart(ent, part)
	if not IsValid(ent) then return nil, PB.L("pb_edit_no_sel") end
	if not istable(part) or not isstring(part.UniqueID) then return nil, PB.L("pb_edit_sel_part") end
	local items = PB.PACItems(ent)
	if #items == 0 then return nil, PB.L("pb_edit_preview_part") end
	for i, it in ipairs(items) do
		local roots = PB.DecodeItem(it)
		if roots then
			-- v0.6.2: duplicates inside a saved outfit are ignored (and dropped when re-encoded)
			roots = PB.DedupeRoots(roots)
			local node, parent, idx = findLive(ent, roots[1], nil, 1, part.UniqueID, 0)
			if node then
				return { item = i, roots = roots, node = node, parent = parent, index = idx,
					uid = node.self.UniqueID, name = it.name }
			end
			for r = 2, #roots do
				local n2, p2, i2 = findLive(ent, roots[r], nil, r, part.UniqueID, 0)
				if n2 then
					return { item = i, roots = roots, node = n2, parent = p2, index = i2,
						uid = n2.self.UniqueID, name = it.name }
				end
			end
		end
	end
	return nil, PB.L("pb_edit_preview_part")
end

-- Number of nodes in a subtree including the node itself (for the delete confirmation)
function PB.CountSubtree(node, depth)
	if not istable(node) or (depth or 0) > PB.MAX_DEPTH then return 0 end
	local n = 1
	for _, c in ipairs(istable(node.children) and node.children or {}) do
		n = n + PB.CountSubtree(c, (depth or 0) + 1)
	end
	return n
end

---------------------------------------------------------------------
-- Phase 5: generic property editing, driven by PAC3's own registry metadata
---------------------------------------------------------------------

-- Metadata of a PAC3 part class: META is the part class table (StorableVars, default values,
-- FriendlyName/Icon); tpl is its builder template (GetPropData holds per-property editor
-- metadata such as enums, hidden, hide_in_editor, editor_clamp). nil when PAC3 is absent.
function PB.PartMeta(className)
	if not isstring(className) or className == "" then return nil end
	local p = rawget(_G, "pac")
	if not (istable(p) and istable(p.registered_parts)) then return nil end
	local META = p.registered_parts[className]
	if not istable(META) then return nil end
	local tpl = istable(p.PartTemplates) and p.PartTemplates[className]
	return META, tpl
end

-- Editable properties of a part class in PAC3's own order: list of
--   { key = "Position", default = Vector(0,0,0), udata = { enums = ..., editor_clamp = ... } }
-- Internal keys (UniqueID, part-reference UIDs, hidden editor flags, multiline notes) are dropped.
function PB.PartProps(className)
	local META, tpl = PB.PartMeta(className)
	if not META then return {} end
	local sv = istable(META.StorableVars) and META.StorableVars or {}
	local p = rawget(_G, "pac")
	local order = istable(p) and istable(p.VariableOrder) and p.VariableOrder[className]

	local keys, seen = {}, {}
	local function push(key)
		if isstring(key) and not seen[key] then seen[key] = true; keys[#keys + 1] = key end
	end
	if istable(order) then
		for _, k in ipairs(order) do if sv[k] then push(k) end end
	end
	local rest = {}
	for k in pairs(sv) do if not seen[k] then rest[#rest + 1] = k end end
	table.sort(rest, function(a, b) return tostring(a) < tostring(b) end)
	for _, k in ipairs(rest) do push(k) end

	local skip = { Notes = true, EditorExpand = true, IsDisturbing = true }
	local out = {}
	for _, key in ipairs(keys) do
		local udata = {}
		if tpl and isfunction(tpl.GetPropData) then
			local ok, d = pcall(tpl.GetPropData, tpl, key)
			if ok and istable(d) then udata = d end
		end
		local isRef = string.EndsWith(key, "UID")
		if not skip[key] and not isRef and not udata.hidden and not udata.hide_in_editor
			and udata.editor_panel ~= "part" and udata.editor_panel ~= "generic_multiline" then
			out[#out + 1] = { key = key, default = META[key], udata = udata }
		end
	end
	return out
end

-- Change properties of a part of the object's saved outfit. partUID is the part's runtime
-- UniqueID (stable across re-attach); fields = { key = value, ... }. The outfit item is decoded
-- fresh each time (it may have changed), the node resolved by live UID candidates, the fields
-- written into node.self, and the item re-encoded and sent to the server (which PACSyncs it).
function PB.SetPartProps(ent, partUID, fields)
	if not IsValid(ent) then return false, PB.L("pb_edit_no_sel") end
	if not PB.LuaData() then return false, PB.L("pb_edit_no_pac") end
	if not isstring(partUID) or partUID == "" or not istable(fields) then
		return false, PB.L("pb_edit_sel_part")
	end
	-- locate by UID only: the live part object may be briefly missing while the outfit remounts
	local info, lerr = PB.LocatePart(ent, { UniqueID = partUID })
	if not info then return false, lerr end
	for key, value in pairs(fields) do
		if key ~= "UniqueID" and key ~= "ClassName" and value ~= nil then
			info.node.self[key] = value
		end
	end
	local comp, cerr = PB.EncodeItem(info.roots)
	if not comp then return false, cerr end
	PB.SendOutfit(ent, info.item, "", comp)
	PB.dirty = true
	return true
end

-- Build the table of a new part for the editor dialog. Its UniqueID is generated fresh; on
-- attach PAC3 keeps it or hashes it with the entity index (see PB.LiveUIDCandidates).
-- model2 / group / bone3 get explicit defaults; any other class must be registered by PAC3
-- (the generic table names only ClassName / UniqueID / Name — PAC3 fills in every missing
-- property from the class defaults when it attaches the outfit, and the property editor can
-- change them afterwards). flex accepts an optional cfg.flex (flex name of the owner model).
function PB.BuildNewPart(cfg)
	if not istable(cfg) then return nil, PB.L("pb_edit_bad_kind") end
	local cls = tostring(cfg.className or "")
	local META = PB.PartMeta(cls)
	if cls ~= "model2" and cls ~= "group" and cls ~= "bone3" and not istable(META) then
		return nil, PB.L("pb_edit_bad_kind")
	end
	local name = string.Trim(tostring(cfg.name or ""))
	if name == "" then
		name = (istable(META) and isstring(META.FriendlyName) and META.FriendlyName) or cls
		if name == "" then name = "part" end
	end
	if #name > 48 then name = name:sub(1, 48) end
	local uid = PB.NewUID()
	local bone = string.Trim(tostring(cfg.bone or ""))
	if bone == "" then bone = "head" end
	if cls == "model2" then
		local model = string.lower(string.Trim(tostring(cfg.model or "")))
		if #model == 0 or #model > 200 or string.find(model, "..", 1, true)
			or not string.StartWith(model, "models/") or not string.EndsWith(model, ".mdl") then
			return nil, PB.L("pb_edit_bad_model")
		end
		return { self = { ClassName = "model2", UniqueID = uid, Name = name, Model = model,
			Bone = bone, Position = Vector(0, 0, 0), Angles = Angle(0, 0, 0), Size = 1 }, children = {} }
	elseif cls == "group" then
		return { self = { ClassName = "group", UniqueID = uid, Name = name }, children = {} }
	elseif cls == "bone3" then
		return { self = { ClassName = "bone3", UniqueID = uid, Name = name, Bone = bone,
			Position = Vector(0, 0, 0), Angles = Angle(0, 0, 0), Size = 1 }, children = {} }
	end
	local selfTbl = { ClassName = cls, UniqueID = uid, Name = name }
	if cls == "flex" then
		local flex = string.Trim(tostring(cfg.flex or ""))
		if flex ~= "" then selfTbl.Flex = flex end
	end
	return { self = selfTbl, children = {} }
end

-- Remove a PAC3-editor root part that has just been copied into a saved outfit. It exists in
-- two places: the local PAC3 part pool / entity render hook (client) and the server's
-- pace.Parts table (editor/server/wear.lua, keyed by pac.Hash(player) -> UniqueID), which
-- would broadcast the original part back to late joiners and attach a second copy next to
-- the saved outfit. The server entry is cleared through PAC3's own editor API
-- (pace.RemovePartOnServer sends the pac_submit removal); the live part is dropped locally at
-- once so there is no frame with two copies. The removal broadcast that comes back later is
-- a no-op because the part is already gone from the pool. The saved outfit attached by GMFM
-- keeps the same UniqueID but belongs to the entity (owner = ent, pool key pac.Hash(ent)),
-- so the player-pool removal cannot touch it.
function PB.DropPacRoot(root)
	if not istable(root) then return end
	if isfunction(root.IsValid) then
		local ok, valid = pcall(root.IsValid, root)
		if not (ok and valid) then return end
	end
	local uid = root.UniqueID
	local p = rawget(_G, "pace")
	if istable(p) and isfunction(p.RemovePartOnServer) and isstring(uid) and uid ~= "" then
		pcall(p.RemovePartOnServer, uid)
	end
	if isfunction(root.Remove) then pcall(root.Remove, root) end
end

-- Phase 5: capture the live / unsaved PAC3 parts of an object into its saved outfit list.
-- Two kinds of live roots are not in ent.SPeditor_PAC yet:
--   * PAC3's own editor parts — created in a player's part pool and targeted at the entity
--     (PB.PacRoots; root group OwnerName = entity index), which is how PAC3 outfits are
--     normally applied to a map entity;
--   * preview parts attached through PAC3's AttachPACPart (ent.pac_outfits) that are not in
--     a saved outfit item.
-- This copies every live root the saved items do not contain into a new outfit item through
-- PAC3's public part:ToTable() (the same serializer PAC3's editor saves with). PAC3 editor
-- roots are removed from PAC3 after the send (PB.DropPacRoot) so the outfit lives on only as
-- the saved outfit GMFM attaches.
-- Returns true, outfitName, count on success; false, message otherwise.
function PB.CaptureWorn(ent)
	if not IsValid(ent) then return false, PB.L("pb_edit_no_sel") end
	if not PB.LuaData() then return false, PB.L("pb_edit_no_pac") end
	local roots = PB.Roots(ent)
	if #roots == 0 then return false, PB.L("pb_capture_none") end

	-- Root parts GMFM itself attached (ent.pac_outfits). Any other root came from PAC3's own
	-- outfit system and must be removed once it has been copied into the saved outfit.
	local attached = {}
	if type(ent.pac_outfits) == "table" then
		for _, p in pairs(ent.pac_outfits) do if istable(p) then attached[p] = true end end
	end

	-- Runtime UniqueIDs of parts that are already stored in one of the saved outfit items,
	-- plus the look signature of every saved root (v0.6.2, duplicate detection).
	local savedLive, savedSigs = {}, {}
	for _, it in ipairs(PB.PACItems(ent)) do
		local items = PB.DecodeItem(it)
		if items then
			items = PB.DedupeRoots(items)
			local function mark(node, depth)
				if depth > PB.MAX_DEPTH or not istable(node) then return end
				local orig = istable(node.self) and node.self.UniqueID
				if isstring(orig) and orig ~= "" then
					for _, live in ipairs(PB.LiveUIDCandidates(ent, orig)) do savedLive[live] = true end
				end
				for _, c in ipairs(istable(node.children) and node.children or {}) do mark(c, depth + 1) end
			end
			for _, r in ipairs(items) do
				mark(r, 0)
				local sig = PB.NodeSig(r)
				if sig ~= "" then savedSigs[sig] = true end
			end
		end
	end

	-- v0.6.2: a live root that looks exactly like an already saved root (same look, only
	-- different UniqueIDs / OwnerName) is a duplicate copy, not new content: drop the copy
	-- instead of capturing it into another outfit item (which duplicated the part tree and
	-- drew the model a second time).
	local newRoots, pacRoots, newSigs = {}, {}, {}
	local skippedDup = 0
	for _, root in ipairs(roots) do
		local uid = istable(root) and root.UniqueID
		if isstring(uid) and uid ~= "" and not savedLive[uid] and isfunction(root.ToTable) then
			local ok, tbl = pcall(root.ToTable, root)
			if ok and istable(tbl) and istable(tbl.self) then
				-- GMFM's putOn requires the root to belong to the object itself (OwnerName self)
				tbl.self.OwnerName = "self"
				if not istable(tbl.children) then tbl.children = {} end
				normalize(tbl, 0)
				local sig = PB.NodeSig(tbl)
				if sig ~= "" and (savedSigs[sig] or newSigs[sig]) then
					skippedDup = skippedDup + 1
					if not attached[root] then pacRoots[#pacRoots + 1] = root end
				else
					if sig ~= "" then newSigs[sig] = true end
					if not isstring(tbl.self.UniqueID) or tbl.self.UniqueID == "" then
						tbl.self.UniqueID = PB.NewUID()
					end
					newRoots[#newRoots + 1] = tbl
					if not attached[root] then pacRoots[#pacRoots + 1] = root end
				end
			end
		end
	end
	if #newRoots == 0 then
		if skippedDup > 0 then
			for _, r in ipairs(pacRoots) do PB.DropPacRoot(r) end
			PB.dirty = true
			return true, PB.L("pb_capture_dup_only"), 0
		end
		return false, PB.L("pb_capture_none")
	end

	local S = rawget(_G, "SPeditor")
	local Sv = istable(S) and S.Server
	local max = (istable(Sv) and isnumber(Sv.PAC_MAX_OUTFITS)) and Sv.PAC_MAX_OUTFITS or 8
	local items = PB.PACItems(ent)
	if #items >= max then
		-- GMFM's outfit-item limit (S.PAC_MAX_OUTFITS = 8) is reached: parts per outfit item
		-- are not limited, so append the captured roots as extra top-level roots of the
		-- smallest existing outfit item (only its 60000-byte compressed size can stop us)
		local cands = {}
		for i, it in ipairs(items) do cands[#cands + 1] = { i = i, it = it } end
		table.sort(cands, function(a, b) return #tostring(a.it.data or "") < #tostring(b.it.data or "") end)
		local lastErr = PB.L("pb_edit_max_outfits")
		for _, c in ipairs(cands) do
			local roots2 = PB.DecodeItem(c.it)
			if roots2 then
				roots2 = PB.DedupeRoots(roots2)
				for _, r in ipairs(newRoots) do roots2[#roots2 + 1] = r end
				local comp2, cerr2 = PB.EncodeItem(roots2)
				if comp2 then
					PB.SendOutfit(ent, c.i, "", comp2)
					for _, r in ipairs(pacRoots) do PB.DropPacRoot(r) end
					PB.dirty = true
					return true, tostring(c.it.name or ("outfit " .. c.i)), #newRoots
				end
				if cerr2 then lastErr = cerr2 end
			end
		end
		return false, lastErr
	end

	local comp, cerr = PB.EncodeItem(newRoots)
	if not comp then return false, cerr end
	local name = string.Trim(PB.PartName(roots[1] or {}))
	if name == "" then name = "captured" end
	if #name > 48 then name = name:sub(1, 48) end
	PB.SendOutfit(ent, 0, name, comp)
	for _, r in ipairs(pacRoots) do PB.DropPacRoot(r) end
	PB.dirty = true
	return true, name, #newRoots
end

-- Path (child indices) from the live root down to `part`, and that root. nil when the
-- parent chain cannot be resolved.
local function livePath(part)
	local path = {}
	local cur = part
	for _ = 1, PB.MAX_DEPTH do
		if not istable(cur) or not isfunction(cur.GetParent) then return nil end
		local ok, parent = pcall(cur.GetParent, cur)
		if not ok or not istable(parent) then return cur, path end
		local idx
		for i, c in ipairs(PB.Children(parent)) do
			if c == cur then idx = i; break end
		end
		if not idx then return nil end
		table.insert(path, 1, idx)
		cur = parent
	end
end

local function isAttachedRoot(ent, root)
	if type(ent.pac_outfits) == "table" then
		for _, p in pairs(ent.pac_outfits) do
			if p == root then return true end
		end
	end
	return false
end

-- v0.6.2: a live part that no saved outfit contains can still be an identical duplicate of a
-- saved one (an editor-pool root next to the saved outfit, or a second identical root inside
-- an outfit). Match the live root's look (PB.NodeSig) against each saved root and follow the
-- part's position in the tree; returns the equivalent saved outfit info plus the live root.
function PB.ResolveDuplicate(ent, part)
	if not IsValid(ent) or not istable(part) then return end
	local root, path = livePath(part)
	if not istable(root) or not istable(path) or not isfunction(root.ToTable) then return end
	local ok, tbl = pcall(root.ToTable, root)
	if not ok or not istable(tbl) or not istable(tbl.self) then return end
	if not istable(tbl.children) then tbl.children = {} end
	normalize(tbl, 0)
	local sig = PB.NodeSig(tbl)
	if sig == "" then return end
	for i, it in ipairs(PB.PACItems(ent)) do
		local roots = PB.DecodeItem(it)
		if roots then
			roots = PB.DedupeRoots(roots)
			for r, sroot in ipairs(roots) do
				if PB.NodeSig(sroot) == sig then
					local node, parent, index = sroot, nil, r
					for _, ci in ipairs(path) do
						parent = node
						node = istable(node.children) and node.children[ci] or nil
						index = ci
						if not istable(node) then node = nil; break end
					end
					if istable(node) and istable(node.self) then
						local orig = node.self.UniqueID
						if isstring(orig) and orig ~= "" then
							return { item = i, roots = roots, node = node, parent = parent,
								index = index, uid = orig, name = it.name }, root
						end
					end
				end
			end
		end
	end
end

-- Phase 6: make sure a live PAC3 part is in the object's SAVED outfit before an edit that works
-- on the saved outfit (properties / delete / add child / timeline proxy).
-- A part created in PAC3's own editor on the entity is only in PAC3's local pool (PB.PacRoots),
-- which is why LocatePart cannot find it. PB.CaptureWorn copies it into ent.SPeditor_PAC (same
-- UniqueID), the server PACSyncs and GMFM's cl_pac re-attaches it as a saved outfit part within
-- ~0.2-0.4 s. This helper runs that capture and polls for the re-attached part, then calls
-- onReady(info, livePart); onFail(message) is called when nothing can be saved.
PB.ensureWaits = PB.ensureWaits or {}
local function callEnsureCb(fn, ...)
	if not isfunction(fn) then return end
	local ok, err = pcall(fn, ...)
	if not ok then PB.Log("ensure-saved callback: ", tostring(err)) end
end

-- Calls onReady(info, livePart) once the part is located in a saved outfit. May call it
-- synchronously. Returns true when onReady was called immediately.
function PB.EnsureSaved(ent, part, onReady, onFail)
	if not IsValid(ent) then callEnsureCb(onFail, PB.L("pb_edit_no_sel")) return false end
	if not istable(part) or not isstring(part.UniqueID) then
		callEnsureCb(onFail, PB.L("pb_edit_sel_part")); return false
	end
	local info = PB.LocatePart(ent, part)
	if info then callEnsureCb(onReady, info, part); return true end

	-- v0.6.2: the live part may be an identical duplicate of a saved one (an extra root from
	-- PAC3's editor pool, or a duplicate root inside a saved outfit). Map it to the equivalent
	-- saved node, drop the redundant live copy and clean duplicate saved roots instead of
	-- capturing another copy into a new outfit item (that duplicated the part tree).
	local dupInfo, liveRoot = PB.ResolveDuplicate(ent, part)
	if dupInfo then
		if istable(liveRoot) and not isAttachedRoot(ent, liveRoot) then PB.DropPacRoot(liveRoot) end
		PB.CleanSavedDuplicates(ent, false)
		local live2 = PB.FindLivePart(ent, dupInfo.uid)
		if istable(live2) then
			local info2 = PB.LocatePart(ent, live2)
			if info2 then callEnsureCb(onReady, info2, live2); return true end
		end
		local key2 = tostring(ent:EntIndex()) .. ":" .. dupInfo.uid
		local wait2 = PB.ensureWaits[key2]
		if wait2 then
			wait2.cbs[#wait2.cbs + 1] = { onReady = onReady, onFail = onFail }
			return false
		end
		PB.ensureWaits[key2] = { ent = ent, uid = dupInfo.uid, t0 = RealTime(),
			cbs = { { onReady = onReady, onFail = onFail } } }
		return false
	end

	local uid = part.UniqueID
	local key = tostring(ent:EntIndex()) .. ":" .. uid
	local wait = PB.ensureWaits[key]
	if wait then
		wait.cbs[#wait.cbs + 1] = { onReady = onReady, onFail = onFail }
		return false
	end
	local live = PB.FindPart(ent, uid)
	if not istable(live) then
		local _, lerr = PB.LocatePart(ent, part)
		callEnsureCb(onFail, tostring(lerr or PB.L("pb_edit_preview_part"))); return false
	end
	local ok, name, count = PB.CaptureWorn(ent)
	if not ok or (tonumber(count) or 0) == 0 then
		local _, lerr = PB.LocatePart(ent, part)
		callEnsureCb(onFail, tostring(name or lerr or PB.L("pb_edit_preview_part"))); return false
	end
	PB.Notify(PB.L("pb_autosave_ok", tonumber(count) or 1, tostring(name or "")), 0)
	PB.ensureWaits[key] = { ent = ent, uid = uid, t0 = RealTime(),
		cbs = { { onReady = onReady, onFail = onFail } } }
	return false
end

local ENSURE_TIMEOUT = 5
timer.Create("GMFMPB.EnsureSaved", 0.1, 0, function()
	if next(PB.ensureWaits) == nil then return end
	local now = RealTime()
	local finished = {}
	for key, wait in pairs(PB.ensureWaits) do
		local ent = wait.ent
		local info, live, err
		if not IsValid(ent) then
			err = PB.L("pb_edit_no_sel")
		else
			local p = PB.FindPart(ent, wait.uid)
			if not istable(p) then p = PB.FindLivePart(ent, wait.uid) end
			if istable(p) then
				local i = PB.LocatePart(ent, p)
				if i then info, live = i, p end
			end
			if not info and now - wait.t0 > ENSURE_TIMEOUT then err = PB.L("pb_edit_autosave_timeout") end
		end
		if info or err then
			finished[#finished + 1] = { key = key, wait = wait, info = info, live = live, err = err }
		end
	end
	for _, f in ipairs(finished) do
		PB.ensureWaits[f.key] = nil
		for _, cb in ipairs(f.wait.cbs) do
			if f.info then callEnsureCb(cb.onReady, f.info, f.live)
			else callEnsureCb(cb.onFail, f.err) end
		end
	end
end)

-- v0.6.2: remove duplicate roots from the object's saved outfits and send the corrected
-- items to the server (which PACSyncs them). A root is a duplicate when an earlier root (in
-- the same item or in an earlier item) has the same look signature — e.g. a PAC3 outfit file
-- that contains the same tree twice (a root targeting an old entity index next to a "self"
-- root), or a copy an older version captured into a second outfit item. Items whose roots
-- were all duplicates are removed through GMFM's own PAC.Remove.
-- Returns the number of duplicate roots removed; silent = no notification.
function PB.CleanSavedDuplicates(ent, silent)
	if not IsValid(ent) or not PB.LuaData() then return 0 end
	if RealTime() < (PB.outfitBusyUntil or 0) then return 0 end
	local items = PB.PACItems(ent)
	if #items == 0 then return 0 end
	local seen, replaced, removed = {}, {}, {}
	local totalRemoved = 0
	for i, it in ipairs(items) do
		local roots = PB.DecodeItem(it)
		if roots then
			local kept, dropped = {}, 0
			for _, r in ipairs(roots) do
				local sig = PB.NodeSig(r)
				if sig ~= "" and seen[sig] then
					dropped = dropped + 1
				else
					if sig ~= "" then seen[sig] = true end
					kept[#kept + 1] = r
				end
			end
			if dropped > 0 then
				totalRemoved = totalRemoved + dropped
				if #kept == 0 then removed[#removed + 1] = i
				else replaced[#replaced + 1] = { i = i, roots = kept } end
			end
		end
	end
	if totalRemoved == 0 then return 0 end

	-- replacements first: the item count does not change, so the original indices stay valid
	for _, rep in ipairs(replaced) do
		local comp = PB.EncodeItem(rep.roots)
		if comp then PB.SendOutfit(ent, rep.i, "", comp) end
	end
	-- then drop items that became empty (all roots were duplicates), highest index first
	if #removed > 0 then
		local S = rawget(_G, "SPeditor")
		local PAC = istable(S) and S.PAC
		if istable(PAC) and isfunction(PAC.Remove) then
			table.sort(removed, function(a, b) return a > b end)
			for _, i in ipairs(removed) do pcall(PAC.Remove, ent, i) end
		end
	end
	PB.outfitBusyUntil = RealTime() + 2
	PB.dirty = true
	if not silent then PB.Notify(PB.L("pb_dedupe_ok", totalRemoved), 2) end
	return totalRemoved
end

-- Background repair for objects saved before v0.6.2: the selected object's outfits are
-- checked once a second (silently, only while idle) for duplicate roots.
PB.dedupeNoticed = PB.dedupeNoticed or {}
timer.Create("GMFMPB.Dedupe", 1, 0, function()
	local ok, err = pcall(function()
		if not PB.LuaData() then return end
		if next(PB.ensureWaits or {}) ~= nil then return end
		if RealTime() < (PB.outfitBusyUntil or 0) then return end
		local ent = isfunction(PB.Selected) and PB.Selected()
		if not IsValid(ent) then return end
		local n = PB.CleanSavedDuplicates(ent, true)
		if n > 0 then
			PB.Log("removed " .. n .. " duplicate PAC3 outfit root(s) from " .. tostring(PB.Display(ent)))
			local idx = ent:EntIndex()
			if not PB.dedupeNoticed[idx] then
				PB.dedupeNoticed[idx] = true
				PB.Notify(PB.L("pb_dedupe_ok", n), 2)
			end
		end
	end)
	if not ok then PB.Log("dedupe: ", tostring(err)) end
end)

-- Add a part. target:
--   { kind = "child", item = i, origUID = uid }  as a child of that node in outfit item i
--   { kind = "top", item = i }                   top level of outfit item i
--   { kind = "new", outfitName = "..." }         a new outfit item (group root + the part)
-- Returns true on success, or false + a message for the user.
function PB.AddPart(ent, target, cfg)
	if not IsValid(ent) then return false, PB.L("pb_edit_no_sel") end
	if not PB.LuaData() then return false, PB.L("pb_edit_no_pac") end
	local node, berr = PB.BuildNewPart(cfg)
	if not node then return false, berr end
	if not istable(target) then return false, PB.L("pb_edit_stale") end

	if target.kind == "new" then
		local items = PB.PACItems(ent)
		local max = 8
		local S = rawget(_G, "SPeditor")
		local Sv = istable(S) and S.Server
		if istable(Sv) and isnumber(Sv.PAC_MAX_OUTFITS) then max = Sv.PAC_MAX_OUTFITS end
		if #items >= max then
			if #items == 0 then return false, PB.L("pb_edit_max_outfits") end
			-- GMFM's outfit-item limit (S.PAC_MAX_OUTFITS = 8) is reached: parts per outfit item
			-- are not limited, so append the new part as a top-level root of the smallest
			-- existing outfit item instead of creating a new item
			local cands = {}
			for i, it in ipairs(items) do cands[#cands + 1] = { i = i, it = it } end
			table.sort(cands, function(a, b) return #tostring(a.it.data or "") < #tostring(b.it.data or "") end)
			local lastErr = PB.L("pb_edit_max_outfits")
			for _, c in ipairs(cands) do
				local roots = PB.DecodeItem(c.it)
				if roots then
					roots = PB.DedupeRoots(roots)
					roots[#roots + 1] = node
					local comp, cerr = PB.EncodeItem(roots)
					if comp then
						PB.SendOutfit(ent, c.i, "", comp)
						PB.dirty = true
						return true, tostring(c.it.name or ("outfit " .. c.i))
					end
					if cerr then lastErr = cerr end
				end
			end
			return false, lastErr
		end
		local oname = string.Trim(tostring(target.outfitName or ""))
		if oname == "" then oname = "gmfm_outfit" end
		-- the root group belongs to the object itself (OwnerName "self" is required by putOn)
		local root = { self = { ClassName = "group", UniqueID = PB.NewUID(), Name = oname, OwnerName = "self" },
			children = { node } }
		local comp, cerr = PB.EncodeItem({ root })
		if not comp then return false, cerr end
		PB.SendOutfit(ent, 0, oname, comp)
		PB.dirty = true
		return true
	end

	local items = PB.PACItems(ent)
	local idx = math.floor(tonumber(target.item) or 0)
	local it = items[idx]
	-- outfit items can shift when one is removed in GMFM's own window: if the number no longer
	-- holds the outfit this dialog was opened for, look it up by name
	if not it or (target.itemName ~= nil and it.name ~= target.itemName) then
		it = nil
		for i, cand in ipairs(items) do
			if target.itemName == nil or cand.name == target.itemName then
				idx, it = i, cand
				break
			end
		end
	end
	if not it then return false, PB.L("pb_edit_stale") end
	-- decode fresh: the outfit may have changed since the dialog was opened
	local roots, derr = PB.DecodeItem(it)
	if not roots then return false, PB.L("pb_edit_encode", tostring(derr)) end
	roots = PB.DedupeRoots(roots)
	if target.kind == "child" then
		local host = PB.FindNodeByUID(roots, target.origUID)
		if not host then return false, PB.L("pb_edit_stale") end
		host.children[#host.children + 1] = node
	else
		roots[#roots + 1] = node
	end
	local comp, cerr = PB.EncodeItem(roots)
	if not comp then return false, cerr end
	PB.SendOutfit(ent, idx, "", comp)
	PB.dirty = true
	return true
end

-- Remove a part (and its children) from the outfit it belongs to. When it was the last root
-- of the outfit item, the whole item is removed through GMFM's own PAC.Remove.
function PB.DeletePart(ent, part)
	if not IsValid(ent) then return false, PB.L("pb_edit_no_sel") end
	if not PB.LuaData() then return false, PB.L("pb_edit_no_pac") end
	local info, lerr = PB.LocatePart(ent, part)
	if not info then return false, lerr end
	local roots = info.roots
	if istable(info.parent) then
		table.remove(info.parent.children, info.index)
	else
		table.remove(roots, info.index)
	end
	-- every removed node (the part and its descendants) loses its proxy and legacy keys;
	-- links and tracks are keyed by the runtime UniqueID, which may be the original file UID
	-- or its entity-hashed form, so clean every candidate
	local function dropNode(n, depth)
		if depth > PB.MAX_DEPTH or not istable(n) then return end
		local orig = istable(n.self) and n.self.UniqueID
		if isstring(orig) and orig ~= "" then
			for _, live in ipairs(PB.LiveUIDCandidates(ent, orig)) do
				if istable(PB.proxies) and PB.proxies[live] and isfunction(PB.ProxyRemove) then
					PB.ProxyRemove(live)
				end
				if isfunction(PB.TrackClear) then PB.TrackClear(live) end
			end
		end
		for _, c in ipairs(istable(n.children) and n.children or {}) do
			dropNode(c, depth + 1)
		end
	end
	dropNode(info.node, 0)

	if #roots == 0 then
		local S = rawget(_G, "SPeditor")
		local PAC = istable(S) and S.PAC
		if not (istable(PAC) and isfunction(PAC.Remove)) then return false, PB.L("pb_edit_no_pac") end
		PAC.Remove(ent, info.item)
		PB.outfitBusyUntil = RealTime() + 1.5
		PB.dirty = true
		return true
	end
	local comp, cerr = PB.EncodeItem(roots)
	if not comp then return false, cerr end
	PB.SendOutfit(ent, info.item, "", comp)
	PB.dirty = true
	return true
end
