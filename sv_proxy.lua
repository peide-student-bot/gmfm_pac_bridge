--[[
GM:FM PAC3 Bridge — proxy entities (Phase 2, server side).

A PAC3 part is a client-side render entity, so the editor's timeline cannot animate it. To let
the part be edited on the editor's native tracks, the client asks here for a hidden scene object
with the SAME model: it appears in the Animation Set Editor as an ordinary object (so its flexes
and bones are keyable on the timeline), the user edits it there, and the client forwards its
animated state to the PAC3 part every frame.

Nothing here changes GMFM: the proxy is created with GMFM's own public spawn path
(SPeditor.Server.SpawnModel), only hidden (SPeditor_Hidden) so it does not render, and removed
with SPeditor.Server.RemoveWithRecord so undo and cleanup keep working.

v0.5.5: the pose the SERVER holds for each saved proxy is published to its owner on change (and
as a 0.5 s heartbeat) with GMFMPB_ProxyPose, and included in the spawn reply. The client used to
read a ragdoll proxy's pose through its own SetupBones / smoothed client physics, which wobbles
while GMFM drags the proxy, and solved the PAC3 part from that (the part twitched). The server
pose is the exact one S.SetTransform wrote: for a ragdoll the root physics body.
v0.5.6: the publisher hook is registered with plain hook.Add (SPeditor.Hook at file load failed
when the addon loaded before GMFM), and GMFMPB_DiagReq / GMFMPB_Diag report the server-side link
and pose counters to the "gmfm_pacbridge_server" command.
v0.6.1: GMFMPB_ProxySpawn also carries the PAC3 model part's look (sub materials, whole
material, skin, bodygroups, uniform size, colour) and it is applied to the proxy here, so the
proxy matches the part (only the visible bones/materials) if it is ever drawn. The client
additionally forces the proxy not to draw every frame (cl_proxy.lua).
]]
if not SERVER then return end

GMFMPB = GMFMPB or {}
local PB = GMFMPB

util.AddNetworkString("GMFMPB_ProxySpawn")
util.AddNetworkString("GMFMPB_ProxySpawned")
util.AddNetworkString("GMFMPB_ProxyRemove")
util.AddNetworkString("GMFMPB_ProxyPose")

local function canUse(ply)
	return IsValid(ply) and SPeditor.CanUse(ply)
end

-- v0.6.1: material path check for the mirrored look (same shape GMFM's own cleanMaterial
-- accepts: no "..", only path characters, sane length; empty = not sent)
local function cleanMat(path)
	if not isstring(path) then return nil end
	path = string.Trim(path)
	if path == "" or #path > 160 then return nil end
	if string.find(path, "..", 1, true) then return nil end
	if not string.match(path, "^[%w_%-/%.]+$") then return nil end
	path = string.lower(string.gsub(path, "\\", "/"))
	path = string.gsub(path, "%.vmt$", "")
	if path == "" then return nil end
	return path
end

-- Read the look fields written by cl_proxy.lua (always read every field that was written,
-- whatever its value, so the net message stays in sync)
local function readLook()
	local look = { material = cleanMat(net.ReadString()) or "", subs = {}, skin = 255, groups = {}, scale = 1 }
	local subN = net.ReadUInt(6)
	for i = 1, subN do
		local slot = net.ReadUInt(8)
		local path = cleanMat(net.ReadString())
		if i <= 32 and slot < 32 and path then look.subs[#look.subs + 1] = { slot, path } end
	end
	look.skin = net.ReadUInt(8)
	local groupN = net.ReadUInt(6)
	for i = 1, groupN do
		local id, val = net.ReadUInt(8), net.ReadUInt(8)
		if i <= 32 then look.groups[#look.groups + 1] = { id, val } end
	end
	look.scale = net.ReadFloat()
	look.color = { net.ReadUInt(8), net.ReadUInt(8), net.ReadUInt(8), net.ReadUInt(8) }
	return look
end

-- Mirror the PAC3 part's look onto the proxy with the public entity setters (GMFM's safe
-- setters for skin / bodygroup / scale when available). Every step is pcall'd: a look field a
-- model does not support must never break the proxy spawn.
local function applyLook(ent, look)
	local S = SPeditor.Server
	if type(look) ~= "table" or not IsValid(ent) then return end
	if look.material ~= "" then pcall(ent.SetMaterial, ent, look.material) end
	for _, sub in ipairs(look.subs or {}) do
		pcall(ent.SetSubMaterial, ent, sub[1], sub[2])
	end
	if look.skin and look.skin >= 0 and look.skin < 255 then
		if istable(S) and isfunction(S.SetSkinSafe) then pcall(S.SetSkinSafe, ent, look.skin)
		else pcall(ent.SetSkin, ent, look.skin) end
	end
	for _, g in ipairs(look.groups or {}) do
		if istable(S) and isfunction(S.SetBodygroupSafe) then pcall(S.SetBodygroupSafe, ent, g[1], g[2])
		else pcall(ent.SetBodygroup, ent, g[1], g[2]) end
	end
	local scale = tonumber(look.scale) or 1
	if scale == scale and scale >= 0.05 and scale <= 10 and math.abs(scale - 1) > 0.001
		and istable(S) and isfunction(S.SetScale) then
		pcall(S.SetScale, ent, scale)
	end
	if istable(look.color) then
		local c = Color(look.color[1] or 255, look.color[2] or 255, look.color[3] or 255, look.color[4] or 255)
		pcall(ent.SetColor, ent, c)
		if c.a < 255 then pcall(ent.SetRenderMode, ent, RENDERMODE_TRANSCOLOR) end
	end
end

-- The pose the server holds for a proxy — the same one S.SetTransform writes: for a ragdoll the
-- root physics body (ent:GetPos() never moves for a ragdoll, GMFM moves its physics bodies),
-- otherwise the entity's own position / angles.
local function serverTransform(ent)
	local S = SPeditor.Server
	if istable(S) and isfunction(S.GetTransform) then
		local ok, p, a = pcall(S.GetTransform, ent)
		if ok and isvector(p) and isangle(a) then return p, a end
	end
	return ent:GetPos(), ent:GetAngles()
end

net.Receive("GMFMPB_ProxySpawn", function(_, ply)
	if not canUse(ply) then return end
	local partUID = net.ReadString()
	local model   = net.ReadString()
	local pos     = SPeditor.ReadVecF()
	local ang     = SPeditor.ReadAngF()
	local name    = net.ReadString()
	local look    = readLook()

	local S = SPeditor.Server
	if not istable(S) or not isfunction(S.SpawnModel) then return end
	local ent, err = S.SpawnModel(ply, model, pos, ang)
	if not IsValid(ent) then
		if isfunction(S.Notice) then S.Notice(ply, err or "#err_create", 1) end
		return
	end
	-- hidden: it is a control object, the PAC3 part already draws the model
	if isfunction(S.SetFlags) then S.SetFlags(ent, true, false) end
	-- v0.6.1: same appearance as the PAC3 part (e.g. only the head visible when the outfit hides
	-- the body slots with tools/toolsinvisible) — never the whole raw model
	applyLook(ent, look)
	if name ~= "" then ent:SetNW2String("SPeditor_Name", name) end

	-- the pose the proxy actually landed at on the server: the client uses it as the rest
	-- reference, so the forwarded delta is exactly zero while the proxy has not been moved
	local p, a = serverTransform(ent)

	net.Start("GMFMPB_ProxySpawned")
	net.WriteString(partUID)
	net.WriteUInt(ent:EntIndex(), 16)
	net.WriteUInt(ent.SPeditor_UID or 0, 32)
	SPeditor.WriteVecF(p)
	SPeditor.WriteAngF(a)
	net.Send(ply)
end)

net.Receive("GMFMPB_ProxyRemove", function(_, ply)
	if not canUse(ply) then return end
	local ent = net.ReadEntity()
	local uid = net.ReadUInt(32)
	if not IsValid(ent) or not SPeditor.IsEditable(ent) then return end
	local owner = ent:GetNW2Entity("SPeditor_OwnerPly")
	if IsValid(owner) and owner ~= ply then return end
	-- the index may belong to another object by now (scene load / undo): only remove our own
	if uid ~= 0 and (ent.SPeditor_UID or 0) ~= uid then return end
	local S = SPeditor.Server
	if istable(S) and isfunction(S.RemoveWithRecord) then
		S.RemoveWithRecord(ply, ent)
	else
		ent:Remove()
	end
end)

---------------------------------------------------------------------
-- Authoritative proxy pose stream (v0.5.5)
--
-- Every saved link's proxy (sv_outfit.lua keeps them per player) is sampled on the server Think
-- and sent when it changed or every 0.5 s as a heartbeat. Bandwidth is tiny (an index, a UID and
-- pos/ang), and the client always solves the PAC3 part from the exact pose the server holds.
---------------------------------------------------------------------
local HEARTBEAT = 0.5
local POSE_POS_EPS2 = 0.000001   -- (0.001 unit)^2
local POSE_ANG_EPS  = 0.01       -- degrees, summed over pitch/yaw/roll

-- v0.5.6 diagnostics (read by GMFMPB_DiagReq)
PB.poseSent = PB.poseSent or 0
PB.poseTicks = PB.poseTicks or 0
PB.lastPoseErr = PB.lastPoseErr or ""

-- weak keys: the entry of a removed proxy is collected with the entity
local lastSent = setmetatable({}, { __mode = "k" })

local function poseDiffers(lp, la, p, a)
	if not (isvector(lp) and isangle(la)) then return true end
	local dp = p - lp
	if dp:LengthSqr() > POSE_POS_EPS2 then return true end
	return math.abs(a.p - la.p) + math.abs(a.y - la.y) + math.abs(a.r - la.r) > POSE_ANG_EPS
end

local function publishPoses()
	-- EachServerLink lives in sv_outfit.lua (included after this file), so check at call time
	if not (istable(PB) and isfunction(PB.EachServerLink)) then return end
	local now = RealTime()
	PB.EachServerLink(function(ply, link)
		if not IsValid(ply) or not ply:IsPlayer() then return true end
		local proxy = link and link.proxy
		if not IsValid(proxy) then return true end
		local p, a = serverTransform(proxy)
		if not (isvector(p) and isangle(a)) then return true end
		local last = lastSent[proxy]
		if last and (now - last.t) < HEARTBEAT and not poseDiffers(last.p, last.a, p, a) then
			return true   -- unchanged and heartbeat not due
		end
		lastSent[proxy] = { p = Vector(p), a = Angle(a), t = now }
		net.Start("GMFMPB_ProxyPose")
		net.WriteUInt(proxy:EntIndex(), 16)
		net.WriteUInt(tonumber(proxy.SPeditor_UID) or 0, 32)
		SPeditor.WriteVecF(p)
		SPeditor.WriteAngF(a)
		net.Send(ply)
		PB.poseSent = PB.poseSent + 1
		return true
	end)
end

local function onThink()
	local ok, err = pcall(publishPoses)
	if ok then
		PB.poseTicks = PB.poseTicks + 1
	else
		PB.lastPoseErr = tostring(err)
		local now = RealTime()
		if not PB._poseErrAt or now - PB._poseErrAt > 5 then
			PB._poseErrAt = now
			warn("GMFMPB proxy pose: " .. tostring(err))
		end
	end
end

-- plain hook.Add: SPeditor.Hook at file load failed when this addon loaded before GMFM (v0.5.5
-- server publisher never ran); publishPoses itself checks EachServerLink at call time
hook.Add("Think", "GMFMPB.ProxyPose", onThink)

---------------------------------------------------------------------
-- Diagnostics (v0.5.6): the client asks "gmfm_pacbridge_server" and gets one line
---------------------------------------------------------------------
util.AddNetworkString("GMFMPB_DiagReq")
util.AddNetworkString("GMFMPB_Diag")

net.Receive("GMFMPB_DiagReq", function(_, ply)
	if not (IsValid(ply) and istable(SPeditor) and isfunction(SPeditor.CanUse) and SPeditor.CanUse(ply)) then return end
	local total, mine, valid = 0, 0, 0
	if isfunction(PB.EachServerLink) then
		PB.EachServerLink(function(ownerPly, link)
			total = total + 1
			if ownerPly == ply then
				mine = mine + 1
				if IsValid(link and link.proxy) then valid = valid + 1 end
			end
			return true
		end)
	else
		total, mine, valid = -1, -1, -1
	end
	local stat = PB.SvLinkStat or {}
	net.Start("GMFMPB_Diag")
	net.WriteUInt(math.Clamp(total, 0, 65535), 16)
	net.WriteUInt(math.Clamp(mine, 0, 65535), 16)
	net.WriteUInt(math.Clamp(valid, 0, 65535), 16)
	net.WriteUInt(math.Clamp(PB.poseSent or 0, 0, 0xFFFFFFFF), 32)
	net.WriteUInt(math.Clamp(PB.poseTicks or 0, 0, 0xFFFFFFFF), 32)
	net.WriteUInt(math.Clamp(stat.recv or 0, 0, 65535), 16)
	net.WriteUInt(math.Clamp(stat.acc or 0, 0, 65535), 16)
	net.WriteUInt(math.Clamp(stat.rej or 0, 0, 65535), 16)
	net.WriteString(string.sub(tostring(stat.lastRej or ""), 1, 160))
	net.WriteString(string.sub(tostring(PB.lastPoseErr or ""), 1, 160))
	net.Send(ply)
end)
