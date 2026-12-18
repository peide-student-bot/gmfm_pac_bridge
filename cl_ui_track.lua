--[[
GM:FM PAC3 Bridge — proxy bar of the selected part (bottom of the PAC page).

Shows the selected part and the "Edit on timeline" button, which creates / removes the hidden
proxy entity edited on GMFM's native tracks (cl_proxy.lua). The early Phase 2 slider list that
used to live here (three position/angle sliders, scale, every flex of the model) was superseded
by proxy entities: its squeezed DNumSlider rows overlapped into unreadable text, and native
timeline editing is what the proxy is for.
]]
GMFMPB = GMFMPB or {}
local PB = GMFMPB

function PB.BuildTrackPanel(host, part)
	for _, c in ipairs(host:GetChildren()) do c:Remove() end
	local UI = SPeditor.UI
	local COL = UI.PAL

	if not istable(part) then
		UI.Label(host, SPeditor.L("pb_track_none"), COL.DIM)
		return
	end

	local uid = part.UniqueID

	local row = vgui.Create("DPanel", host)
	row:Dock(TOP)
	row:DockMargin(UI.S(4), UI.S(2), UI.S(4), 0)
	row:SetTall(UI.S(24))
	row.Paint = function() end

	local proxyBtn = vgui.Create("DButton", row)
	proxyBtn:Dock(RIGHT)
	proxyBtn:SetWide(UI.S(112))
	local function refreshProxy()
		proxyBtn:SetText(SPeditor.L(PB.proxies[uid] and "pb_proxy_remove" or "pb_proxy_add"))
	end
	proxyBtn.DoClick = function()
		if PB.proxies[uid] then
			PB.ProxyRemove(uid)
		else
			PB.ProxyCreate(part)
		end
		refreshProxy()
	end
	UI.StyleButton(proxyBtn)
	refreshProxy()

	-- Phase 5: open the generic property editor for the selected part (cl_ui_outfit.lua)
	local propBtn = vgui.Create("DButton", row)
	propBtn:Dock(RIGHT)
	propBtn:DockMargin(0, 0, UI.S(4), 0)
	propBtn:SetWide(UI.S(64))
	propBtn:SetText(SPeditor.L("pb_part_props"))
	UI.StyleButton(propBtn)
	propBtn.DoClick = function()
		if not isfunction(PB.OpenPropertyDialog) then return end
		local owner = PB.Selected()
		if not IsValid(owner) then
			PB.Notify(PB.L("pb_edit_no_sel"), 1)
			return
		end
		PB.OpenPropertyDialog(owner, part)
	end

	local name = vgui.Create("DLabel", row)
	name:Dock(FILL)
	name:SetFont("SPeditor.Small")
	name:SetTextColor(COL.TEXT)
	name:SetText(PB.PartName(part))
end
