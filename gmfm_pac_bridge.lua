-- GM:FM PAC3 Bridge — the server side of the download: every Lua file of the addon has to be
-- sent to the clients, otherwise the client entry point and its modules never arrive.
if SERVER then
	AddCSLuaFile("gmfm_pac_bridge/sh_bridge.lua")
	AddCSLuaFile("gmfm_pac_bridge/sh_lang.lua")
	AddCSLuaFile("gmfm_pac_bridge/cl_track.lua")
	AddCSLuaFile("gmfm_pac_bridge/cl_outfit.lua")
	AddCSLuaFile("gmfm_pac_bridge/cl_proxy.lua")
	AddCSLuaFile("gmfm_pac_bridge/cl_ui_track.lua")
	AddCSLuaFile("gmfm_pac_bridge/cl_ui_outfit.lua")
	AddCSLuaFile("gmfm_pac_bridge/cl_ui_tree.lua")
	AddCSLuaFile("gmfm_pac_bridge/cl_selftest.lua")
	AddCSLuaFile("autorun/client/gmfm_pac_bridge_init.lua")
	include("gmfm_pac_bridge/sv_proxy.lua")
	include("gmfm_pac_bridge/sv_outfit.lua")
end
