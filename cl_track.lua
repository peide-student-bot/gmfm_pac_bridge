--[[
GM:FM PAC3 Bridge — independent part tracks (Phase 2).

The editor's own timeline (SAeditor) animates entities — bones and flexes — and does not know
about PAC3 parts. A PAC3 model part (model2) carries its transform on itself (Position / Angles /
Size) and its flexes on the render entity it creates (part:GetOwner()). So this file adds a
separate, per-part keyframe track that shares the editor's playhead: every frame it reads
SA.frame, interpolates the keys of the selected part, and writes the result straight back onto
the part. Nothing here touches GMFM's timeline or scene state; it only reads the public
SPeditor.Component("saeditor").SA table and drives PAC3 through its public setters.

Track shape (PB.tracks):
  [part.UniqueID] = {
    ent  = the entity the part belongs to (fallback: the current selection),
    pos  = { [frame] = Vector }, ang = { [frame] = Angle }, size = { [frame] = number },
    flex = { [flex name] = { [frame] = number } },
  }

Interpolation is linear (LerpVector / LerpAngle / LerpNumber), angles through SA.SlerpAngle
when the editor is present. A channel with no keys returns nil — the part is left as PAC3 had it.
]]
GMFMPB = GMFMPB or {}
local PB = GMFMPB

PB.tracks = PB.tracks or {}

-- The editor's timeline state (nil while SAeditor is not loaded)
local function SA()
	local S = rawget(_G, "SPeditor")
	if not istable(S) or not isfunction(S.Component) then return nil end
	local ok, c = pcall(S.Component, "saeditor")
	return (ok and istable(c) and istable(c.SA)) and c.SA or nil
end

-- The current frame (fractional during playback). 0 when there is no timeline.
function PB.CurFrame()
	local s = SA()
	return s and s.frame or 0
end

-- A key of one channel. chan is "pos" | "ang" | "size" | "flex:<name>". The frame is rounded to
-- the nearest whole frame; the value for "flex:<name>" is the weight (a number).
function PB.TrackKey(ent, uid, chan, frame, value)
	if not isstring(uid) or uid == "" then return end
	local t = PB.tracks[uid]
	if not t then
		t = { ent = ent, pos = {}, ang = {}, size = {}, flex = {} }
		PB.tracks[uid] = t
	end
	t.ent = IsValid(ent) and ent or t.ent
	local f = math.floor(frame + 0.5)
	if chan == "pos" or chan == "ang" or chan == "size" then
		t[chan][f] = value
	else
		local name = string.match(chan, "^flex:(.+)$")
		if name then
			t.flex[name] = t.flex[name] or {}
			t.flex[name][f] = value
		end
	end
end

-- The value of a channel at a (fractional) frame, or nil when the channel has no keys.
function PB.TrackAt(keys, frame, kind)
	local frames, n = {}, 0
	for f in pairs(keys) do frames[#frames + 1] = f n = n + 1 end
	if n == 0 then return nil end
	table.sort(frames)
	if frame <= frames[1] then return keys[frames[1]] end
	if frame >= frames[n] then return keys[frames[n]] end
	local a, b
	for i = 1, n - 1 do
		if frame >= frames[i] and frame <= frames[i + 1] then a, b = frames[i], frames[i + 1] break end
	end
	if not a then return keys[frames[n]] end
	local u = (frame - a) / math.max(b - a, 1e-6)
	if kind == "number" then return keys[a] + (keys[b] - keys[a]) * u end
	if kind == "vector" then return LerpVector(u, keys[a], keys[b]) end
	if kind == "angle" then
		local s = SA()
		if s and isfunction(s.SlerpAngle) then return s.SlerpAngle(keys[a], keys[b], u) end
		return LerpAngle(u, keys[a], keys[b])
	end
end

-- Number of keys in a track (all channels), for the console dump and the UI
function PB.TrackKeyCount(t)
	local n = 0
	for _, chan in pairs({ "pos", "ang", "size" }) do
		for _ in pairs(t[chan]) do n = n + 1 end
	end
	for _, fkeys in pairs(t.flex) do
		for _ in pairs(fkeys) do n = n + 1 end
	end
	return n
end

-- Write every tracked channel of every tracked part to its live part at the current frame.
-- A missing part (outfit re-attached, object removed) is skipped; the keys stay for later.
function PB.ApplyTracks()
	local s = SA()
	if not s then return end
	local frame = s.frame
	for uid, t in pairs(PB.tracks) do
		local ent = IsValid(t.ent) and t.ent or PB.Selected()
		if not IsValid(ent) then goto CONTINUE end
		local part = PB.FindPart(ent, uid)
		if not istable(part) then goto CONTINUE end

		local pos = PB.TrackAt(t.pos, frame, "vector")
		if pos and isfunction(part.SetPosition) then pcall(part.SetPosition, part, pos) end
		local ang = PB.TrackAt(t.ang, frame, "angle")
		if ang and isfunction(part.SetAngles) then pcall(part.SetAngles, part, ang) end
		local size = PB.TrackAt(t.size, frame, "number")
		if size and isfunction(part.SetSize) then pcall(part.SetSize, part, size) end

		local owner = isfunction(part.GetOwner) and part:GetOwner() or nil
		if IsValid(owner) and isfunction(owner.SetFlexWeight) and istable(pac) and isfunction(pac.GetFlexMap) then
			local map = pac.GetFlexMap(owner)
			for name, fkeys in pairs(t.flex) do
				local w = PB.TrackAt(fkeys, frame, "number")
				if w then
					local info = map and map[string.lower(name)]
					if info then pcall(owner.SetFlexWeight, owner, info.i, w) end
				end
			end
		end
		::CONTINUE::
	end
end

-- Remove the track of one part (its keys and its flex map)
function PB.TrackClear(uid) PB.tracks[uid] = nil end

-- Remove every track (all parts)
function PB.TrackClearAll() PB.tracks = {} end

---------------------------------------------------------------------
-- Frame driver
---------------------------------------------------------------------
-- Apply only when the playhead moved (playback or a scrub). While the playhead is still, a
-- slider edit writes the part directly (cl_ui_track.lua), so the track does not need to fight
-- it; re-applying every frame would pointlessly re-set values PAC3 already has.
PB.lastAppliedFrame = nil
-- plain hook.Add + pcall: SPeditor.Hook at file load aborted the registration when this addon
-- loaded before GMFM (v0.5.6; same fix as the proxy forward hook in cl_proxy.lua)
hook.Add("Think", "SPeditor.pacbridge.track", function()
	local okT, errT = pcall(function()
		if next(PB.tracks) == nil then return end
		local s = SA()
		if not s then return end
		if s.frame == PB.lastAppliedFrame then return end
		PB.lastAppliedFrame = s.frame
		local ok, err = pcall(PB.ApplyTracks)
		if not ok then
			PB.lastErrTrack = PB.lastErrTrack or 0
			if RealTime() - PB.lastErrTrack > 5 then
				PB.lastErrTrack = RealTime()
				PB.Log("track apply: " .. tostring(err))
			end
		end
	end)
	if not okT then
		PB.lastErrTrack = PB.lastErrTrack or 0
		if RealTime() - PB.lastErrTrack > 5 then
			PB.lastErrTrack = RealTime()
			PB.Log("track think: " .. tostring(errT))
		end
	end
end)
