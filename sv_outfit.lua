--[[
GM:FM PAC3 Bridge — server side of Phase 3 and Phase 4.

Phase 4 (outfits): GMFMPB_OutfitSet writes new outfit text into ent.SPeditor_PAC — the very
table GMFM's own PAC3 window (sv_pac.lua) keeps — and calls GMFM's own S.PACSync, so every
client (and PAC3's editor and the scene file) sees an ordinary GMFM outfit. Ownership checks
are GMFM's: S.ReadOwned (the object is the player's editor object). Nothing in GMFM is changed.

Phase 3 (proxy links): the client reports its part<->proxy links with GMFMPB_LinkSync; they are
kept here and saved with the GMFM scene through COMP:SceneData, referring to objects by their
number in the scene (the way GMFM's own scene data does — a UID does not live between sessions).
On load the links are sent back (GMFMPB_RestoreLinks) and the client re-finds each PAC3 part by
its deterministic live UniqueID. The load callback always sends the message, even with zero
links, so the client can drop the previous scene's proxies.
]]
if not SERVER then return end

GMFMPB = GMFMPB or {}
local PB = GMFMPB

util.AddNetworkString("GMFMPB_OutfitSet")
util.AddNetworkString("GMFMPB_LinkSync")
util.AddNetworkString("GMFMPB_RestoreLinks")

local MAX_LINKS = 32

-- v0.5.6 diagnostics (read by the GMFMPB_DiagReq reply): how many link syncs arrived and how
-- many entries were stored or rejected (plus the last rejection reason)
PB.SvLinkStat = PB.SvLinkStat or { recv = 0, acc = 0, rej = 0, lastRej = "" }

-- [ply] = { { owner = ent, proxy = ent, origUID = string, item = number, partName = string,
--             pbp = Vector, pba = Angle, bp = Vector, ba = Angle }, ... }
local Links = {}

-- Read-only view of the saved links. sv_proxy.lua uses it to publish the proxy pose the server
-- holds (for ragdolls the root physics body, the same pose S.SetTransform writes) to its owner.
function PB.EachServerLink(fn)
	for ply, list in pairs(Links) do
		if IsValid(ply) and istable(list) then
			for _, l in ipairs(list) do
				if fn(ply, l) == false then return end
			end
		end
	end
end

local function canUse(ply)
	return IsValid(ply) and istable(SPeditor) and isfunction(SPeditor.CanUse) and SPeditor.CanUse(ply)
end

local function allow(ply)
	local S = SPeditor.Server
	if istable(S) and isfunction(S.Allow) and not S.Allow(ply) then return false end
	return true
end

local function notify(ply, text, kind)
	local S = SPeditor.Server
	if istable(S) and isfunction(S.Notice) then S.Notice(ply, text, kind or 1) end
end

---------------------------------------------------------------------
-- Phase 4: store an edited outfit (itemIdx 0 = append, 1..n = replace one item)
---------------------------------------------------------------------
net.Receive("GMFMPB_OutfitSet", function(_, ply)
	if not canUse(ply) then return end
	local S = SPeditor.Server
	if not istable(S) or not isfunction(S.ReadOwned) then return end
	if not allow(ply) then return end

	-- ownership first (S.ReadOwned reads the entity); same rule as GMFM's own PAC messages
	local ent = S.ReadOwned(ply)
	if not IsValid(ent) then return end

	local itemIdx = net.ReadUInt(8)
	local name    = net.ReadString()
	local len     = net.ReadUInt(16)
	local maxBytes = tonumber(S.PAC_MAX_BYTES) or 60000
	if len == 0 or len > maxBytes then
		notify(ply, "#pb_sv_failed", 1)
		return
	end
	local data = net.ReadData(len)
	if not data or #data == 0 then
		notify(ply, "#pb_sv_failed", 1)
		return
	end
	-- it must be valid compressed text, like GMFM's own check: what it says is read by PAC3
	local text = util.Decompress(data, 1048576)
	if not text or text == "" then
		notify(ply, "#pb_sv_failed", 1)
		return
	end

	local items = ent.SPeditor_PAC or {}
	if itemIdx == 0 then
		if #items >= (tonumber(S.PAC_MAX_OUTFITS) or 8) then
			notify(ply, "#pb_edit_max_outfits", 1)
			return
		end
		local clean = string.sub(tostring(name or ""), 1, 96)
		clean = string.gsub(clean, "[%c\"\\]", "")
		if clean == "" then clean = "gmfm_outfit" end
		items[#items + 1] = { name = clean, data = data }
	else
		if not items[itemIdx] then
			notify(ply, "#pb_edit_stale", 1)
			return
		end
		items[itemIdx].data = data
	end
	ent.SPeditor_PAC = (#items > 0) and items or nil
	if isfunction(S.PACSync) then S.PACSync(ent) end
end)

---------------------------------------------------------------------
-- Phase 3: proxy <-> part links
---------------------------------------------------------------------
net.Receive("GMFMPB_LinkSync", function(_, ply)
	if not canUse(ply) then return end
	if not allow(ply) then return end
	local S = SPeditor.Server
	if not istable(S) then return end

	local stat = PB.SvLinkStat
	stat.recv = stat.recv + 1
	local count = net.ReadUInt(8)
	if count > MAX_LINKS then
		stat.rej = stat.rej + count
		stat.lastRej = "count " .. tostring(count)
		return
	end
	local list = {}
	for _ = 1, count do
		local owner   = net.ReadEntity()
		local proxy   = net.ReadEntity()
		local origUID = net.ReadString()
		local item    = net.ReadUInt(8)
		local name    = net.ReadString()
		local pbp = SPeditor.ReadVecF()
		local pba = SPeditor.ReadAngF()
		local bp  = SPeditor.ReadVecF()
		local ba  = SPeditor.ReadAngF()

		-- only the player's own editor objects, and a real outfit-file UID
		local reason
		if not IsValid(owner) then reason = "owner invalid"
		elseif not IsValid(proxy) then reason = "proxy invalid"
		elseif not SPeditor.IsEditable(owner) then reason = "owner not editable"
		elseif not SPeditor.IsEditable(proxy) then reason = "proxy not editable"
		elseif owner.SPeditor_Owner ~= ply then reason = "owner not owned"
		elseif proxy.SPeditor_Owner ~= ply then reason = "proxy not owned"
		elseif not (isstring(origUID) and #origUID > 0 and #origUID <= 128) then reason = "origUID bad"
		end
		if reason then
			stat.rej = stat.rej + 1
			stat.lastRej = reason
		else
			stat.acc = stat.acc + 1
			list[#list + 1] = {
				owner = owner, proxy = proxy, origUID = origUID, item = item,
				partName = string.sub(tostring(name or ""), 1, 96),
				pbp = pbp, pba = pba, bp = bp, ba = ba,
			}
		end
	end
	Links[ply] = (#list > 0) and list or nil
end)

local function safeVec(v) return isvector(v) and v or vector_origin end
local function safeAng(a) return isangle(a) and a or angle_zero end

-- Scene save: refer to the objects by their number in the scene's object list
local function saveLinks(ply, ctx)
	local list = Links[ply]
	if not list or #list == 0 then return nil end
	local indexOf = istable(ctx) and ctx.indexOf
	if not istable(indexOf) then return nil end
	local out = {}
	for _, l in ipairs(list) do
		local oi = IsValid(l.owner) and indexOf[l.owner] or nil
		local pi = IsValid(l.proxy) and indexOf[l.proxy] or nil
		if oi and pi then
			out[#out + 1] = {
				owner = oi, proxy = pi,
				origUID = l.origUID, item = l.item, partName = l.partName,
				pbp = SPeditor.VecToTable(safeVec(l.pbp)),
				pba = SPeditor.AngToTable(safeAng(l.pba)),
				bp  = SPeditor.VecToTable(safeVec(l.bp)),
				ba  = SPeditor.AngToTable(safeAng(l.ba)),
			}
			if #out >= MAX_LINKS then break end
		end
	end
	if #out == 0 then return nil end
	return { version = 1, links = out }
end

-- Scene load: resolve the object numbers, keep the links, and tell the client. The message is
-- always sent (empty too) so the client clears the proxies and pending state of the last scene.
local function loadLinks(ply, data, ctx)
	Links[ply] = nil
	local ents = istable(ctx) and ctx.ents or {}
	local entries = {}
	if istable(data) and istable(data.links) then
		for _, it in ipairs(data.links) do
			if #entries >= MAX_LINKS then break end
			if istable(it) then
				local owner = ents[math.floor(tonumber(it.owner) or 0)]
				local proxy = ents[math.floor(tonumber(it.proxy) or 0)]
				local origUID = isstring(it.origUID) and string.sub(it.origUID, 1, 128) or ""
				if IsValid(owner) and IsValid(proxy) and origUID ~= ""
					and SPeditor.IsEditable(owner) and SPeditor.IsEditable(proxy)
					and owner.SPeditor_Owner == ply and proxy.SPeditor_Owner == ply then
					entries[#entries + 1] = {
						ownerIdx = owner:EntIndex(), ownerUID = owner.SPeditor_UID or 0,
						proxyIdx = proxy:EntIndex(), proxyUID = proxy.SPeditor_UID or 0,
						origUID = origUID,
						item = math.Clamp(math.floor(tonumber(it.item) or 0), 0, 255),
						partName = string.sub(isstring(it.partName) and it.partName or "", 1, 96),
						pbp = SPeditor.TableToVec(it.pbp) or vector_origin,
						pba = SPeditor.TableToAng(it.pba) or angle_zero,
						bp  = SPeditor.TableToVec(it.bp) or vector_origin,
						ba  = SPeditor.TableToAng(it.ba) or angle_zero,
					}
				end
			end
		end
	end

	local list = {}
	for _, e in ipairs(entries) do
		local owner, proxy = Entity(e.ownerIdx), Entity(e.proxyIdx)
		if IsValid(owner) and IsValid(proxy) then
			list[#list + 1] = {
				owner = owner, proxy = proxy, origUID = e.origUID, item = e.item,
				partName = e.partName, pbp = e.pbp, pba = e.pba, bp = e.bp, ba = e.ba,
			}
		end
	end
	Links[ply] = (#list > 0) and list or nil

	net.Start("GMFMPB_RestoreLinks")
	net.WriteUInt(#entries, 8)
	for _, e in ipairs(entries) do
		net.WriteUInt(e.ownerIdx, 16)
		net.WriteUInt(e.ownerUID, 32)
		net.WriteUInt(e.proxyIdx, 16)
		net.WriteUInt(e.proxyUID, 32)
		net.WriteString(e.origUID)
		net.WriteUInt(e.item, 8)
		net.WriteString(e.partName)
		SPeditor.WriteVecF(e.pbp)
		SPeditor.WriteAngF(e.pba)
		SPeditor.WriteVecF(e.bp)
		SPeditor.WriteAngF(e.ba)
	end
	net.Send(ply)
end

---------------------------------------------------------------------
-- Phase 5: outfit migration across the physics ("make animatable") switch
--
-- GMFM's physics toggle (SA.TogglePhysics -> Phys action 1/2, sv_saeditor.lua) replaces an
-- object with a new counterpart entity of the same model (makeCounterpart) and removes the old
-- one. It copies skin, look, name and flexes, but NOT ent.SPeditor_PAC: an outfit worn by the
-- old object would disappear with it. When a removed editor object had outfits and the player
-- has a freshly created, still outfit-less object of the same model, its outfit list is moved
-- there and re-synced (S.PACSync), so the outfits — and the client proxies, which re-resolve
-- their part by the unchanged outfit-file UniqueID — follow the new object.
---------------------------------------------------------------------
-- [ent] = RealTime() when the server created it (weak keys: no leak for removed entities)
local entCreated = setmetatable({}, { __mode = "k" })
hook.Add("OnEntityCreated", "GMFMPB.EntCreated", function(ent)
	if IsEntity(ent) then entCreated[ent] = RealTime() end
end)

local MIGRATE_WINDOW = 10   -- seconds: the counterpart is made moments before the old is removed

local function migrateOutfit(old)
	local items = old.SPeditor_PAC
	if not istable(items) or #items == 0 then return end
	local ply = old.SPeditor_Owner
	if not IsValid(ply) or not ply:IsPlayer() then return end
	local Sp = rawget(_G, "SPeditor")
	local S = istable(Sp) and Sp.Server
	if not istable(S) or not isfunction(S.List) or not isfunction(S.PACSync) then return end
	if not (istable(Sp) and isfunction(Sp.IsEditable)) then return end
	local okM, model = pcall(old.GetModel, old)
	if not okM or not isstring(model) or model == "" then return end

	local oldUID = tonumber(old.SPeditor_UID) or 0
	local now = RealTime()
	local best
	for _, cand in ipairs(S.List(ply)) do
		if IsValid(cand) and cand ~= old
			and Sp.IsEditable(cand)
			and cand.SPeditor_Owner == ply
			and not cand.SPeditor_PAC
			and (tonumber(cand.SPeditor_UID) or 0) > oldUID
			and entCreated[cand] and (now - entCreated[cand]) <= MIGRATE_WINDOW then
			local okC, cmodel = pcall(cand.GetModel, cand)
			if okC and cmodel == model then
				if not best or entCreated[cand] > entCreated[best] then best = cand end
			end
		end
	end
	if not best then return end

	local copy = {}
	for i, it in ipairs(items) do
		if istable(it) and isstring(it.data) then
			copy[i] = { name = (isstring(it.name) and it.name or "outfit"), data = it.data }
		end
	end
	if #copy == 0 then return end
	best.SPeditor_PAC = copy
	pcall(S.PACSync, best)
end

hook.Add("EntityRemoved", "GMFMPB.OutfitMove", function(ent)
	local ok, err = pcall(function()
		if istable(ent) and ent.SPeditor_PAC and ent.SPeditor_Owner then
			migrateOutfit(ent)
		end
	end)
	if not ok then warn("GMFMPB outfit move: " .. tostring(err)) end
end)

---------------------------------------------------------------------
-- Component registration (deferred: GMFM may load after this addon)
---------------------------------------------------------------------
local inited = false

local function init()
	if inited then return end
	local S = rawget(_G, "SPeditor")
	if not (istable(S) and isfunction(S.Component) and istable(S.Server) and isfunction(S.Server.ReadOwned)) then
		return
	end
	inited = true
	timer.Remove("GMFMPB.SvInit")

	local COMP = S.Component("pacbridge")
	COMP:SceneData(saveLinks, loadLinks)
	COMP:Hook("SPeditor_PlayerCleanup", function(ply) Links[ply] = nil end, "links")
	COMP:Hook("PlayerDisconnected", function(ply) Links[ply] = nil end, "links_dc")
end

timer.Create("GMFMPB.SvInit", 1, 0, init)
init()
