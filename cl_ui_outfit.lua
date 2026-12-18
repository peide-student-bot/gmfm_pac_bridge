--[[
GM:FM PAC3 Bridge — dialogs for adding and removing PAC3 parts (Phase 4).

The "PAC 部件" page has two buttons above the tree:
  * Add part — pick a type (model2 / group / bone3), a name, a model and a bone, and where the
    new part goes: as a child of the selected part, at the top level of any outfit the object
    wears, or in a brand-new outfit item;
  * Delete part — remove the selected part (and its children) from the outfit it belongs to.

The dialogs only collect the input; the edit itself is done by cl_outfit.lua (PB.AddPart /
PB.DeletePart), which decodes the outfit, mutates it, re-encodes it and hands it to the server
(sv_outfit.lua). That server side stores it exactly like GMFM's own PAC3 window does, so the
result is an ordinary GMFM/PAC3 outfit — PAC3's own editor opens it too.

Every control is defensive: a missing GMFM helper hides a row rather than erroring the page.
]]
GMFMPB = GMFMPB or {}
local PB = GMFMPB

-- Common models offered for a new model2 part (the same handful GMFM's PAC3 window suggests);
-- only the ones the game actually has are listed.
local PRESETS = {
	"models/props_junk/TrafficCone001a.mdl",
	"models/props_junk/watermelon01.mdl",
	"models/props_c17/metalPot001a.mdl",
	"models/props_junk/MetalBucket01a.mdl",
	"models/props_interiors/pot02a.mdl",
	"models/props_junk/garbage_takeoutcarton001a.mdl",
	"models/player/items/humans/top_hat.mdl",
	"models/player/items/all_class/all_class_oculus_heavy.mdl",
}

local function maxOutfits()
	local S = rawget(_G, "SPeditor")
	local Sv = istable(S) and S.Server
	if istable(Sv) and isnumber(Sv.PAC_MAX_OUTFITS) then return Sv.PAC_MAX_OUTFITS end
	return 8
end

-- Bone names PAC3 knows for the object's model ("head", "spine 4", …), the head first.
-- Falls back to "head" when PAC3 or the model gives nothing.
local function boneNames(ent)
	local out = {}
	local p = rawget(_G, "pac")
	if IsValid(ent) and istable(p) and isfunction(p.GetModelBones) then
		local ok, bones = pcall(p.GetModelBones, ent)
		if ok and istable(bones) then
			for name, b in pairs(bones) do
				if isstring(name) and istable(b) and not b.is_special and not b.is_attachment
					and not string.find(name, "invalid", 1, true) then
					out[#out + 1] = name
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if (a == "head") ~= (b == "head") then return a == "head" end
		return a < b
	end)
	if #out == 0 then out[1] = "head" end
	return out
end

local function makeFrame(title, w, h)
	local UI = SPeditor.UI
	local COL = UI.PAL
	if IsValid(PB.dialog) then PB.dialog:Remove() end
	local f = UI.Skin(vgui.Create("DFrame"))
	f:SetTitle(title)
	f:SetSize(UI.S(w), UI.S(h))
	f:Center()
	f:MakePopup()
	f:SetKeyboardInputEnabled(false)
	f.Paint = function(s, ww, hh)
		surface.SetDrawColor(COL.BG)
		surface.DrawRect(0, 0, ww, hh)
		surface.SetDrawColor(COL.HEADER)
		surface.DrawRect(0, 0, ww, 24)
		surface.SetDrawColor(COL.BORDER)
		surface.DrawOutlinedRect(0, 0, ww, hh, 1)
	end
	f.OnRemove = function()
		if PB.dialog == f then PB.dialog = nil end
	end
	PB.dialog = f
	return f
end

-- One labelled row. Returns the row panel; the caller docks its control into it.
local function makeRow(parent, text, tall)
	local UI = SPeditor.UI
	local COL = UI.PAL
	local r = vgui.Create("DPanel", parent)
	r:Dock(TOP)
	r:DockMargin(UI.S(8), UI.S(3), UI.S(8), 0)
	r:SetTall(UI.S(tall or 22))
	r.Paint = function() end
	if text then
		local l = vgui.Create("DLabel", r)
		l:Dock(LEFT)
		l:SetWide(UI.S(108))
		l:SetFont("SPeditor.Small")
		l:SetTextColor(COL.TEXT)
		l:SetText(text)
	end
	return r
end

local function setRowShown(row, shown, tall)
	row:SetVisible(shown and true or false)
	row:SetTall(shown and SPeditor.UI.S(tall or 22) or 0)
end

-- Footer with Cancel (right, last) and an action button next to it. Returns the action button.
local function makeFooter(f, actionText, onAction, hot)
	local UI = SPeditor.UI
	local foot = vgui.Create("DPanel", f)
	foot:Dock(BOTTOM)
	foot:SetTall(UI.S(34))
	foot.Paint = function() end
	local ok = vgui.Create("DButton", foot)
	ok:Dock(RIGHT)
	ok:DockMargin(UI.S(4), UI.S(5), UI.S(8), UI.S(5))
	ok:SetWide(UI.S(96))
	ok:SetText(actionText)
	UI.StyleButton(ok, hot)
	ok.DoClick = onAction
	local cancel = vgui.Create("DButton", foot)
	cancel:Dock(RIGHT)
	cancel:DockMargin(UI.S(4), UI.S(5), 0, UI.S(5))
	cancel:SetWide(UI.S(90))
	cancel:SetText(PB.L("pb_cancel"))
	UI.StyleButton(cancel)
	cancel.DoClick = function() if IsValid(f) then f:Remove() end end
	return ok
end

-- Phase 5: part classes offered by the add dialog. With PAC3 loaded this is every class in
-- pac.registered_parts (common ones first, legacy classes after), labelled with our own zh/en
-- names for the common classes and PAC3's FriendlyName for the rest.
local KIND_ORDER = { "model2", "group", "bone3", "flex", "faceposer", "animation", "light2",
	"sprite", "text", "effect", "particles", "sound", "trail", "halo", "beam", "decal" }

local function kindLabel(cls)
	local key = "pb_kind_" .. cls
	local txt = PB.L(key)
	if txt ~= key then return txt end
	local META = PB.PartMeta(cls)
	if istable(META) then
		local friendly = isstring(META.FriendlyName) and META.FriendlyName or cls
		return string.format("%s (%s)", friendly, cls)
	end
	return cls
end

local function partKinds()
	local p = rawget(_G, "pac")
	local reg = istable(p) and istable(p.registered_parts) and p.registered_parts or nil
	if not reg then
		-- no PAC3 registry: only the three hand-built classes can be offered
		return {
			{ "model2", PB.L("pb_kind_model2") },
			{ "group",  PB.L("pb_kind_group") },
			{ "bone3",  PB.L("pb_kind_bone3") },
		}
	end
	local function usable(cls)
		return isstring(cls) and not string.StartWith(cls, "base") and istable(reg[cls])
	end
	local list, seen = {}, {}
	for _, cls in ipairs(KIND_ORDER) do
		if usable(cls) then
			seen[cls] = true
			list[#list + 1] = { cls, kindLabel(cls) }
		end
	end
	local rest = {}
	for cls in pairs(reg) do
		if not seen[cls] and usable(cls) then rest[#rest + 1] = cls end
	end
	table.sort(rest)
	for _, cls in ipairs(rest) do list[#list + 1] = { cls, kindLabel(cls) } end
	return list
end

-- Flex names of the object's model (for the flex part row), sorted.
local function flexNames(ent)
	local out = {}
	local p = rawget(_G, "pac")
	if IsValid(ent) and istable(p) and isfunction(p.GetAllFlexes) then
		local ok, flexes = pcall(p.GetAllFlexes, ent)
		if ok and istable(flexes) then
			for _, f in pairs(flexes) do
				if istable(f) and isstring(f.name) and f.name ~= "" then out[#out + 1] = f.name end
			end
		end
	end
	table.sort(out)
	return out
end

---------------------------------------------------------------------
-- Add part
---------------------------------------------------------------------
function PB.OpenAddDialog(ent, selPart, ensured)
	if not IsValid(ent) then
		PB.Notify(PB.L("pb_edit_no_sel"), 1)
		return
	end
	if not PB.LuaData() then
		PB.Notify(PB.L("pb_edit_no_pac"), 1)
		return
	end
	-- Phase 6: a selected part still in PAC3's editor pool (not saved yet) is captured into an
	-- outfit first, so it can be offered as the parent; the dialog then reopens with it
	if not ensured and istable(selPart) and isstring(selPart.UniqueID)
		and not PB.LocatePart(ent, selPart) and PB.FindPart(ent, selPart.UniqueID) then
		PB.EnsureSaved(ent, selPart,
			function(info2, live)
				if IsValid(ent) then pcall(PB.OpenAddDialog, ent, live or selPart, true) end
			end,
			function()
				if IsValid(ent) then pcall(PB.OpenAddDialog, ent, nil, true) end
			end)
		return
	end

	local UI  = SPeditor.UI
	local items = PB.PACItems(ent)
	-- the selected part is usable as a parent only when it belongs to a saved outfit
	-- (a PAC3 preview part has no file UID to attach to)
	local selInfo
	if istable(selPart) then
		local info = PB.LocatePart(ent, selPart)
		if info then selInfo = info end
	end

	local f = makeFrame(PB.L("pb_add_title"), 440, 360)

	local cfg = {
		className = "model2",
		name = "",
		model = "",
		bone = "head",
		flex = "",
	}
	local chosen = nil
	local updateNewRow = function() end

	local okBtn = makeFooter(f, PB.L("pb_ok"), function()
		if not IsValid(ent) then f:Remove() return end
		if not istable(chosen) then
			PB.Notify(PB.L("pb_edit_stale"), 1)
			return
		end
		local out = {
			className = cfg.className,
			name = string.Trim(cfg.name or ""),
			model = string.Trim(cfg.model or ""),
			bone = string.Trim(cfg.bone or ""),
			flex = string.Trim(cfg.flex or ""),
		}
		local target = {}
		for k, v in pairs(chosen) do target[k] = v end
		if target.kind == "new" then
			target.outfitName = string.Trim(target.outfitName or "")
			if target.outfitName == "" then target.outfitName = "gmfm_outfit" end
		end
		local ok, extra = PB.AddPart(ent, target, out)
		if ok then
			local shown = out.name ~= "" and out.name or out.className
			if isstring(extra) and extra ~= "" then
				PB.Notify(PB.L("pb_merged_ok", shown, extra), 2)
			else
				PB.Notify(PB.L("pb_add_ok", shown), 2)
			end
			f:Remove()
		else
			PB.Notify(tostring(extra or PB.L("pb_edit_bad_kind")), 1)
		end
	end, true)

	local body = vgui.Create("DPanel", f)
	body:Dock(FILL)
	body:DockMargin(0, UI.S(4), 0, 0)
	body.Paint = function() end

	-- Type (every class PAC3 registers, common ones first)
	local kindRow = makeRow(body, PB.L("pb_kind"))
	local kindBox = UI.StyleCombo(vgui.Create("DComboBox", kindRow))
	kindBox:Dock(FILL)
	local kinds = partKinds()
	if #kinds > 0 then cfg.className = kinds[1][1] end
	for _, k in ipairs(kinds) do kindBox:AddChoice(k[2], k[1], k[1] == cfg.className) end
	if #kinds > 0 then kindBox:SetValue(kinds[1][2]) end

	-- Name
	local nameRow = makeRow(body, PB.L("pb_name"))
	local nameEntry = vgui.Create("DTextEntry", nameRow)
	nameEntry:Dock(FILL)
	nameEntry:SetPlaceholderText(PB.L("pb_name_ph"))
	nameEntry.OnValueChange = function(s, v) cfg.name = tostring(v or "") end

	-- Model (combo of scene props / presets + a path entry below it)
	local modelRow = makeRow(body, PB.L("pb_model"))
	local modelBox = UI.StyleCombo(vgui.Create("DComboBox", modelRow))
	modelBox:Dock(FILL)
	local pathRow = makeRow(body, "")
	local modelEntry = vgui.Create("DTextEntry", pathRow)
	modelEntry:Dock(FILL)
	modelEntry:SetPlaceholderText("models/.../model.mdl")
	modelEntry.OnValueChange = function(s, v)
		cfg.model = string.Trim(tostring(v or ""))
	end

	local seenModels = {}
	local function addModel(text, m)
		if isstring(m) and m ~= "" and not seenModels[m] then
			seenModels[m] = true
			modelBox:AddChoice(text, m)
			if cfg.model == "" then
				cfg.model = m
				modelBox:SetValue(text)
				modelEntry:SetValue(m)
			end
		end
	end
	local C = SPeditor.Client
	if istable(C) and isfunction(C.BuildEntityList) then
		for _, obj in ipairs(C.BuildEntityList()) do
			if IsValid(obj.ent) and obj.ent ~= ent and obj.kind == "prop" then
				local m = obj.ent:GetModel()
				addModel((obj.name or m) .. "  (scene)", m)
			end
		end
	end
	for _, m in ipairs(PRESETS) do
		if file.Exists(m, "GAME") then addModel(string.GetFileFromFilename(m), m) end
	end
	modelBox.OnSelect = function(_, _, _, m)
		if not isstring(m) then return end
		cfg.model = m
		modelEntry:SetValue(m)
	end

	-- Bone (the object's skeleton; model2 wears on a bone of the object, bone3 moves one)
	local boneRow = makeRow(body, PB.L("pb_bone"))
	local boneBox = UI.StyleCombo(vgui.Create("DComboBox", boneRow))
	boneBox:Dock(FILL)
	local bones = boneNames(ent)
	if table.HasValue(bones, "head") then cfg.bone = "head" else cfg.bone = bones[1] or "head" end
	for _, n in ipairs(bones) do boneBox:AddChoice(n, n, n == cfg.bone) end
	boneBox:SetValue(cfg.bone)
	boneBox.OnSelect = function(_, _, _, n)
		if isstring(n) and n ~= "" then cfg.bone = n end
	end

	-- Face flex (only for the flex part; the model's own flex list)
	local flexRow = makeRow(body, PB.L("pb_flex"))
	local flexBox = UI.StyleCombo(vgui.Create("DComboBox", flexRow))
	flexBox:Dock(FILL)
	local flexes = flexNames(ent)
	flexBox:AddChoice(PB.L("pb_flex_none"), "", not flexes[1])
	for _, n in ipairs(flexes) do flexBox:AddChoice(n, n) end
	flexBox:SetValue(PB.L("pb_flex_none"))
	flexBox.OnSelect = function(_, _, _, n)
		cfg.flex = isstring(n) and n or ""
	end

	-- Where the part goes
	local targetRow = makeRow(body, PB.L("pb_add_to"))
	local targetBox = UI.StyleCombo(vgui.Create("DComboBox", targetRow))
	targetBox:Dock(FILL)
	local targets = {}
	local firstTargetText
	local function addTarget(text, data)
		targets[#targets + 1] = data
		if not firstTargetText then firstTargetText = text end
		targetBox:AddChoice(text, #targets)
	end
	if selInfo then
		addTarget(PB.L("pb_add_to_child", PB.PartName(selPart)),
			{ kind = "child", item = selInfo.item, itemName = selInfo.name, origUID = selInfo.uid })
	end
	for i, it in ipairs(items) do
		addTarget(PB.L("pb_add_to_top", tostring(it.name or ("outfit " .. i))),
			{ kind = "top", item = i, itemName = it.name })
	end
	if #items < maxOutfits() then
		addTarget(PB.L("pb_add_to_new"), { kind = "new" })
	elseif #items > 0 then
		-- outfit-item limit reached: "new" still works but merges into the smallest existing item
		addTarget(PB.L("pb_add_to_merge"), { kind = "new", merge = true })
	end
	chosen = targets[1]
	if firstTargetText then targetBox:SetValue(firstTargetText) end
	targetBox.OnSelect = function(_, _, _, idx)
		chosen = targets[idx]
		updateNewRow()
	end

	-- New outfit name (only shown when the target is a new outfit)
	local newRow = makeRow(body, PB.L("pb_outfit_name"))
	local newEntry = vgui.Create("DTextEntry", newRow)
	newEntry:Dock(FILL)
	newEntry:SetValue("gmfm_outfit")
	newEntry.OnValueChange = function(s, v)
		if istable(chosen) and chosen.kind == "new" then
			chosen.outfitName = tostring(v or "")
		end
	end
	updateNewRow = function()
		local show = istable(chosen) and chosen.kind == "new" and not chosen.merge
		setRowShown(newRow, show)
		if show and not chosen.outfitName then chosen.outfitName = string.Trim(newEntry:GetValue()) end
	end

	-- Show only the rows that apply to the chosen type
	local function updateKind()
		local k = cfg.className
		setRowShown(modelRow, k == "model2")
		setRowShown(pathRow, k == "model2")
		setRowShown(boneRow, k == "model2" or k == "bone3")
		setRowShown(flexRow, k == "flex")
		body:InvalidateLayout()
	end
	kindBox.OnSelect = function(_, _, _, k)
		if not isstring(k) or k == "" then return end
		cfg.className = k
		updateKind()
	end
	updateKind()
	updateNewRow()

	local hint = vgui.Create("DLabel", body)
	hint:Dock(TOP)
	hint:DockMargin(UI.S(8), UI.S(10), UI.S(8), 0)
	hint:SetWrap(true)
	hint:SetAutoStretchVertical(true)
	hint:SetFont("SPeditor.Small")
	hint:SetTextColor(SPeditor.UI.PAL.DIM)
	hint:SetText(PB.L("pb_add_hint"))
end

---------------------------------------------------------------------
-- Phase 5 + Phase 7: generic part property editor
--
-- Lists the editable properties of the selected saved-outfit part from PAC3's own registry
-- metadata (PB.PartProps: StorableVars + builder PropData), builds a control per value type
-- (bool / number / string / enum / Vector / Angle / Color) and writes changes back through
-- PB.SetPartProps.
-- Phase 7: numeric properties (and Vector / Angle / Color components) are sliders dragged with
-- the mouse. Every slider move is applied directly to the live PAC3 part (part:SetProperty, the
-- same call PAC3's own editor makes) so the model changes on screen immediately; the outfit is
-- re-encoded and sent to the server 0.3 s after the last change, like before.
---------------------------------------------------------------------
local function iscolor(v)
	local f = rawget(_G, "IsColor")
	if isfunction(f) then
		local ok, res = pcall(f, v)
		if ok then return res and true or false end
	end
	return type(v) == "Color"
end

-- Live preview: write one property straight onto the attached PAC3 part (the same path PAC3's
-- own editor takes through pace.OnVariableChanged -> part:SetProperty). PAC3's render hooks read
-- the fields every frame, so the change shows at once without a server round-trip or remount.
local function setLiveProp(part, key, value)
	if not istable(part) then return false end
	if isfunction(part.SetProperty) then
		local ok = pcall(part.SetProperty, part, key, value)
		if ok then return true end
	end
	local setter = part["Set" .. tostring(key)]
	if isfunction(setter) then
		local ok = pcall(setter, part, value)
		if ok then return true end
	end
	return pcall(function() part[key] = value end)
end

-- Slider range and decimals for one numeric component: PAC3's own metadata first
-- (editor_clamp / editor_round), otherwise from the common property names; the current value is
-- always inside the range so SetValue never clamps it away.
local function sliderSpec(key, cur, udata, isColor)
	cur = tonumber(cur) or 0
	if isColor then return 0, 255, 0 end
	local minv, maxv, dec
	local clamp = istable(udata) and udata.editor_clamp or nil
	if istable(clamp) and isnumber(clamp[1]) and isnumber(clamp[2]) and clamp[2] > clamp[1] then
		minv, maxv = clamp[1], clamp[2]
		local span = maxv - minv
		if span <= 2 then dec = 3 elseif span <= 20 then dec = 2 else dec = 1 end
	end
	if not minv then
		local k = string.lower(tostring(key or ""))
		local function has(s) return string.find(k, s, 1, true) ~= nil end
		if k == "position" or k == "positionoffset" then minv, maxv, dec = -100, 100, 2
		elseif k == "angles" or k == "angleoffset" then minv, maxv, dec = -180, 180, 1
		elseif k == "size" then
			local span = math.max(5, math.abs(cur) * 2)
			if cur >= 0 then minv, maxv = 0, span else minv, maxv = -span, span end
			dec = span >= 50 and 1 or (span >= 5 and 2 or 3)
		elseif k == "weight" then minv, maxv, dec = 0, 1, 3
		elseif has("alpha") or has("opacity") then minv, maxv, dec = 0, 1, 3
		elseif has("angle") or has("rotation") then minv, maxv, dec = -180, 180, 1
		elseif has("position") or has("offset") then minv, maxv, dec = -100, 100, 2
		elseif has("color") then minv, maxv, dec = 0, math.max(1, cur), 3
		elseif has("size") then minv, maxv, dec = 0, math.max(10, cur), 2
		elseif has("scale") then minv, maxv, dec = -5, 5, 3
		else
			local span = math.max(1, math.abs(cur))
			minv, maxv = cur - span, cur + span
			dec = span <= 5 and 3 or (span <= 50 and 2 or 1)
		end
	end
	if istable(udata) and udata.editor_round then dec = 0 end
	if cur < minv then minv = cur end
	if cur > maxv then maxv = cur end
	if maxv <= minv then maxv = minv + 1 end
	return minv, maxv, dec
end

-- PAC3 editor-side value limiting (editor_clamp / editor_round / editor_onchange)
local function limitPropValue(udata, value, part)
	value = tonumber(value) or 0
	if istable(udata) then
		local clamp = udata.editor_clamp
		if istable(clamp) and isnumber(clamp[1]) and isnumber(clamp[2]) then
			value = math.Clamp(value, clamp[1], clamp[2])
		end
		if udata.editor_round then value = math.Round(value) end
		if isfunction(udata.editor_onchange) then
			local ok, res = pcall(udata.editor_onchange, part, value)
			if ok and isnumber(res) then value = res end
		end
	end
	return value
end

local function buildPropertyDialog(ent, part, info, livePart)
	local UI  = SPeditor.UI
	local COL = UI.PAL
	local cls = tostring(info.node.self.ClassName
		or (istable(livePart) and livePart.ClassName) or part.ClassName or "")
	local waitUID = part.UniqueID          -- runtime UID, stable across re-attach
	local props = PB.PartProps(cls)

	local f = makeFrame(PB.L("pb_props_title"), 470, 430)
	makeFooter(f, PB.L("pb_ok"), function() if IsValid(f) then f:Remove() end end, true)

	local body = vgui.Create("DPanel", f)
	body:Dock(FILL)
	body:DockMargin(0, UI.S(4), 0, 0)
	body.Paint = function() end

	local head = vgui.Create("DLabel", body)
	head:Dock(TOP)
	head:DockMargin(UI.S(8), UI.S(2), UI.S(8), UI.S(2))
	head:SetFont("SPeditor.Small")
	head:SetTextColor(COL.ORANGE)
	head:SetText(string.format(PB.L("pb_detail"), PB.PartName(part), cls, PB.PartUID(part)))

	local note = vgui.Create("DLabel", body)
	note:Dock(TOP)
	note:DockMargin(UI.S(8), 0, UI.S(8), UI.S(4))
	note:SetWrap(true)
	note:SetAutoStretchVertical(true)
	note:SetFont("SPeditor.Small")
	note:SetTextColor(COL.DIM)
	note:SetText(PB.L("pb_props_note"))

	local scr = vgui.Create("DScrollPanel", body)
	scr:Dock(FILL)
	scr:DockMargin(0, 0, 0, UI.S(4))

	if #props == 0 then
		local empty = vgui.Create("DLabel", scr)
		empty:Dock(TOP)
		empty:DockMargin(UI.S(8), UI.S(6), UI.S(8), 0)
		empty:SetWrap(true)
		empty:SetAutoStretchVertical(true)
		empty:SetFont("SPeditor.Small")
		empty:SetTextColor(COL.DIM)
		empty:SetText(PB.L("pb_props_empty"))
		return
	end

	-- Live preview + debounced save:
	--   * each control change is written straight onto the attached PAC3 part (setLiveProp), so the
	--     model changes on screen while the mouse is dragged, like PAC3's own editor;
	--   * the outfit item is re-encoded and sent to the server 0.3 s after the last change.
	-- flush sends every key changed in this dialog session, not just the last batch: the cached
	-- outfit the client decodes can briefly lag behind while an outfit re-attaches, and sending
	-- only the latest value could write an older value back for an earlier property.
	local pending = {}
	local changed = {}
	local live = (istable(livePart) and livePart) or PB.FindPart(ent, waitUID) or part

	local function partAlive(p)
		if not istable(p) then return false end
		if isfunction(p.IsValid) then
			local ok, v = pcall(p.IsValid, p)
			return ok and v ~= false
		end
		return false
	end

	-- the attached part object is replaced when the outfit re-attaches: resolve it again by UID
	local function currentLive()
		if partAlive(live) then return live end
		local p = PB.FindPart(ent, waitUID)
		if partAlive(p) then live = p end
		return partAlive(live) and live or nil
	end

	local function flush()
		if next(pending) == nil then return end
		local fields = {}
		for k, v in pairs(changed) do
			if k ~= "UniqueID" and k ~= "ClassName" then fields[k] = v end
		end
		pending = {}
		if not IsValid(ent) or next(fields) == nil then return end
		local ok, err = PB.SetPartProps(ent, waitUID, fields)
		if not ok then PB.Notify(tostring(err or PB.L("pb_edit_stale")), 1) end
	end

	-- previewString: enum strings may be previewed too; plain typed text (Model, custom text) is
	-- only saved, so a half-typed model path never spams SetModel
	local function queue(key, value, previewString)
		if previewString or type(value) ~= "string" then
			local p = currentLive()
			if p then setLiveProp(p, key, value) end
		end
		changed[key] = value
		pending[key] = value
		timer.Create("GMFMPB.PropFlush", 0.3, 1, flush)
	end

	local function enumChoices(udata)
		local tbl
		if isfunction(udata.enums) then
			if partAlive(live) then
				local ok, res = pcall(udata.enums, live)
				if ok and istable(res) then tbl = res end
			end
		elseif istable(udata.enums) then
			tbl = udata.enums
		end
		local list = {}
		if istable(tbl) then
			for k, v in pairs(tbl) do
				local label, value = k, v
				if not isstring(v) then value = k end
				if not isstring(k) then label = v end
				list[#list + 1] = { label = tostring(label), value = value }
			end
		end
		table.sort(list, function(a, b) return a.label < b.label end)
		return list
	end

	-- One drag slider (DNumSlider: drag the bar with the mouse, or type in its number box);
	-- OnValueChanged fires continuously while dragging. Uses GMFM's own styled slider when present.
	local function addSlider(parent, label, value, minv, maxv, dec, onchg)
		local function changed(val)
			local n = tonumber(val)
			if n ~= nil then onchg(n) end
		end
		if isfunction(UI.Slider) then
			local ok, s = pcall(UI.Slider, parent, label, minv, maxv, dec, tonumber(value) or 0, changed)
			if ok and IsValid(s) then return s end
		end
		local s = vgui.Create("DNumSlider", parent)
		s:Dock(TOP)
		s:DockMargin(UI.S(4), UI.S(1), UI.S(4), UI.S(1))
		s:SetTall(UI.S(22))
		s:SetText(label)
		s:SetMin(minv)
		s:SetMax(maxv)
		s:SetDecimals(dec)
		s:SetValue(tonumber(value) or 0)
		if IsValid(s.Label) then
			s.Label:SetTextColor(COL.TEXT)
			s.Label:SetFont("SPeditor.Small")
		end
		if IsValid(s.TextArea) then s.TextArea:SetTextColor(COL.TEXT) end
		s.OnValueChanged = function(_, v) changed(v) end
		return s
	end

	-- Vector / Angle / Color as one slider per component; a drag rebuilds the value and queues it
	local function addVectorSliders(parent, key, cur, fieldNames, ctor, udata, isColor)
		local vals = {}
		for i = 1, #fieldNames do
			vals[i] = tonumber(cur and cur[fieldNames[i]]) or 0
		end
		local function emit()
			local args = {}
			for i = 1, #fieldNames do args[i] = vals[i] end
			local ok, v = pcall(ctor, unpack(args))
			if ok then queue(key, v) end
		end
		for i = 1, #fieldNames do
			local f = fieldNames[i]
			local minv, maxv, dec = sliderSpec(key, vals[i], udata, isColor)
			addSlider(parent, key .. "." .. f, vals[i], minv, maxv, dec, function(n)
				local lim = limitPropValue(udata, n, currentLive() or part)
				if isColor then lim = math.Clamp(math.Round(lim), 0, 255) end
				vals[i] = lim
				emit()
			end)
		end
	end

	for _, pr in ipairs(props) do
		local key, cur = pr.key, info.node.self[pr.key]
		if cur == nil then cur = pr.default end
		local label = (istable(pr.udata) and isstring(pr.udata.editor_friendly)) and pr.udata.editor_friendly or key

		if type(cur) == "boolean" then
			local row = makeRow(scr, label, 24)
			local cb = vgui.Create("DCheckBox", row)
			cb:Dock(LEFT)
			cb:DockMargin(UI.S(2), 0, 0, 0)
			cb:SetValue(cur and true or false)
			cb.OnChange = function(_, val) queue(key, val and true or false) end
		elseif isstring(cur) or isnumber(cur) then
			local choices = enumChoices(pr.udata)
			if #choices > 0 then
				local row = makeRow(scr, label, 24)
				local box = UI.StyleCombo(vgui.Create("DComboBox", row))
				box:Dock(FILL)
				local selLabel
				for _, c in ipairs(choices) do
					local isSel = tostring(c.value) == tostring(cur)
					box:AddChoice(c.label, c.value, isSel)
					if isSel then selLabel = c.label end
				end
				box:SetValue(selLabel or tostring(cur))
				box.OnSelect = function(_, _, _, val)
					local out = val
					if isnumber(cur) then out = tonumber(val) or 0 end
					queue(key, out, true)
				end
			elseif isnumber(cur) then
				local minv, maxv, dec = sliderSpec(key, cur, pr.udata, false)
				addSlider(scr, label, cur, minv, maxv, dec, function(n)
					queue(key, limitPropValue(pr.udata, n, currentLive() or part))
				end)
			else
				local row = makeRow(scr, label, 24)
				local e = vgui.Create("DTextEntry", row)
				e:Dock(FILL)
				e:DockMargin(UI.S(2), 0, 0, 0)
				e:SetValue(cur)
				e.OnValueChange = function(_, v) queue(key, tostring(v or "")) end
			end
		elseif isvector(cur) then
			addVectorSliders(scr, key, cur, { "x", "y", "z" }, Vector, pr.udata, false)
		elseif isangle(cur) then
			addVectorSliders(scr, key, cur, { "p", "y", "r" }, Angle, pr.udata, false)
		elseif iscolor(cur) then
			addVectorSliders(scr, key, cur, { "r", "g", "b", "a" }, Color, pr.udata, true)
		else
			local row = makeRow(scr, label, 24)
			local ro = vgui.Create("DLabel", row)
			ro:Dock(FILL)
			ro:DockMargin(UI.S(4), 0, 0, 0)
			ro:SetFont("SPeditor.Small")
			ro:SetTextColor(COL.DIM)
			ro:SetText("(" .. type(cur) .. ")")
		end
	end
end

-- Phase 6: open the property editor; a PAC3-editor part is captured into a saved outfit first
function PB.OpenPropertyDialog(ent, part)
	if not IsValid(ent) then
		PB.Notify(PB.L("pb_edit_no_sel"), 1)
		return
	end
	if not istable(part) or not isstring(part.UniqueID) then
		PB.Notify(PB.L("pb_edit_sel_part"), 1)
		return
	end
	if not PB.LuaData() then
		PB.Notify(PB.L("pb_edit_no_pac"), 1)
		return
	end
	PB.EnsureSaved(ent, part,
		function(info, live) buildPropertyDialog(ent, live or part, info, live) end,
		function(msg) PB.Notify(tostring(msg or PB.L("pb_edit_preview_part")), 1) end)
end

---------------------------------------------------------------------
-- Delete part
---------------------------------------------------------------------
local function buildDeleteDialog(ent, part, info, livePart)
	local UI = SPeditor.UI
	local COL = UI.PAL
	local count = PB.CountSubtree(info.node)
	local f = makeFrame(PB.L("pb_del_title"), 440, 190)

	local wait = livePart or part
	makeFooter(f, PB.L("pb_del_btn"), function()
		if not IsValid(ent) then f:Remove() return end
		-- the part may have been recreated by a re-attach since the dialog opened: resolve
		-- the live part by its UniqueID again (its runtime UID is stable across re-attaches)
		local live = (isstring(wait.UniqueID) and PB.FindPart(ent, wait.UniqueID)) or wait
		local ok, err = PB.DeletePart(ent, live)
		if ok then
			PB.Notify(PB.L("pb_del_ok", PB.PartName(wait)), 2)
			f:Remove()
		else
			PB.Notify(tostring(err or PB.L("pb_edit_stale")), 1)
		end
	end, false)

	local body = vgui.Create("DPanel", f)
	body:Dock(FILL)
	body:DockMargin(UI.S(8), UI.S(8), UI.S(8), UI.S(4))
	body.Paint = function() end

	local msg = vgui.Create("DLabel", body)
	msg:Dock(TOP)
	msg:SetWrap(true)
	msg:SetAutoStretchVertical(true)
	msg:SetFont("SPeditor.Small")
	msg:SetTextColor(COL.TEXT)
	msg:SetText(PB.L("pb_del_confirm", PB.PartName(wait), count))

	local sub = vgui.Create("DLabel", body)
	sub:Dock(TOP)
	sub:DockMargin(0, UI.S(8), 0, 0)
	sub:SetWrap(true)
	sub:SetAutoStretchVertical(true)
	sub:SetFont("SPeditor.Small")
	sub:SetTextColor(COL.DIM)
	sub:SetText(PB.L("pb_del_detail", tostring(info.name or "outfit")))
end

-- Phase 6: open the delete confirmation; a PAC3-editor part is captured into a saved outfit first
function PB.OpenDeleteDialog(ent, part)
	if not IsValid(ent) then
		PB.Notify(PB.L("pb_edit_no_sel"), 1)
		return
	end
	if not istable(part) or not isstring(part.UniqueID) then
		PB.Notify(PB.L("pb_edit_sel_part"), 1)
		return
	end
	if not PB.LuaData() then
		PB.Notify(PB.L("pb_edit_no_pac"), 1)
		return
	end
	PB.EnsureSaved(ent, part,
		function(info, live) buildDeleteDialog(ent, live or part, info, live) end,
		function(msg) PB.Notify(tostring(msg or PB.L("pb_edit_preview_part")), 1) end)
end
