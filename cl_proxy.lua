--[[
GM:FM PAC3 Bridge — proxy entities (Phase 2 + Phase 3 persistence, client side).

For a selected part the user can create a hidden scene object ("proxy") of the same model, edit
it on the editor's native tracks (Animation Set Editor → bones / face), and this file forwards
the proxy's animated state to the PAC3 part every frame:

  flex      — proxy:GetFlexWeight(i) -> part:GetOwner():SetFlexWeight(i, w)   (same model, same ids)
  transform — the proxy's world delta from its spawn pose -> the part's local Position / Angles.
              v0.5.4: solved with matrices in the part's bone frame (see applyLinkPose), so the
              part follows moves/rotations of the proxy in the right direction on rotated bones.
              v0.5.5: the pose is taken from the SERVER (GMFMPB_ProxyPose / spawn reply): for a
              ragdoll that is the root physics body S.SetTransform writes. Reading the proxy
              through GMFM's client getter (SetupBones on smoothed client physics) gave a
              wobbling pose while GMFM dragged the proxy, which made the part twitch.
              v0.5.6: fixed the client getter call (GMFM's C.GetEntityTransform takes only the
              entity; passing the table as an argument made every call fail into the ragdoll's
              static entity origin fallback, the source of the garbage rotation in the debug
              output). A stale server pose now holds the last server pose instead of falling
              back to an unmoving pose, and the Think hook is registered with plain hook.Add so
              it no longer depends on GMFM being loaded when this file runs.
              v0.6.1: the proxy is forced not to draw on every client frame (NoDraw + a
              draw-nothing RenderOverride, GMFM's own cl_scene.lua pattern) and the PAC3 model
              part's look (sub materials such as tools/toolsinvisible, skin, bodygroups, size,
              colour) is mirrored onto it. Before, the proxy relied only on GMFM's hidden flag,
              which is applied by a 0.3 s poll while the editor is active and is flipped back
              to false twice right after spawning by GMFM's ResendNW2 — and the proxy had the
              raw model, so it appeared as the whole model under the PAC3 part.

The proxy is a plain GMFM object, so GMFM keyframes and interpolates it; this file only reads it
back and writes the PAC3 part. Links are keyed by part UniqueID and re-resolved each frame, so a
part re-attached by PAC3 is picked up again.

Phase 3: a link is tied to the object's SAVED PAC3 outfit — the part is located in the outfit
file by its original UniqueID. The client reports the link list to the server
(GMFMPB_LinkSync, sv_outfit.lua), which saves it with the GMFM scene through COMP:SceneData.
On scene load the server sends the links back with the restored objects' indices and UIDs, and
this file re-finds each part from its outfit-file UniqueID via PB.FindLivePart (the runtime
UniqueID is either the original or pac.Hash(entIndex .. origUID), see cl_outfit.lua), so the
proxy keeps driving the right part across a save/load even though entity indices change.
]]
GMFMPB = GMFMPB or {}
local PB = GMFMPB

-- [partUID] = { uid, owner, name, origUID, item, ent, entIdx, entUID, partRef, partBasePos,
--               partBaseAng, basePos, baseAng, sentPos, sentAng, poseActive, forwardMode,
--               poseSource, serverPos, serverAng, serverAt, createdAt }
PB.proxies = PB.proxies or {}
-- restored links waiting for their objects and PAC3 outfits to arrive
-- { ownerIdx, ownerUID, proxyIdx, proxyUID, origUID, item, partName, pbp, pba, bp, ba, t0 }
PB.pending = PB.pending or {}
-- [proxyEntIndex] = { uid, p, a, at }: latest server-published pose, for links still resolving
PB.serverPoseByEnt = PB.serverPoseByEnt or {}
PB.linksDirty = PB.linksDirty or false
PB.lastResolve = PB.lastResolve or 0
PB.lastErrProxy = PB.lastErrProxy or 0
-- v0.5.6 diagnostics: is the Think hook running and are server pose packets arriving
PB.proxyStats = PB.proxyStats or { hookTicks = 0, hookAt = 0, poseRecv = 0, poseAt = 0 }

local function logErr(prefix, err)
	if RealTime() - PB.lastErrProxy > 5 then
		PB.lastErrProxy = RealTime()
		PB.Log(prefix, tostring(err))
	end
end

local SERVER_POSE_MAXAGE = 2.0   -- seconds a server-published pose stays authoritative

-- GMFM's own "gizmo" transform read on the CLIENT. For a ragdoll GetPos() is the physics origin
-- (not where the gizmo sits), so GetEntityTransform reads bone 0 through SetupBones on the
-- client's smoothed physics — which can lag and wobble while the proxy is dragged. Kept only as
-- a fallback for when no server pose was ever received.
local function clientProxyTransform(ent)
	local S = rawget(_G, "SPeditor")
	local C = istable(S) and S.Client
	if istable(C) and isfunction(C.GetEntityTransform) then
		-- GMFM defines GetEntityTransform(ent) as a dot function (cl_scene.lua); passing C as
		-- the first argument made `ent` the table and the pcall fail every time (v0.5.5 bug)
		local okP, p, a = pcall(C.GetEntityTransform, ent)
		if okP and isvector(p) and isangle(a) then return p, a, "client" end
	end
	if not IsValid(ent) then return nil, nil, "none" end
	-- a ragdoll's entity origin never moves (GMFM's S.SetTransform moves its physics bodies);
	-- reading it as the pose produced a fake rotation delta — never use it for a ragdoll
	if ent:GetClass() == "prop_ragdoll" then return nil, nil, "ragdoll-origin" end
	return ent:GetPos(), ent:GetAngles(), "ent"
end

-- The proxy pose to forward: the server's own pose (authoritative). When the server stream is
-- stale (paused game, stalled publisher) the last server pose is held: it does not twitch and it
-- is zero-delta at rest. The client read is only used when no server pose was ever received.
-- Returns p, a, source ("server" / "server-stale" / "client" / "ent" / "none").
local function proxyTransform(link)
	if isvector(link.serverPos) and isangle(link.serverAng) then
		local at = link.serverAt
		if at and (RealTime() - at) <= SERVER_POSE_MAXAGE then
			return link.serverPos, link.serverAng, "server"
		end
		return link.serverPos, link.serverAng, "server-stale"
	end
	return clientProxyTransform(link.ent)
end

local function entUID(ent)
	if not IsValid(ent) then return 0 end
	local ok, uid = pcall(ent.GetNW2Int, ent, "SPeditor_UID", 0)
	return (ok and tonumber(uid)) or 0
end

local function resolveProxy(uid)
	local link = PB.proxies[uid]
	if not link then return nil end
	if IsValid(link.ent) then
		if PB.HideProxy then PB.HideProxy(link.ent) end
		return link
	end
	-- the spawn response has not arrived yet: the link exists but has no entity
	if not link.entIdx then return nil end
	-- the entity may have been recreated (scene reload): find it again by index, else drop it
	local ent = Entity(link.entIdx)
	if IsValid(ent) and SPeditor.IsEditable(ent)
		and (not link.entUID or link.entUID == 0 or entUID(ent) == link.entUID) then
		link.ent = ent
		if PB.HideProxy then PB.HideProxy(link.ent) end
		return link
	end
	if RealTime() - (link.createdAt or RealTime()) > 5 then
		PB.proxies[uid] = nil
		PB.linksDirty = true
	end
	return nil
end

-- The part this proxy drives, re-resolved in the current scene (outfits are re-attached often)
local function resolvePart(link)
	local ent = link.owner
	if not IsValid(ent) then return nil end
	return PB.FindPart(ent, link.uid)
end

---------------------------------------------------------------------
-- Transform solve (v0.5.4)
--
-- PAC3 stores a part's Position/Angles in its parent bone's LOCAL frame; the proxy moves in
-- WORLD space. Adding a world delta straight to the local offset (the pre-0.5.4 code) sends a
-- rotated bone's part off in the wrong direction and composes Euler angles wrongly, which showed
-- up as twitching while dragging/rotating the proxy on a hand (or any rotated) bone.
--
-- PAC3's own math (base_movable.lua BuildWorldMatrix / parts/bone.lua BuildBonePositions2):
--   base_movable (model2 / legacy model):
--     W = B * T(P) * R(A) * T(offP) * R(offA)          B = part:GetBoneMatrix()
--   bone3:
--     W = B * T(P + offP) * R(A + offA)                B = bone_matrix (unmodified bone)
-- where T(v) is a translation-only matrix and R(a) an angle-only matrix (GMod's VMatrix
-- Translate/Rotate are post-multiply = these factors on the RIGHT of the matrix).
--
-- World move of the proxy:  D = M(now) * inverse(M(spawn))
-- In the bone frame:        Q = B^-1 * D * B
--   base_movable: Q * T(P0) * R(A0)                    = T(P') * R(A')
--   bone3:        Q * T(P0+offP) * R(A0+offA)          = T(P'+offP) * R(A'+offA)
-- B and the offsets are read live, so the part keeps following the bone's own animation or
-- GMFM bone poses, and property edits to offsets take effect on the next frame.
--
-- Unsupported cases (aim parts / EyeAngles, bone3 FollowPart, non-unit bone3 scale, other
-- classes, errors) fall back to the old additive approximation so nothing stops updating.
---------------------------------------------------------------------
local POS_EPS2 = 0.0001     -- (0.01 unit)^2
local ANG_EPS  = 0.01       -- degrees, summed over pitch/yaw/roll

local function isMatrix(m) return type(m) == "VMatrix" end

local function matClone(m)
	if not isMatrix(m) then return nil end
	local c = Matrix()
	c:Set(m)
	return c
end

-- T(pos) * R(ang): the matrix PAC3 builds with SetTranslation + SetAngles
local function matFrom(pos, ang)
	local m = Matrix()
	m:SetTranslation(pos)
	m:SetAngles(ang)
	return m
end

local function matTrans(v)
	local m = Matrix()
	m:SetTranslation(v)
	return m
end

local function matRot(ang)
	local m = Matrix()
	m:SetAngles(ang)
	return m
end

local function matInverse(m)
	if not isMatrix(m) then return nil end
	local ok, inv = pcall(m.GetInverse, m)
	if ok and isMatrix(inv) then return inv end
	local c = Matrix()
	c:Set(m)
	if pcall(c.Invert, c) then return c end
	return nil
end

local function hasAimOverride(part)
	if part.EyeAngles then return true end
	if isstring(part.AimPartName) and part.AimPartName ~= "" then return true end
	if IsValid(part.AimPart) then return true end
	return false
end

-- The bone frame a part is solved in. Returns B (cloned), mode ("movable" | "bone3"), offP,
-- offA — or nil, reason when this part kind cannot be solved with matrices.
local function partFrame(part)
	local cls = part.ClassName
	if cls == "bone3" then
		if IsValid(part.FollowPart) then return nil, "follow" end
		if hasAimOverride(part) then return nil, "aim" end
		local sz = tonumber(part.Size) or 1
		local sc = part.Scale
		if math.abs(sz - 1) > 0.0001 then return nil, "scale" end
		if isvector(sc) and (math.abs(sc.x - 1) > 0.0001 or math.abs(sc.y - 1) > 0.0001
			or math.abs(sc.z - 1) > 0.0001) then
			return nil, "scale"
		end
		-- bone_matrix is filled in by BuildBonePositions2 on the first render pass; before
		-- that GetBoneMatrix returns an identity placeholder, so read the raw field instead
		local bm = part.bone_matrix
		local B = matClone(bm)
		if not B then return nil, "bone" end
		local offP = isvector(part.PositionOffset) and part.PositionOffset or vector_origin
		local offA = isangle(part.AngleOffset) and part.AngleOffset or angle_zero
		return B, "bone3", offP, offA
	elseif cls == "model2" or cls == "model" then
		if hasAimOverride(part) then return nil, "aim" end
		if not isfunction(part.GetBoneMatrix) then return nil, "bone" end
		local ok, b = pcall(part.GetBoneMatrix, part)
		if not ok then return nil, "bone" end
		local B = matClone(b)
		if not B then return nil, "bone" end
		return B, "movable"
	end
	return nil, "class"
end

function PB.ProxyMode(part)
	if not istable(part) then return "none" end
	local ok, B, mode = pcall(partFrame, part)
	if not ok then return "legacy:error" end
	if B then return "matrix:" .. tostring(mode) end
	return "legacy:" .. tostring(mode or "unsupported")
end

local function readPartLocal(part)
	local P, A
	if isfunction(part.GetPosition) then
		local ok, v = pcall(part.GetPosition, part)
		if ok and isvector(v) then P = Vector(v) end
	elseif isvector(part.Position) then
		P = Vector(part.Position)
	end
	if isfunction(part.GetAngles) then
		local ok, v = pcall(part.GetAngles, part)
		if ok and isangle(v) then A = Angle(v) end
	elseif isangle(part.Angles) then
		A = Angle(part.Angles)
	end
	return P, A
end

local function movedEnough(link, p, a)
	local dPos = p - link.basePos
	if dPos:LengthSqr() > POS_EPS2 then return true end
	local dAng = Angle(a.p - link.baseAng.p, a.y - link.baseAng.y, a.r - link.baseAng.r)
	return math.abs(dAng.p) + math.abs(dAng.y) + math.abs(dAng.r) > ANG_EPS
end

-- Returns newPos, newAng, mode — or nil, reason when the matrix path does not apply.
local function solvePose(link, part, nowPos, nowAng)
	local B, mode, offP, offA = partFrame(part)
	if not B then return nil, mode end
	local P0, A0 = link.partBasePos, link.partBaseAng
	if not (isvector(P0) and isangle(A0)) then return nil, "base" end
	local baseInv = matInverse(matFrom(link.basePos, link.baseAng))
	if not baseInv then return nil, "inverse" end
	local D = matFrom(nowPos, nowAng) * baseInv
	local BInv = matInverse(B)
	if not BInv then return nil, "inverse" end
	local Q = BInv * D * B
	local P, A
	if mode == "bone3" then
		local m = Q * matTrans(P0 + offP) * matRot(A0 + offA)
		P = m:GetTranslation() - offP
		A = m:GetAngles() - offA
	else
		local m = Q * matFrom(P0, A0)
		P = m:GetTranslation()
		A = m:GetAngles()
	end
	if not (isvector(P) and isangle(A)) then return nil, "result" end
	return P, A, mode
end

local function writePose(link, part, P, A)
	local sent, sentA = link.sentPos, link.sentAng
	if isvector(sent) and isangle(sentA) then
		local d = P - sent
		local da = Angle(A.p - sentA.p, A.y - sentA.y, A.r - sentA.r)
		if d:LengthSqr() < 0.0000001 and math.abs(da.p) + math.abs(da.y) + math.abs(da.r) < 0.001 then
			return true
		end
	end
	local okP, r1 = pcall(part.SetPosition, part, P)
	local okA, r2 = pcall(part.SetAngles, part, A)
	if okP and okA then
		link.sentPos = Vector(P)
		link.sentAng = Angle(A)
		return true
	end
	return false, (not okP) and r1 or r2
end

-- Forward the proxy's pose delta to the part. force = write the resting pose too (used once
-- after a scene restore so the part sits where it was when the scene was saved).
local function applyLinkPose(link, part, force)
	if not IsValid(link.ent) then return end
	local p, a, src = proxyTransform(link)
	if not (isvector(p) and isangle(a)) then return end
	if not (isfunction(part.SetPosition) and isfunction(part.SetAngles)) then return end
	link.poseSource = src

	local moved = movedEnough(link, p, a)

	-- a re-attached part (outfit remount after add/delete/property edit) is a new table with
	-- the outfit's own local pose; clear the write cache and, while the proxy is at rest,
	-- adopt that pose as the new baseline so at-rest property edits are not undone
	if link.partRef ~= part then
		link.partRef = part
		link.sentPos, link.sentAng = nil, nil
		link.poseActive = false
		if not moved then
			local bp, ba = readPartLocal(part)
			if bp and ba then
				link.partBasePos, link.partBaseAng = bp, ba
			end
		end
	end

	if not (force or moved) then
		if link.poseActive then
			-- proxy returned to its spawn pose: restore the baseline exactly once (copies: PAC3's
			-- field getters return live references that a later write would alias)
			pcall(part.SetPosition, part, Vector(link.partBasePos))
			pcall(part.SetAngles, part, Angle(link.partBaseAng))
			link.poseActive = false
			link.sentPos, link.sentAng = nil, nil
			link.forwardMode = "rest"
		end
		return
	end

	local okS, P, A, mode = pcall(solvePose, link, part, p, a)
	if okS and isvector(P) and isangle(A) then
		local okW, werr = writePose(link, part, P, A)
		if not okW then logErr("proxy pose write: ", werr) end
		link.poseActive = true
		link.forwardMode = "matrix:" .. tostring(mode)
		return
	end

	-- fallback: the pre-0.5.4 additive approximation for parts the matrix solve does not
	-- support (aim / follow parts, unusual scales, other classes) or if a matrix call failed
	local reason = okS and tostring(isstring(A) and A or "unsupported") or tostring(P)
	local dPos = p - link.basePos
	local dAng = Angle(a.p - link.baseAng.p, a.y - link.baseAng.y, a.r - link.baseAng.r)
	pcall(part.SetPosition, part, link.partBasePos + dPos)
	pcall(part.SetAngles, part, link.partBaseAng + dAng)
	link.poseActive = true
	link.sentPos, link.sentAng = nil, nil
	link.forwardMode = "legacy:" .. reason
end

-- Diagnostics for gmfm_pacbridge_proxy / gmfm_pacbridge_trace: the pose source, move test, base,
-- solve result and write cache of a link right now (read-only; a failed solve is reported, not
-- written).
function PB.ProxyDebug(link, part)
	local out = {}
	if not istable(link) then return out end
	out.forwardMode = link.forwardMode
	out.poseSource = link.poseSource
	out.poseActive = link.poseActive
	out.basePos, out.baseAng = link.basePos, link.baseAng
	out.serverPos, out.serverAng, out.serverAt = link.serverPos, link.serverAng, link.serverAt
	out.sentPos, out.sentAng = link.sentPos, link.sentAng
	out.partBasePos, out.partBaseAng = link.partBasePos, link.partBaseAng
	local ent = link.ent
	if IsValid(ent) then
		out.entPos, out.entAng = ent:GetPos(), ent:GetAngles()
		local p, a, src = proxyTransform(link)
		out.pos, out.ang, out.src = p, a, src
		if isvector(p) and isangle(a) then
			out.moved = movedEnough(link, p, a)
			if istable(part) then
				local ok, P, A, mode = pcall(solvePose, link, part, p, a)
				if ok and isvector(P) and isangle(A) then
					out.solvedPos, out.solvedAng, out.solveMode = P, A, mode
				else
					out.solveErr = ok and tostring(A) or tostring(P)
				end
			end
		end
	end
	if istable(part) then
		local B = partFrame(part)
		if B then out.bonePos, out.boneAng = B:GetTranslation(), B:GetAngles() end
		out.livePos, out.liveAng = readPartLocal(part)
	end
	return out
end

-- The model to copy for a proxy: the part's own model (model2), else the model of the entity
-- the part is attached to (bone3 / flex / most other parts have no model of their own).
local function proxyModel(part)
	if isfunction(part.GetModel) then
		local ok, m = pcall(part.GetModel, part)
		if ok and isstring(m) and m ~= "" then return m end
	end
	if isstring(part.Model) and part.Model ~= "" then return part.Model end
	local owner
	if isfunction(part.GetOwner) then
		local ok, o = pcall(part.GetOwner, part)
		if ok then owner = o end
	end
	if IsValid(owner) and isfunction(owner.GetModel) then
		local ok, m = pcall(owner.GetModel, owner)
		if ok and isstring(m) and m ~= "" then return m end
	end
end

-- v0.6.1: a proxy is a control object only — the PAC3 part draws the model. GMFM's own
-- hidden flag (SPeditor_Hidden) applies NoDraw from a 0.3 s poll while the editor is active
-- (cl_scene.lua ApplyVisibility) and GMFM's ResendNW2 flips it to false for 0.1 s twice right
-- after spawning, so an unguarded proxy was drawn as the whole raw model. Force it not to draw
-- every frame in GMFM's own accepted way (a no-op RenderOverride, as for worn objects in
-- cl_scene.lua), and never leave RenderOverride nil so GMFM's FlatModels timer leaves it alone.
local function proxyDrawNothing() end

function PB.HideProxy(ent)
	if not IsValid(ent) then return end
	if not ent:GetNoDraw() then ent:SetNoDraw(true) end
	if ent.RenderOverride ~= proxyDrawNothing then ent.RenderOverride = proxyDrawNothing end
	if not ent.PBProxyNoShadow then
		ent.PBProxyNoShadow = true
		pcall(ent.DrawShadow, ent, false)
	end
end

-- The look of a PAC3 model2 part mirrored onto the proxy (v0.6.1), so even if it is ever
-- drawn (one frame between polls, a scene path that clears RenderOverride) it shows what the
-- PAC3 part shows — e.g. only the head when the outfit hides the body slots with
-- tools/toolsinvisible — and never the whole raw model.
local function splitSemi(s)
	local out, start = {}, 1
	while true do
		local i = string.find(s, ";", start, true)
		if not i then out[#out + 1] = string.sub(s, start) break end
		out[#out + 1] = string.sub(s, start, i - 1)
		start = i + 1
	end
	return out
end

local function cleanMat(path)
	if not isstring(path) then return nil end
	path = string.Trim(path)
	if path == "" then return nil end
	path = string.gsub(path, "\\", "/")
	path = string.gsub(path, "%.vmt$", "")
	if #path > 160 or string.find(path, "..", 1, true) then return nil end
	return path
end

local function partLook(live)
	local look = { subs = {}, groups = {}, skin = 255, scale = 1, color = { 255, 255, 255, 255 } }
	-- PAC3 model2 SetMaterials: ';'-separated list, the i-th entry is material slot i-1
	if isstring(live.Materials) and live.Materials ~= "" then
		local entries = splitSemi(live.Materials)
		-- engine sub material slots are 0..31 (GMFM cl_scene / sv_speditor)
		for i = 1, math.min(#entries, 32) do
			local path = cleanMat(entries[i])
			if path then look.subs[#look.subs + 1] = { i - 1, path } end
		end
	end
	look.material = cleanMat(isstring(live.Material) and live.Material or "") or ""

	-- PAC3 model2 ModelModifiers: "skin=1;name=2;..." (bodygroups and skin)
	local mods = {}
	if isstring(live.ModelModifiers) and live.ModelModifiers ~= "" then
		for k, v in string.gmatch(live.ModelModifiers, "([^;=]+)=([^;]*)") do
			local num = tonumber(string.Trim(v))
			if num then mods[string.Trim(k)] = num end
		end
	end
	local skin = mods.skin
	if skin == nil then skin = tonumber(live.Skin) end
	if skin ~= nil then look.skin = math.Clamp(math.floor(skin), 0, 254) end

	-- bodygroup names come from the part's own render entity (same model as the proxy); the
	-- "_name" alias is PAC3's rename when a material property has the same name
	local ren
	if isfunction(live.GetOwner) then
		local ok, o = pcall(live.GetOwner, live)
		if ok then ren = o end
	end
	if IsValid(ren) and isfunction(ren.GetBodyGroups) then
		local okG, groups = pcall(ren.GetBodyGroups, ren)
		if okG and istable(groups) then
			for _, info in ipairs(groups) do
				if istable(info) and tonumber(info.num) and info.num > 1 and #look.groups < 32 then
					local v = mods[info.name]
					if v == nil and isstring(info.name) then v = mods["_" .. info.name] end
					if v ~= nil then
						look.groups[#look.groups + 1] = {
							math.Clamp(math.floor(tonumber(info.id) or 0), 0, 255),
							math.Clamp(math.floor(v), 0, info.num - 1),
						}
					end
				end
			end
		end
	end

	-- uniform size: PAC3 draws the part with Scale * Size (model2 ApplyMatrix)
	local sz = tonumber(live.Size) or 1
	local sc = live.Scale
	local sx = 1
	if isvector(sc) then sx = tonumber(sc.x) or 1
	elseif istable(sc) then sx = tonumber(sc.x) or 1 end
	local scale = sz * sx
	if scale == scale and scale >= 0.05 and scale <= 10 then look.scale = scale end

	-- flat colour: PAC3 PreEntityDraw uses Color * Brightness and Alpha
	local r, g, b = 1, 1, 1
	local col = live.Color
	if isvector(col) then r, g, b = col.x, col.y, col.z
	elseif istable(col) then r, g, b = tonumber(col.r) or 1, tonumber(col.g) or 1, tonumber(col.b) or 1 end
	local br = tonumber(live.Brightness) or 1
	local al = tonumber(live.Alpha) or 1
	look.color = {
		math.Clamp(math.Round(r * br * 255), 0, 255),
		math.Clamp(math.Round(g * br * 255), 0, 255),
		math.Clamp(math.Round(b * br * 255), 0, 255),
		math.Clamp(math.Round(al * 255), 0, 255),
	}
	return look
end

-- Ask the server for a hidden object of the part's model at the part's current world pose.
-- The part must belong to the object's saved PAC3 outfit: a proxy is restored across scenes by
-- its outfit-file UniqueID, which a part only in PAC3's editor pool lacks. Phase 6: such a part
-- is captured into a saved outfit automatically before the proxy is requested.
function PB.ProxyCreate(part)
	if not istable(part) or not isstring(part.UniqueID) then
		PB.Notify(PB.L("pb_edit_sel_part"), 1)
		return
	end
	local owner = PB.Selected()
	if not IsValid(owner) then
		PB.Notify(PB.L("pb_edit_no_sel"), 1)
		return
	end
	if not PB.LuaData() then
		PB.Notify(PB.L("pb_edit_no_pac"), 1)
		return
	end

	local function create(info, livePart)
		local live = (istable(livePart) and livePart) or PB.FindPart(owner, part.UniqueID)
		if not istable(live) then
			PB.Notify(PB.L("pb_edit_stale"), 1)
			return
		end
		local uid = live.UniqueID
		if PB.proxies[uid] then PB.ProxyRemove(uid) end

		local model = proxyModel(live)
		if not model then
			PB.Notify(PB.L("pb_proxy_no_model"), 1)
			return
		end
		local pos = vector_origin
		local ang = angle_zero
		if isfunction(live.GetWorldPosition) then
			local okP, p = pcall(live.GetWorldPosition, live)
			if okP and isvector(p) then pos = p end
			local okA, a = pcall(live.GetWorldAngles, live)
			if okA and isangle(a) then ang = a end
		end
		local basePos, baseAng = vector_origin, angle_zero
		if isfunction(live.GetPosition) then
			local okB, b = pcall(live.GetPosition, live)
			if okB and isvector(b) then basePos = b end
		elseif isvector(live.Position) then
			basePos = live.Position
		end
		if isfunction(live.GetAngles) then
			local okB2, b2 = pcall(live.GetAngles, live)
			if okB2 and isangle(b2) then baseAng = b2 end
		elseif isangle(live.Angles) then
			baseAng = live.Angles
		end

		PB.proxies[uid] = {
			uid = uid, owner = owner, name = PB.PartName(live),
			origUID = info.uid, item = info.item,
			partBasePos = Vector(basePos), partBaseAng = Angle(baseAng),
			partRef = live,
			basePos = Vector(pos), baseAng = Angle(ang),
			createdAt = RealTime(),
		}
		PB.linksDirty = true

		net.Start("GMFMPB_ProxySpawn")
		net.WriteString(uid)
		net.WriteString(model)
		SPeditor.WriteVecF(pos)
		SPeditor.WriteAngF(ang)
		net.WriteString("[PAC] " .. PB.PartName(live))
		-- v0.6.1: the PAC3 part's look, mirrored onto the proxy (sv_proxy.lua applies it).
		-- Counts are capped so they always fit their bit widths.
		local look = partLook(live)
		net.WriteString(look.material)
		net.WriteUInt(math.min(#look.subs, 32), 6)
		for i = 1, math.min(#look.subs, 32) do
			local sub = look.subs[i]
			net.WriteUInt(sub[1], 8)
			net.WriteString(sub[2])
		end
		net.WriteUInt(look.skin, 8)
		net.WriteUInt(math.min(#look.groups, 32), 6)
		for i = 1, math.min(#look.groups, 32) do
			local g = look.groups[i]
			net.WriteUInt(g[1], 8)
			net.WriteUInt(g[2], 8)
		end
		net.WriteFloat(look.scale)
		net.WriteUInt(look.color[1], 8)
		net.WriteUInt(look.color[2], 8)
		net.WriteUInt(look.color[3], 8)
		net.WriteUInt(look.color[4], 8)
		net.SendToServer()
	end

	PB.EnsureSaved(owner, part, create, function(msg)
		PB.Notify(tostring(msg or PB.L("pb_proxy_need_outfit")), 1)
	end)
end

function PB.ProxyRemove(uid)
	local link = PB.proxies[uid]
	if link and IsValid(link.ent) then
		net.Start("GMFMPB_ProxyRemove")
		net.WriteEntity(link.ent)
		-- the index may be reused by a new object before this arrives: the server checks the UID
		net.WriteUInt(link.entUID or entUID(link.ent), 32)
		net.SendToServer()
	end
	if link then PB.linksDirty = true end
	PB.proxies[uid] = nil
end

net.Receive("GMFMPB_ProxySpawned", function()
	local uid = net.ReadString()
	local idx = net.ReadUInt(16)
	local uidNum = net.ReadUInt(32)
	local sp = SPeditor.ReadVecF()
	local sa = SPeditor.ReadAngF()
	local link = PB.proxies[uid]
	if not link then
		-- the link was cancelled before the spawn reply arrived: remove the orphan proxy once
		-- its entity has reached this client (checked by UID so a reused index is left alone)
		timer.Simple(0.5, function()
			local ent = Entity(idx)
			if IsValid(ent) and (uidNum == 0 or entUID(ent) == uidNum) then
				PB.HideProxy(ent)
				net.Start("GMFMPB_ProxyRemove")
				net.WriteEntity(ent)
				net.WriteUInt(uidNum, 32)
				net.SendToServer()
			end
		end)
		return
	end
	link.entIdx = idx
	link.entUID = uidNum
	local ent = Entity(idx)
	if IsValid(ent) and (uidNum == 0 or entUID(ent) == uidNum) then
		link.ent = ent
		PB.HideProxy(ent)
		-- re-capture the base from where the proxy actually landed on the SERVER (not the part's
		-- computed pose or the client's view), so the transform delta is zero at rest and only
		-- real proxy movement is forwarded
		if isvector(sp) and isangle(sa) then
			link.basePos, link.baseAng = Vector(sp), Angle(sa)
			link.serverPos, link.serverAng, link.serverAt = Vector(sp), Angle(sa), RealTime()
		else
			local p, a = clientProxyTransform(ent)
			if isvector(p) and isangle(a) then
				link.basePos, link.baseAng = Vector(p), Angle(a)
			end
		end
	end
	PB.linksDirty = true
end)

-- Server-published proxy pose (sv_proxy.lua): the authoritative pose of every saved proxy, sent
-- on change and as a 0.5 s heartbeat. Also cached by entity index so a link restored from a
-- scene (which resolves on a later Think) starts from the server pose right away.
net.Receive("GMFMPB_ProxyPose", function()
	local idx    = net.ReadUInt(16)
	local uidNum = net.ReadUInt(32)
	local sp     = SPeditor.ReadVecF()
	local sa     = SPeditor.ReadAngF()
	if not (isvector(sp) and isangle(sa)) then return end
	local now = RealTime()
	local ent = Entity(idx)
	-- the index may have been reused since the packet was sent
	if IsValid(ent) and uidNum ~= 0 and entUID(ent) ~= uidNum then return end
	PB.proxyStats.poseRecv = PB.proxyStats.poseRecv + 1
	PB.proxyStats.poseAt = now
	PB.serverPoseByEnt[idx] = { uid = uidNum, p = Vector(sp), a = Angle(sa), at = now }
	-- v0.6.1: a restored proxy is hidden as soon as it exists, even before its outfit/part is
	-- attached (PB.pending is resolved on a later Think)
	if IsValid(ent) and (uidNum == 0 or entUID(ent) == uidNum) then
		for _, e in ipairs(PB.pending or {}) do
			if e.proxyIdx == idx and (e.proxyUID == 0 or e.proxyUID == uidNum) then
				PB.HideProxy(ent)
				break
			end
		end
	end
	for _, link in pairs(PB.proxies) do
		local sameEnt = IsValid(ent) and link.ent == ent
		local sameIdx = link.entIdx == idx
			and (link.entUID == nil or link.entUID == 0 or link.entUID == uidNum)
		if sameEnt or sameIdx then
			link.serverPos, link.serverAng, link.serverAt = Vector(sp), Angle(sa), now
			if not IsValid(link.ent) and IsValid(ent)
				and (uidNum == 0 or entUID(ent) == uidNum) then
				link.ent = ent
			end
			if IsValid(link.ent) then PB.HideProxy(link.ent) end
		end
	end
end)

---------------------------------------------------------------------
-- Phase 3: link persistence (server side in sv_outfit.lua)
---------------------------------------------------------------------
-- Snapshot of the current links, sent when they change. Deferred while a freshly requested
-- proxy entity has not arrived yet (the server needs a real entity to store).
function PB.SyncLinks()
	if not PB.linksDirty then return end
	local now = RealTime()
	local list = {}
	for _, link in pairs(PB.proxies) do
		if IsValid(link.ent) and IsValid(link.owner) then
			list[#list + 1] = link
		elseif not link.entIdx or (now - (link.createdAt or now)) < 5 then
			-- the spawn reply / entity is still on its way: try again on the next tick
			return
		end
	end
	if #list > 32 then
		table.sort(list, function(a, b) return (a.createdAt or 0) < (b.createdAt or 0) end)
		while #list > 32 do table.remove(list) end
	end
	net.Start("GMFMPB_LinkSync")
	net.WriteUInt(#list, 8)
	for _, link in ipairs(list) do
		net.WriteEntity(link.owner)
		net.WriteEntity(link.ent)
		net.WriteString(link.origUID or "")
		net.WriteUInt(math.Clamp(math.floor(tonumber(link.item) or 0), 0, 255), 8)
		net.WriteString(string.sub(tostring(link.name or ""), 1, 96))
		SPeditor.WriteVecF(link.partBasePos or vector_origin)
		SPeditor.WriteAngF(link.partBaseAng or angle_zero)
		SPeditor.WriteVecF(link.basePos or vector_origin)
		SPeditor.WriteAngF(link.baseAng or angle_zero)
	end
	net.SendToServer()
	PB.linksDirty = false
end

timer.Create("GMFMPB.LinkSync", 0.25, 0, function()
	if PB.linksDirty then
		local ok, err = pcall(PB.SyncLinks)
		if not ok then logErr("link sync: ", err) end
	end
end)

-- Restored links of a loaded scene. Nothing is resolved yet: the entities replicate and GMFM's
-- cl_pac puts the outfits on (S.PACRestore schedules PACSync 0.2 s after the load), so a Think
-- tick resolves each entry once its owner, proxy and PAC3 part are there.
net.Receive("GMFMPB_RestoreLinks", function()
	local count = net.ReadUInt(8)
	local list = {}
	for _ = 1, count do
		list[#list + 1] = {
			ownerIdx = net.ReadUInt(16),
			ownerUID = net.ReadUInt(32),
			proxyIdx = net.ReadUInt(16),
			proxyUID = net.ReadUInt(32),
			origUID  = net.ReadString(),
			item     = net.ReadUInt(8),
			partName = net.ReadString(),
			pbp = SPeditor.ReadVecF(),
			pba = SPeditor.ReadAngF(),
			bp  = SPeditor.ReadVecF(),
			ba  = SPeditor.ReadAngF(),
			t0 = RealTime(),
		}
	end
	-- the server replaced its link list with this scene's: whatever was here before is gone
	PB.proxies = {}
	PB.pending = list
	PB.serverPoseByEnt = {}
	PB.linksDirty = false
end)

local function entityMatching(idx, wantUID)
	local ent = Entity(idx)
	if not IsValid(ent) then return nil end
	if wantUID ~= 0 and entUID(ent) ~= wantUID then return nil end
	return ent
end

local function processPending()
	if not istable(PB.pending) or #PB.pending == 0 then return end
	local now = RealTime()
	if now - PB.lastResolve < 0.1 then return end
	PB.lastResolve = now
	local keep = {}
	for _, e in ipairs(PB.pending) do
		local proxy = entityMatching(e.proxyIdx, e.proxyUID)
		-- v0.6.1: hide the proxy as soon as it exists — the outfit (its part) may take a moment
		-- to re-attach after a scene load, and the proxy must never be drawn on its own
		if IsValid(proxy) then PB.HideProxy(proxy) end
		local owner = entityMatching(e.ownerIdx, e.ownerUID)
		if IsValid(owner) and IsValid(proxy) then
			-- the outfit may not be attached yet: FindLivePart returns nil until GMFM's cl_pac puts it on
			local part, liveUID = PB.FindLivePart(owner, e.origUID)
			if part then
				local link = {
					uid = liveUID, owner = owner, name = e.partName,
					origUID = e.origUID, item = e.item,
					partBasePos = Vector(e.pbp), partBaseAng = Angle(e.pba),
					basePos = Vector(e.bp), baseAng = Angle(e.ba),
					ent = proxy, entIdx = e.proxyIdx, entUID = e.proxyUID,
					createdAt = now,
				}
				-- a server pose that already arrived for this proxy (the publisher runs every
				-- server tick, the outfit may take a moment to re-attach) is used from the start
				local cached = PB.serverPoseByEnt[e.proxyIdx]
				if istable(cached) and (cached.uid == 0 or cached.uid == e.proxyUID)
					and (now - (cached.at or 0)) <= SERVER_POSE_MAXAGE then
					link.serverPos = Vector(cached.p)
					link.serverAng = Angle(cached.a)
					link.serverAt = cached.at
				end
				PB.proxies[liveUID] = link
				-- put the saved pose back on the freshly attached part once (at rest the delta
				-- is zero, so without force the part would keep the outfit file's own pose)
				applyLinkPose(link, part, true)
			elseif now - e.t0 > 15 then
				PB.Log("scene restore: PAC3 part not found for proxy '", tostring(e.partName or "?"), "'")
				PB.linksDirty = true
			else
				keep[#keep + 1] = e
			end
		elseif now - e.t0 > 15 then
			PB.Log("scene restore: objects missing for proxy '", tostring(e.partName or "?"), "'")
			PB.linksDirty = true
		else
			keep[#keep + 1] = e
		end
	end
	PB.pending = keep
end

-- Forward the proxy's animated state to the PAC3 part. Called on a Think hook.
function PB.ProxyForward()
	for uid, link in pairs(PB.proxies) do
		link = resolveProxy(uid)
		if not link then goto CONTINUE end
		local part = resolvePart(link)
		if not istable(part) then goto CONTINUE end

		-- flex: the proxy and the part's render entity share the same model, so flex ids match
		-- (pcall: a flex error must not stop the pose forwarding below — v0.5.6)
		local owner = isfunction(part.GetOwner) and part:GetOwner() or nil
		if IsValid(owner) and isfunction(owner.SetFlexWeight) and isfunction(owner.GetFlexWeight) then
			local okF, errF = pcall(function()
				local nf = owner:GetFlexNum() or 0
				for i = 0, nf - 1 do
					local w = link.ent:GetFlexWeight(i)
					if math.abs(w - owner:GetFlexWeight(i)) > 0.0005 then
						owner:SetFlexWeight(i, w)
					end
				end
			end)
			if not okF then logErr("proxy flex: ", errF) end
		end

		applyLinkPose(link, part, false)
		::CONTINUE::
	end
end

-- A scene load replaces the editor's objects: old links point at removed entities. Restored
-- ones arrive through GMFMPB_RestoreLinks (above) and resolve in processPending.
hook.Add("SPeditor_SceneLoaded", "SPeditor.pacbridge.proxy", function()
	PB.proxies = {}
	PB.serverPoseByEnt = {}
	PB.linksDirty = false
end)

-- Resolve restored links, keep forwarding every frame while any proxy exists, and drop proxies
-- whose part/owner vanished. Registered with plain hook.Add + pcall: SPeditor.Hook at file load
-- aborted the registration when this addon loaded before GMFM (v0.5.5 proxy never forwarded).
local function proxyThink()
	PB.proxyStats.hookTicks = PB.proxyStats.hookTicks + 1
	PB.proxyStats.hookAt = RealTime()
	if istable(PB.pending) and #PB.pending > 0 then
		local okP, errP = pcall(processPending)
		if not okP then logErr("restore pending: ", errP) end
	end
	if next(PB.proxies) == nil then return end
	for uid, link in pairs(PB.proxies) do
		-- v0.6.1: the proxy never draws — re-assert every frame, so nothing GMFM does while
		-- the editor is not active (or its ResendNW2 flips the hidden flag) can show it
		if IsValid(link.ent) then PB.HideProxy(link.ent) end
		if not IsValid(link.owner) then
			-- the owner is truly gone (deleted / physics switch): drop the proxy too
			PB.ProxyRemove(uid)
		elseif not PB.FindPart(link.owner, uid) then
			-- every outfit edit (add / delete / property) remounts the outfit, which briefly
			-- detaches all parts: drop the link only if the part stays gone for a few seconds
			link.missingSince = link.missingSince or RealTime()
			if RealTime() - link.missingSince > 3 then PB.ProxyRemove(uid) end
		else
			link.missingSince = nil
		end
	end
	if next(PB.proxies) == nil then return end
	local ok, err = pcall(PB.ProxyForward)
	if not ok then logErr("proxy forward: ", err) end
end

hook.Add("Think", "SPeditor.pacbridge.proxy", function()
	local ok, err = pcall(proxyThink)
	if not ok then logErr("proxy think: ", err) end
end)
