MstuLink = {}

local SETTING_NAME = "mstuResources"
local PATCH_VERSION = 1
local DEFAULT_NAMES = {"mstu", "mstu16"}

local usable = {}
local checked = false
local warned = {}

--returns whether the patch exports are there, whether it can tell us about its own scaling, and whether it can tell its version
local function hasGroupExports(resource)
	local names = getResourceExportedFunctions(resource)
	if not names then
		return false, false, false
	end
	local hasSelected = false
	local hasBegin = false
	local hasOwnCheck = false
	local hasVersion = false
	for _, name in ipairs(names) do
		if name == "getGroupScaleElements" then
			hasSelected = true
		elseif name == "beginGroupScale" then
			hasBegin = true
		elseif name == "hasOwnGroupScale" then
			hasOwnCheck = true
		elseif name == "getGroupScalePatchVersion" then
			hasVersion = true
		end
	end
	return hasSelected and hasBegin, hasOwnCheck, hasVersion
end

--a patch older than this one is not used; the server updates it on the next start
local function isCurrentPatch(name, hasVersion)
	if not hasVersion then
		return false
	end
	local version = tonumber(exports[name]:getGroupScalePatchVersion())
	return version ~= nil and version >= PATCH_VERSION
end

function MstuLink.getNames()
	local names = getElementData(resourceRoot, SETTING_NAME)
	if type(names) ~= "table" or #names == 0 then
		return DEFAULT_NAMES
	end
	return names
end

--tells the player once per start of an unpatched or outdated mstu
local function warn(name, text)
	if warned[name] then
		return
	end
	warned[name] = true
	outputChatBox("[mstu_scale] " .. name .. " " .. text, 255, 170, 60)
end

function MstuLink.refresh()
	usable = {}
	checked = true
	for _, name in ipairs(MstuLink.getNames()) do
		local resource = getResourceFromName(name)
		if resource and getResourceState(resource) == "running" then
			local patched, hasOwnCheck, hasVersion = hasGroupExports(resource)
			if not patched then
				warn(name, "isn't patched yet")
			--a fork that scales groups itself is left to its own scaling
			elseif not (hasOwnCheck and exports[name]:hasOwnGroupScale()) then
				if isCurrentPatch(name, hasVersion) then
					usable[#usable + 1] = name
				elseif hasVersion then
					warn(name, "has an old patch, it updates on its next start")
				else
					warn(name, "isn't patched yet")
				end
			end
		else
			warned[name] = nil
		end
	end
end

--by name, so a run survives a refresh
function MstuLink.has(name)
	for _, usableName in ipairs(usable) do
		if usableName == name then
			return true
		end
	end
	return false
end

--the mstu with a group up wins, else the first patched one running; returns the exports and the name
function MstuLink.find()
	if not checked then
		MstuLink.refresh()
	end
	for _, name in ipairs(usable) do
		local elements = exports[name]:getGroupScaleElements()
		if type(elements) == "table" and next(elements) ~= nil then
			return exports[name], name
		end
	end
	if usable[1] then
		return exports[usable[1]], usable[1]
	end
	return false
end

addEventHandler("onClientResourceStart", root, MstuLink.refresh)
addEventHandler("onClientResourceStop", root, MstuLink.refresh)
addEventHandler("onClientElementDataChange", resourceRoot, function(key)
	if key == SETTING_NAME then
		MstuLink.refresh()
	end
end)
