--[[
GM:FM PAC3 Bridge — the left-panel page with the PAC3 part tree (Phase 1).

The page is an ordinary SPeditor component page (COMP:AddPage in the init file), built inside
GMFM's left window next to the Animation Set Editor. It shows the object currently selected in
the editor and the PAC3 parts it wears: every outfit root from ent.pac_outfits and its children,
recursively.

Rebuilding is signature-driven: a "Think" of the page (4 times a second, not every frame)
compares a cheap signature (object index + UID + each root's UniqueID / creation counter /
child count) and rebuilds the tree only when it changed, so a 100-part outfit costs nothing
while the object and its parts stay the same. The DTree is always cleared and rebuilt as a
whole: PAC3 offers no per-node change notifications, and a stale node would hold a removed part.

Nothing here writes to GMFM or PAC3 state; selecting a node only records it in PB.state for
Phase 2 and shows its details at the bottom of the page.
]]
GMFMPB = GMFMPB or {}
local PB = GMFMPB

PB.VERSION = "0.6.2"

-- sig   — signature of the state the current tree was built from (nil = not built yet)
-- view  — { tree, apply, page } of the page built last (tree and its rebuild always agree)
-- last  — result of the most recent rebuild (ok / did / err / at), for the console commands
PB.state = PB.state or { sig = nil, ent = nil, part = nil, view = nil, last = nil }
PB.dirty = false                                              -- set by the selection hook

-- A signature of everything the tree depends on. Any part recreated by PAC3 gets a new creation
-- counter (part.Id, parts.lua) and usually a new UniqueID, so the signature changes.
local function signature(ent)
	if not IsValid(ent) then return "none" end
	local S = { "e" .. tostring(ent:EntIndex()) .. ":" .. tostring(ent:GetNW2Int("SPeditor_UID", 0)) }
	local ok = pcall(function()
		for _, part in ipairs(PB.Roots(ent)) do
			S[#S + 1] = tostring(part.UniqueID) .. "/" .. tostring(part.Id) .. "/" .. #PB.Children(part)
		end
	end)
	if not ok then S[#S + 1] = "err" end
	return table.concat(S, "|")
end
PB.Signature = signature   -- read by gmfm_pacbridge_selftest to tell a stale page from live data

function PB.BuildTreePage(page, host)
	local UI  = SPeditor.UI
	local S   = UI.S
	local COL = UI.PAL
	local L   = SPeditor.L

	-----------------------------------------------------------------
	-- Header: the object the tree belongs to + a refresh button
	-----------------------------------------------------------------
	local head = vgui.Create("DPanel", page)
	head:Dock(TOP)
	head:SetTall(S(24))
	head.Paint = function(_, w, h)
		surface.SetDrawColor(COL.HEADER)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(COL.ORANGE)
		surface.DrawRect(0, h - 2, w, 2)
	end

	local refresh = UI.IconButton(head, "icon16/arrow_refresh.png", L("pb_refresh"), function()
		PB.state.sig = nil
		PB.dirty = true
	end, nil, RIGHT)

	local entLabel = vgui.Create("DLabel", head)
	entLabel:Dock(FILL)
	entLabel:DockMargin(6, 0, 4, 0)
	entLabel:SetFont("SPeditor.Bold")
	entLabel:SetTextColor(COL.TEXT)
	entLabel:SetText(string.format(L("pb_parts_of"), "—"))

	-----------------------------------------------------------------
	-- Hint (what to do / why the tree is empty) and the selected part
	-----------------------------------------------------------------
	local hint = UI.Label(page, L("pb_no_sel"), COL.DIM)
	hint:SetWrap(true)
	hint:SetAutoStretchVertical(true)

	local detail = vgui.Create("DLabel", page)
	detail:Dock(BOTTOM)
	detail:DockMargin(6, 2, 6, 2)
	detail:SetFont("SPeditor.Small")
	detail:SetTextColor(COL.ORANGE)
	detail:SetText(L("pb_no_part_selected"))

	-----------------------------------------------------------------
	-- Proxy bar: the selected part + "Edit on timeline" button (cl_ui_track.lua)
	-----------------------------------------------------------------
	local trackHost = vgui.Create("DPanel", page)
	trackHost:Dock(BOTTOM)
	trackHost:SetTall(S(32))
	trackHost.Paint = function(_, w, h)
		surface.SetDrawColor(COL.TREE_BG)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(COL.HEADER)
		surface.DrawRect(0, 0, w, 2)
	end

	-----------------------------------------------------------------
	-- Add / delete part toolbar (Phase 4)
	-----------------------------------------------------------------
	local partBar = vgui.Create("DPanel", page)
	partBar:Dock(TOP)
	partBar:DockMargin(4, 2, 4, 2)
	partBar:SetTall(S(24))
	partBar.Paint = function() end

	local addBtn = vgui.Create("DButton", partBar)
	addBtn:Dock(LEFT)
	addBtn:SetWide(S(88))
	addBtn:SetText(L("pb_part_add"))
	UI.StyleButton(addBtn)
	addBtn.DoClick = function()
		local ent = PB.Selected()
		if not IsValid(ent) then
			PB.Notify(PB.L("pb_edit_no_sel"), 1)
			return
		end
		if not isfunction(PB.OpenAddDialog) then return end
		PB.OpenAddDialog(ent, PB.state.part)
	end

	local delBtn = vgui.Create("DButton", partBar)
	delBtn:Dock(LEFT)
	delBtn:DockMargin(4, 0, 0, 0)
	delBtn:SetWide(S(88))
	delBtn:SetText(L("pb_part_del"))
	UI.StyleButton(delBtn)
	delBtn.DoClick = function()
		local ent = PB.Selected()
		if not IsValid(ent) then
			PB.Notify(PB.L("pb_edit_no_sel"), 1)
			return
		end
		local part = PB.state.part
		if not istable(part) then
			PB.Notify(PB.L("pb_edit_sel_part"), 1)
			return
		end
		if not isfunction(PB.OpenDeleteDialog) then return end
		PB.OpenDeleteDialog(ent, part)
	end

	-- Phase 5: capture the object's live unsaved PAC3 parts into a saved outfit item, so the
	-- parts built directly with PAC3 become editable/deletable/proxy-able here (PB.CaptureWorn)
	local capBtn = vgui.Create("DButton", partBar)
	capBtn:Dock(LEFT)
	capBtn:DockMargin(4, 0, 0, 0)
	capBtn:SetWide(S(84))
	capBtn:SetText(L("pb_part_capture"))
	UI.StyleButton(capBtn)
	capBtn.DoClick = function()
		local ent = PB.Selected()
		if not IsValid(ent) then
			PB.Notify(PB.L("pb_edit_no_sel"), 1)
			return
		end
		if not isfunction(PB.CaptureWorn) then return end
		local ok, name, count = PB.CaptureWorn(ent)
		if ok then
			if (tonumber(count) or 0) > 0 then
				PB.Notify(PB.L("pb_capture_ok", count, tostring(name or "")), 2)
			else
				PB.Notify(tostring(name or PB.L("pb_capture_none")), 0)
			end
		else
			PB.Notify(tostring(name or PB.L("pb_capture_none")), 1)
		end
	end

	-----------------------------------------------------------------
	-- The tree itself
	-----------------------------------------------------------------
	local treeHost = vgui.Create("DPanel", page)
	treeHost:Dock(FILL)
	treeHost.Paint = function(_, w, h)
		surface.SetDrawColor(COL.TREE_BG)
		surface.DrawRect(0, 0, w, h)
	end
	local tree = UI.StyleTree(vgui.Create("DTree", treeHost))
	tree:Dock(FILL)
	PB.state.tree = tree   -- read by gmfm_pacbridge_nodes (UI-side diagnostics)

	local function selectPart(part)
		PB.state.part = part
		if istable(part) then
			detail:SetText(string.format(L("pb_detail"), PB.PartName(part), tostring(part.ClassName or "?"), PB.PartUID(part)))
		else
			detail:SetText(L("pb_no_part_selected"))
		end
		-- rebuild the proxy bar for the new selection
		local ok, err = pcall(PB.BuildTrackPanel, trackHost, part)
		if not ok then PB.Log("proxy bar: " .. tostring(err)) end
	end

	PB.BuildTrackPanel(trackHost, nil)

	local function addNode(parentNode, part, depth, seen)
		if depth > PB.MAX_DEPTH or seen[part] then return end
		seen[part] = true
		local kids = PB.Children(part)
		local node = parentNode:AddNode(PB.PartName(part), PB.PartIcon(part))
		-- AddNode returns a VGUI panel (userdata), NOT a Lua table — istable() is false for it,
		-- which used to abort here and silently drop every child. IsValid is the right probe.
		if not IsValid(node) then return end
		node.Part = part

		-- GMFM's DTree, like every GMod DTree, expands a node only on double-click or on the
		-- small arrow (vgui/dtree_node.lua, InternalDoClick: a single click does nothing unless
		-- the node's own DoClick returns true). A single click is what users try first, so the
		-- click both selects and toggles the node, and true tells DTree the click was handled.
		-- The 0.3 s window swallows the second click of a double-click, so a fast double-click
		-- toggles once instead of flickering twice.
		node.DoClick = function(nodeSelf)
			selectPart(part)
			if #kids > 0 then
				local now = SysTime()
				if now - (nodeSelf.PBLastToggle or 0) > 0.3 then
					nodeSelf.PBLastToggle = now
					local ok, expanded = pcall(nodeSelf.GetExpanded, nodeSelf)
					if ok then pcall(nodeSelf.SetExpanded, nodeSelf, not expanded) end
				end
			end
			return true
		end

		for _, child in ipairs(kids) do addNode(node, child, depth + 1, seen) end
		-- Every level starts expanded (no animation), so an outfit is fully visible right away.
		if #kids > 0 then pcall(node.SetExpanded, node, true, true) end
	end

	-- Returns true when the tree was actually (re)built, false when this page's tree is gone.
	local function rebuild()
		if not IsValid(tree) then return false end
		-- keep the selected part across re-attaches (add/delete/property edits): outfits are
		-- re-created with new part tables but stable UniqueIDs, so the selection can follow the UID
		local prevPart = PB.state.part
		local prevUID = istable(prevPart) and prevPart.UniqueID
		tree:Clear()
		selectPart(nil)

		local ent = PB.Selected()
		PB.state.ent = ent
		if not IsValid(ent) then
			entLabel:SetText(string.format(L("pb_parts_of"), "—"))
			hint:SetText(L("pb_no_sel"))
			return true
		end

		entLabel:SetText(string.format(L("pb_parts_of"), PB.Display(ent)))

		local roots = PB.Roots(ent)
		if not PB.PACReady() then
			hint:SetText(L("pb_no_pac"))
		elseif #roots == 0 then
			hint:SetText(L("pb_no_parts"))
		else
			hint:SetText(L("pb_hint"))
		end

		local seen = {}
		for _, part in ipairs(roots) do addNode(tree, part, 0, seen) end

		if isstring(prevUID) then
			local still = PB.FindPart(ent, prevUID)
			if istable(still) then selectPart(still) end
		end
		return true
	end

	-- This newest page becomes the only view the ticker drives. The tree and its rebuild are
	-- published together, so they can never disagree; sig = nil forces a first build even when
	-- the signature happens to match the one left by a page of an older load.
	PB.state.view = { tree = tree, apply = rebuild, page = page }
	PB.state.tree = tree
	PB.state.sig  = nil
	PB.state.last = nil
end

---------------------------------------------------------------------
-- Refresh driver
--
-- A hidden panel gets no Think in GMod (a note GMFM itself makes in cl_ui_ase.lua), so a page
-- cannot rely on its own Think: while another tab is active the tree would never notice that
-- the outfit changed, and switching back would show a stale tree. A plain timer runs regardless
-- of visibility and rebuilds the view published by the latest built page.
---------------------------------------------------------------------
local lastErr = 0
local nextTick = 0

local function doTick(force)
	local now = RealTime()
	if not force and now < nextTick then return false end
	nextTick = now + 0.25
	if not PB.Ready() then return false end

	local view = PB.state.view
	if not (istable(view) and IsValid(view.tree) and IsValid(view.page) and isfunction(view.apply)) then
		return false
	end
	if PB.state.tree ~= view.tree then       -- another page was built: its tree has no nodes yet
		PB.state.tree = view.tree
		PB.state.sig  = nil
	end

	local sig = signature(PB.Selected())
	if not force and sig == PB.state.sig and not PB.dirty then return false end

	local ok, did = pcall(view.apply)
	PB.dirty = false
	PB.state.last = { ok = ok, did = ok and did == true, err = (not ok) and tostring(did) or nil, at = now }
	if ok and did == true then
		PB.state.sig = sig
		return true
	end
	if not ok and now - lastErr > 5 then
		lastErr = now
		PB.Log("tree rebuild: " .. tostring(did))
	end
	return false
end

function PB.Tick() doTick(false) end

-- Synchronous rebuild, used by the console commands so what they print is what the page has
-- right now rather than whatever the 0.25 s timer last produced.
function PB.ForceRefresh() return doTick(true) end

timer.Create("GMFMPB.Tick", 0.25, 0, PB.Tick)
