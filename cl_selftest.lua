--[[
GM:FM PAC3 Bridge — console self-test (Phase 1).

  gmfm_pacbridge_selftest   prints the addon's view of the world: whether GMFM and PAC3 are
                            loaded, whether the component and its page are registered, what the
                            editor has selected, and the whole PAC3 part tree of that object.
  gmfm_pacbridge_nodes      prints what the page's DTree actually contains (text, expanded
                            state, child count per node) — the UI-side half of the selftest.

It reads the same helpers the page uses, so a green output means the page has everything it
needs; if the tree is empty while outfits are visible in game, the output shows whether the
problem is the selection, PAC3, ent.pac_outfits, or PAC3's own outfit pool (PB.PacRoots —
parts applied through PAC3's editor are not in ent.pac_outfits).
]]
GMFMPB = GMFMPB or {}
local PB = GMFMPB

local function say(fmt, ...)
	MsgC(Color(120, 200, 255), "[GMFM PAC Bridge test] ", string.format(fmt, ...))
	MsgC("\n")
end

local function dumpPart(part, depth, seen)
	if depth > PB.MAX_DEPTH or seen[part] then return end
	seen[part] = true
	Msg(string.rep("  ", depth) .. "- " .. PB.PartName(part) ..
		"  [" .. tostring(part.ClassName or "?") .. "  #" .. PB.PartUID(part) ..
		"  children: " .. #PB.Children(part) .. "]")
	for _, child in ipairs(PB.Children(part)) do dumpPart(child, depth + 1, seen) end
end

concommand.Add("gmfm_pacbridge_selftest", function()
	say("-----------------------------------------------------------")
	say("addon version:           %s", tostring(PB.VERSION or "?"))
	say("GMFM (SPeditor) loaded:  %s", tostring(PB.Ready()))
	say("PAC3 loaded:             %s", tostring(PB.PACReady()))
	say("component registered:    %s", tostring(istable(SPeditor) and istable(SPeditor.Components) and
		istable(SPeditor.Components.byId) and SPeditor.Components.byId[PB.COMP_ID] ~= nil and true or false))

	if PB.Ready() and istable(SPeditor.Components) and istable(SPeditor.Components.pages) then
		local hasPage = false
		for _, pg in ipairs(SPeditor.Components.pages) do
			if pg.id == PB.PAGE_ID then hasPage = true break end
		end
		say("page registered:         %s (%s in a %s window)", tostring(hasPage), PB.PAGE_ID, "left")
	end

	local ent = PB.Selected()
	say("selected object:         %s", IsValid(ent) and (PB.Display(ent) .. "  [" .. ent:GetClass() .. " #" .. ent:EntIndex() .. "]") or "none")

	if not IsValid(ent) then
		say("-> select an object in the editor and run the test again")
		return
	end

	local roots = PB.Roots(ent)
	local pacRoots = isfunction(PB.PacRoots) and PB.PacRoots(ent) or {}
	say("PAC3 outfit roots:       %d  (ent.pac_outfits slots: %s, PAC3-owned roots: %d)",
		#roots, istable(ent.pac_outfits) and tostring(table.Count(ent.pac_outfits)) or "none", #pacRoots)
	local seen = {}
	for _, part in ipairs(roots) do dumpPart(part, 0, seen) end

	-- live data vs the last tree the page built: a difference means the page is one tick behind
	if isfunction(PB.Signature) then
		local live  = PB.Signature(ent)
		local built = PB.state and PB.state.sig
		say("tree signature:          built: %s", tostring(built))
		say("                         live:  %s%s", tostring(live),
			(built ~= live) and "   <- page is stale, the ticker rebuilds within 0.25 s" or "")
	end

	if PB.state and PB.state.part then
		say("part selected in the page: %s  [%s  #%s]",
			PB.PartName(PB.state.part), tostring(PB.state.part.ClassName or "?"), PB.PartUID(PB.state.part))
	else
		say("part selected in the page: none")
	end
end)

-- The UI side of the page: what the DTree actually contains and whether each node is open.
-- If the selftest lists a child but this shows a collapsed folder, the problem is in the tree
-- widget, not in the data.
concommand.Add("gmfm_pacbridge_nodes", function()
	say("-----------------------------------------------------------")
	say("addon version:           %s", tostring(PB.VERSION or "?"))

	-- rebuild synchronously first, so this dump shows the page as it should be right now
	local forced = isfunction(PB.ForceRefresh) and PB.ForceRefresh() or false
	say("forced rebuild:          %s", tostring(forced))
	local last = PB.state and PB.state.last
	if istable(last) then
		say("last rebuild:            ok=%s did=%s%s", tostring(last.ok), tostring(last.did),
			last.err and ("   error: " .. last.err) or "")
	end
	local view = PB.state and PB.state.view
	say("view tree == state.tree: %s", tostring(istable(view) and view.tree == PB.state.tree))
	if istable(view) and IsValid(view.page) then
		say("page visible:            %s", tostring(view.page:IsVisible()))
		local left = SPeditor.UI and SPeditor.UI.LeftPanel
		if IsValid(left) and istable(left.pages) then
			local n = 0
			for _, p in ipairs(left.pages) do
				if p.id == PB.PAGE_ID then n = n + 1 end
			end
			say("pages with our id:       %d", n)
		end
	end

	-- the same data the rebuild had in hand: if these names differ from the walked nodes, the
	-- walk is looking at a different tree than the one just rebuilt
	local ent = PB.Selected()
	if IsValid(ent) then
		local names = {}
		for _, part in ipairs(PB.Roots(ent)) do
			names[#names + 1] = PB.PartName(part) .. " (" .. #PB.Children(part) .. ")"
		end
		say("live roots now:          %s", #names > 0 and table.concat(names, ", ") or "none")
	else
		say("live roots now:          no object selected")
	end

	local tree = PB.state and PB.state.tree
	if not IsValid(tree) then
		say("tree not built yet: open the GMFM editor and select an object first")
		return
	end
	local root = tree.RootNode
	if not IsValid(root) then
		say("tree has no root node")
		return
	end

	local function walk(node, depth)
		if depth > PB.MAX_DEPTH or not IsValid(node) then return end
		local okT, text     = pcall(node.GetText, node)
		local okE, expanded = pcall(node.GetExpanded, node)
		local okC, kids     = pcall(node.GetChildNodes, node)
		local okK, class    = pcall(node.GetClassName, node)
		local count = (okC and istable(kids)) and #kids or 0
		-- GetExpanded is a plain accessor: nil means SetExpanded was never called (a leaf or a
		-- node from a build that saw no children), which is different from a failed call.
		local exp
		if not okE then exp = "error"
		elseif expanded == nil then exp = "never set"
		else exp = tostring(expanded) end
		-- which part this node belongs to (set by addNode after the part was accepted)
		local partinfo = "part: none"
		if istable(node.Part) then
			partinfo = "part: " .. PB.PartName(node.Part) .. " #" .. PB.PartUID(node.Part)
		end
		say("%s- %s  [%s, expanded: %s, children: %d, %s]", string.rep("  ", depth),
			tostring(okT and text or "?"), tostring(okK and class or "?"), exp, count, partinfo)
		if count > 0 then
			for _, kid in ipairs(kids) do walk(kid, depth + 1) end
		end
	end

	local ok, top = pcall(root.GetChildNodes, root)
	local topCount = (ok and istable(top)) and #top or 0
	if topCount == 0 then
		say("the DTree has no nodes")
		return
	end
	for _, node in ipairs(top) do walk(node, 0) end
end)

-- The Phase 2 tracks: which parts have keys, how many, and the value each channel would take at
-- the current frame. If a slider edit does not move the part during playback, this shows whether
-- the key was recorded and what the interpolation resolves to.
concommand.Add("gmfm_pacbridge_tracks", function()
	say("-----------------------------------------------------------")
	local frame = PB.CurFrame and PB.CurFrame() or 0
	say("current frame:           %s", tostring(frame))
	local n = 0
	for uid, t in pairs(PB.tracks) do n = n + 1 end
	say("tracked parts:           %d", n)
	if n == 0 then return end

	for uid, t in pairs(PB.tracks) do
		local ent = IsValid(t.ent) and t.ent or PB.Selected()
		local part = IsValid(ent) and PB.FindPart(ent, uid) or nil
		say("- #%s  [%s]  keys: %d", PB.PartUID(part or { UniqueID = uid }), istable(part) and PB.PartName(part) or "missing", PB.TrackKeyCount(t))

		local pos = PB.TrackAt(t.pos, frame, "vector")
		local ang = PB.TrackAt(t.ang, frame, "angle")
		local size = PB.TrackAt(t.size, frame, "number")
		if pos or ang or size then
			say("    transform @f%s: pos %s  ang %s  size %s", tostring(frame),
				pos and tostring(pos) or "-", ang and tostring(ang) or "-", size and tostring(size) or "-")
		end
		local flexes = {}
		for name in pairs(t.flex) do flexes[#flexes + 1] = name end
		table.sort(flexes)
		for _, name in ipairs(flexes) do
			local w = PB.TrackAt(t.flex[name], frame, "number")
			if w then say("    flex %s @f%s = %s", name, tostring(frame), tostring(w)) end
		end
	end
end)

-- The Phase 2 proxy entities: which parts have a hidden scene object, and the flex values that
-- are being forwarded right now (proxy -> PAC3 part). If the face does not move while the proxy's
-- face is keyed, this shows whether the flex read is synced and whether the forward writes it.
concommand.Add("gmfm_pacbridge_proxy", function()
	say("-----------------------------------------------------------")
	local n = 0
	for _ in pairs(PB.proxies) do n = n + 1 end
	say("proxies:                 %d", n)
	-- v0.5.6: is the forward Think hook running, and are server pose packets arriving
	local st = istable(PB.proxyStats) and PB.proxyStats or {}
	say("hook: ticks=%d last=%s   pose packets: %d last=%s",
		tonumber(st.hookTicks) or 0,
		st.hookAt and string.format("%.2fs ago", RealTime() - st.hookAt) or "-",
		tonumber(st.poseRecv) or 0,
		st.poseAt and string.format("%.2fs ago", RealTime() - st.poseAt) or "-")
	if istable(PB.svDiag) and (RealTime() - (PB.svDiag.at or 0)) < 10 then
		local d = PB.svDiag
		say("server (%.1fs ago): links=%d mine=%d validProxies=%d poseSent=%d poseTicks=%d sync recv=%d acc=%d rej=%d%s%s",
			RealTime() - d.at, d.total, d.mine, d.valid, d.poseSent, d.poseTicks,
			d.recv, d.acc, d.rej,
			d.lastRej ~= "" and (" lastRej=" .. d.lastRej) or "",
			d.poseErr ~= "" and (" poseErr=" .. d.poseErr) or "")
	else
		say("server:                  run gmfm_pacbridge_server for server-side link/pose stats")
	end
	local np = istable(PB.pending) and #PB.pending or 0
	if np > 0 then say("restore pending:         %d", np) end
	for _, e in ipairs(istable(PB.pending) and PB.pending or {}) do
		say("  pending: %s  orig #%s  owner #%d (uid %d)  proxy #%d (uid %d)  age %.1fs",
			tostring(e.partName or "?"), tostring(e.origUID or "?"):sub(1, 8),
			e.ownerIdx, e.ownerUID, e.proxyIdx, e.proxyUID, RealTime() - (e.t0 or RealTime()))
	end
	for uid, link in pairs(PB.proxies) do
		local ent = IsValid(link.ent) and link.ent or (link.entIdx and Entity(link.entIdx))
		say("- #%s  %s  orig #%s item %d  linksDirty=%s  proxy: %s  [%s]",
			PB.PartUID({ UniqueID = uid }), link.name or "?", tostring(link.origUID or "?"):sub(1, 8),
			tonumber(link.item) or 0, tostring(PB.linksDirty and true or false),
			IsValid(ent) and (ent:GetClass() .. " #" .. ent:EntIndex()) or "missing",
			tostring(ent and ent:GetModel() or ""))
		local part = IsValid(link.owner) and PB.FindPart(link.owner, uid)
		local owner = istable(part) and isfunction(part.GetOwner) and part:GetOwner() or nil
		say("    forward: %s  class: %s  partRef: %s  base: pos %s  ang %s",
			tostring(link.forwardMode or (istable(part) and isfunction(PB.ProxyMode) and PB.ProxyMode(part)) or "not yet run"),
			tostring(istable(part) and part.ClassName or "-"),
			tostring(istable(part) and link.partRef == part or false),
			tostring(link.partBasePos), tostring(link.partBaseAng))
		if istable(part) then
			local cp, ca
			if isfunction(part.GetPosition) then
				local ok, v = pcall(part.GetPosition, part)
				if ok then cp = v end
			elseif isvector(part.Position) then cp = part.Position end
			if isfunction(part.GetAngles) then
				local ok, v = pcall(part.GetAngles, part)
				if ok then ca = v end
			elseif isangle(part.Angles) then ca = part.Angles end
			say("    live: pos %s  ang %s  ent origin: pos %s  ang %s",
				tostring(cp), tostring(ca),
				IsValid(ent) and tostring(ent:GetPos()) or "-",
				IsValid(ent) and tostring(ent:GetAngles()) or "-")
		end
		-- v0.5.5: what the forward step sees right now — pose source (server / client / ent),
		-- move test, solve result, write cache and the server-published pose
		if istable(part) and isfunction(PB.ProxyDebug) then
			local okD, d = pcall(PB.ProxyDebug, link, part)
			if okD and istable(d) then
				local age = (d.serverAt and string.format("%.2fs ago", RealTime() - d.serverAt)) or "-"
				say("    debug: pose src=%s moved=%s active=%s solve=%s%s",
					tostring(d.src), tostring(d.moved), tostring(d.poseActive),
					d.solvedPos and (tostring(d.solvedPos) .. "  ang " .. tostring(d.solvedAng)) or "-",
					d.solveErr and ("  err: " .. tostring(d.solveErr)) or "")
				say("    pose: pos %s  ang %s  server: pos %s  ang %s (%s)",
					tostring(d.pos), tostring(d.ang),
					tostring(d.serverPos or "-"), tostring(d.serverAng or "-"), age)
				say("    base: pos %s  ang %s  partBase: pos %s  ang %s",
					tostring(d.basePos), tostring(d.baseAng),
					tostring(d.partBasePos), tostring(d.partBaseAng))
				if isvector(d.bonePos) then
					say("    bone B: pos %s  ang %s  sent: pos %s  ang %s",
						tostring(d.bonePos), tostring(d.boneAng),
						tostring(d.sentPos or "-"), tostring(d.sentAng or "-"))
				else
					say("    bone B: -  sent: pos %s  ang %s",
						tostring(d.sentPos or "-"), tostring(d.sentAng or "-"))
				end
			end
		end
		if IsValid(ent) and IsValid(owner) and owner.GetFlexNum then
			local nf = owner:GetFlexNum() or 0
			for i = 0, nf - 1 do
				local pw, ow = ent:GetFlexWeight(i), owner:GetFlexWeight(i)
				if math.abs(pw) > 0.001 or math.abs(ow) > 0.001 then
					say("    flex #%d %-24s proxy=%.3f  part=%.3f", i, tostring(owner:GetFlexName(i)), pw, ow)
				end
			end
		end
	end
end)

-- Phase 4: the object's outfit items, decoded, with each node's outfit-file UniqueID, the live
-- UniqueID PAC3 hashes from it, and whether a live part with that UID is attached right now.
-- Use it to see why a part cannot be deleted (preview part not in a file) or why a restored
-- proxy did not find its part (live UID mismatch).
concommand.Add("gmfm_pacbridge_outfits", function()
	say("-----------------------------------------------------------")
	say("addon version:           %s", tostring(PB.VERSION or "?"))
	local ent = PB.Selected()
	if not IsValid(ent) then
		say("no object selected — select one in the editor first")
		return
	end
	say("object:                  %s  [%s #%d]", PB.Display(ent), ent:GetClass(), ent:EntIndex())
	local ld = isfunction(PB.LuaData) and PB.LuaData() or nil
	say("luadata available:       %s", tostring(ld ~= nil))
	local items = isfunction(PB.PACItems) and PB.PACItems(ent) or {}
	say("outfit items:            %d", #items)
	local pacRoots = isfunction(PB.PacRoots) and PB.PacRoots(ent) or {}
	say("PAC3-owned roots:        %d  (applied through PAC3's own editor, not saved in GMFM yet)", #pacRoots)
	for _, r in ipairs(pacRoots) do
		say("- PAC3 root: %s  [%s  #%s]", PB.PartName(r), tostring(r.ClassName or "?"), PB.PartUID(r))
	end
	for i, it in ipairs(items) do
		say("- item %d: %s  (compressed %d bytes)", i, tostring(it.name or "?"), #(it.data or ""))
		local roots, err
		if isfunction(PB.DecodeItem) then roots, err = PB.DecodeItem(it) end
		if not roots then
			say("    decode failed: %s", tostring(err or "no decoder"))
		else
			local function walk(node, depth)
				if depth > PB.MAX_DEPTH or not istable(node) then return end
				local s = istable(node.self) and node.self or {}
				local orig = isstring(s.UniqueID) and s.UniqueID ~= "" and s.UniqueID or nil
				local part, live
				if orig and isfunction(PB.FindLivePart) then part, live = PB.FindLivePart(ent, orig) end
				local state
				if part then
					state = "attached as #" .. tostring(live):sub(1, 8)
				else
					local short = {}
					if orig and isfunction(PB.LiveUIDCandidates) then
						for _, c in ipairs(PB.LiveUIDCandidates(ent, orig)) do
							short[#short + 1] = "#" .. tostring(c):sub(1, 8)
						end
					end
					state = "not attached" .. (#short > 0 and (" (candidates " .. table.concat(short, " / ") .. ")") or "")
				end
				say("%s%s  %s  orig #%s  %s", string.rep("  ", depth + 2),
					tostring(s.ClassName or "?"), tostring(s.Name or ""),
					orig and orig:sub(1, 8) or "?", state)
				for _, c in ipairs(istable(node.children) and node.children or {}) do
					walk(c, depth + 1)
				end
			end
			for _, r in ipairs(roots) do walk(r, 0) end
		end
	end
end)

-- v0.5.5: sample the proxy forward state 10 times a second for a few seconds while dragging the
-- gizmo. Prints the pose source (server / client), pose, move test, solved part pose and the last
-- written values, so a remaining jitter can be pinned to the server pose, the solve, or the
-- part write. Usage: gmfm_pacbridge_trace [seconds]   (gmfm_pacbridge_trace 0 stops early)
local trace = { stopAt = 0, last = 0, count = 0 }

local function fmtVec(v)
	return isvector(v) and string.format("%.2f %.2f %.2f", v.x, v.y, v.z) or "-"
end

local function fmtAng(a)
	return isangle(a) and string.format("%.1f %.1f %.1f", a.p, a.y, a.r) or "-"
end

concommand.Add("gmfm_pacbridge_trace", function(_, _, args)
	local dur = tonumber(args and args[1] or "") or 4
	if dur <= 0 then
		trace.stopAt = 0
		say("trace stopped after %d samples", trace.count)
		return
	end
	dur = math.Clamp(dur, 0.5, 30)
	trace.stopAt = RealTime() + dur
	trace.last = 0
	trace.count = 0
	say("tracing proxy poses for %.1f s (gmfm_pacbridge_trace 0 stops early)", dur)
end)

hook.Add("Think", "GMFMPB.Trace", function()
	if trace.stopAt <= 0 then return end
	local now = RealTime()
	if now > trace.stopAt or trace.count >= 200 then
		trace.stopAt = 0
		say("trace finished: %d samples", trace.count)
		return
	end
	if now - trace.last < 0.1 then return end
	trace.last = now
	if not isfunction(PB.ProxyDebug) then return end
	for uid, link in pairs(PB.proxies) do
		if IsValid(link.ent) then
			local part = IsValid(link.owner) and PB.FindPart(link.owner, uid) or nil
			if istable(part) then
				local ok, d = pcall(PB.ProxyDebug, link, part)
				if ok and istable(d) then
					local lines = string.format(
						"#%s %.2fs src=%s moved=%s active=%s mode=%s\n" ..
						"    pose %s | %s   solved %s | %s   err %s\n" ..
						"    base %s | %s   partBase %s | %s\n" ..
						"    live %s | %s   sent %s | %s   server %s | %s\n",
						tostring(uid):sub(1, 8), now, tostring(d.src), tostring(d.moved),
						tostring(d.poseActive), tostring(d.forwardMode),
						fmtVec(d.pos), fmtAng(d.ang), fmtVec(d.solvedPos), fmtAng(d.solvedAng),
						tostring(d.solveErr or "-"),
						fmtVec(d.basePos), fmtAng(d.baseAng), fmtVec(d.partBasePos), fmtAng(d.partBaseAng),
						fmtVec(d.livePos), fmtAng(d.liveAng), fmtVec(d.sentPos), fmtAng(d.sentAng),
						fmtVec(d.serverPos), fmtAng(d.serverAng))
					trace.count = trace.count + 1
					MsgC(Color(120, 200, 255), "[GMFM PAC Bridge trace] ")
					Msg(lines)
				end
			end
		end
	end
end)

-- v0.5.6: ask the server for its side of the proxy pipeline (saved links, pose publisher
-- counters, LinkSync accept/reject counts). The reply is cached in PB.svDiag so
-- gmfm_pacbridge_proxy can show it too.
net.Receive("GMFMPB_Diag", function()
	local total = net.ReadUInt(16)
	local mine = net.ReadUInt(16)
	local valid = net.ReadUInt(16)
	local poseSent = net.ReadUInt(32)
	local poseTicks = net.ReadUInt(32)
	local recv = net.ReadUInt(16)
	local acc = net.ReadUInt(16)
	local rej = net.ReadUInt(16)
	local lastRej = net.ReadString()
	local poseErr = net.ReadString()
	PB.svDiag = {
		at = RealTime(), total = total, mine = mine, valid = valid,
		poseSent = poseSent, poseTicks = poseTicks,
		recv = recv, acc = acc, rej = rej, lastRej = lastRej, poseErr = poseErr,
	}
	say("-----------------------------------------------------------")
	say("server: links=%d  mine=%d  validProxies=%d  poseSent=%d  poseTicks=%d",
		total, mine, valid, poseSent, poseTicks)
	say("server: linkSync recv=%d acc=%d rej=%d%s%s",
		recv, acc, rej,
		lastRej ~= "" and ("  lastRej=" .. lastRej) or "",
		poseErr ~= "" and ("  poseErr=" .. poseErr) or "")
end)

concommand.Add("gmfm_pacbridge_server", function()
	net.Start("GMFMPB_DiagReq")
	net.SendToServer()
end)
