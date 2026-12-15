--[[
GM:FM PAC3 Bridge — client entry point (Phase 1: the PAC3 part tree in the editor's left panel).

How it plugs in without changing GMFM:
  * GMFM extensions register a component at runtime — SPeditor.Component(id) then COMP:AddPage
    (sh_component.lua). That is exactly what GMFM's own timeline component does; the editor
    builds the page into its left window on UI.Open (cl_ui_main.lua line 1015) and wraps the
    build in pcall, so a broken page shows an error inside the page only.
  * GMFM may load before or after this addon (addon mount order), so the component is
    registered from a timer that waits for SPeditor.Component to exist.
  * If the editor is already open when the page is registered, the loop in UI.Open has already
    run — the sheet is then added to the open left window the same way that loop does it.

Test and risks are listed in the delivery message; console: gmfm_pacbridge_selftest.
]]
if not CLIENT then return end

include("gmfm_pac_bridge/sh_bridge.lua")
include("gmfm_pac_bridge/sh_lang.lua")
include("gmfm_pac_bridge/cl_track.lua")
include("gmfm_pac_bridge/cl_outfit.lua")
include("gmfm_pac_bridge/cl_proxy.lua")
include("gmfm_pac_bridge/cl_ui_track.lua")
include("gmfm_pac_bridge/cl_ui_outfit.lua")
include("gmfm_pac_bridge/cl_ui_tree.lua")
include("gmfm_pac_bridge/cl_selftest.lua")

local PB = GMFMPB

-- per-load flag (not fields on PB): lua_refresh re-runs this file and must be able to register
-- the page again, while the timer below must not run Init twice per load
local inited = false

function PB.Init()
	if inited or not PB.Ready() then return end
	inited = true
	PB.inited = true

	local COMP = SPeditor.Component(PB.COMP_ID)
	COMP.name = "GMFM PAC Bridge"
	PB.AddLang(COMP)

	local pg = COMP:AddPage({
		id       = PB.PAGE_ID,
		titleKey = "pb_page",
		icon     = "icon16/user_suit.png",
		window   = "left",     -- a tab of the left window, next to the Animation Set Editor
		build    = function(page, host) PB.BuildTreePage(page, host) end,
	})

	-- the editor selection changed: rebuild the tree on the page's next think
	COMP:Hook("SPeditor_Selected", function() PB.dirty = true end, "sel")

	-- the editor was open before the component registered: its UI.Open loop has passed, so the
	-- sheet is added to the open left window here (UI.builtW is set at the end of UI.Open).
	-- A page built by a previous Lua load (lua_refresh with the editor open) still has the old
	-- code in its closures — drop it first, then build the page from the current files.
	local UIM = SPeditor.UI
	if istable(UIM) and UIM.builtW and IsValid(UIM.LeftPanel) then
		local left = UIM.LeftPanel
		if isfunction(left.DetachPage) then
			for _ = 1, 8 do
				local old = left:DetachPage(PB.PAGE_ID)
				if not istable(old) then break end
				if IsValid(old.panel) then old.panel:Remove() end
			end
		end
		local ok, err = pcall(UIM.BuildCompPage, pg, left)
		if not ok then PB.Log("adding the page to the open editor: ", tostring(err)) end
	end

	PB.Log("loaded — component '", PB.COMP_ID, "', page '", PB.PAGE_ID, "'")
end

local function tryInit()
	if PB.inited then
		timer.Remove("GMFMPB.Wait")
		return
	end
	if not PB.Ready() then return end
	timer.Remove("GMFMPB.Wait")
	PB.Init()
end

timer.Create("GMFMPB.Wait", 1, 0, tryInit)
tryInit()
