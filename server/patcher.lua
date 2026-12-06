MstuPatcher = {}

local PATCH_PATH = "patch/mstu_scale_patch.lua"
local SCRIPT_SRC = "client/mstu_scale_patch.lua"
local EXPORT_NAMES = {
	"getGroupScaleElements", "getGroupScalePivot", "beginGroupScale", "previewGroupScale",
	"endGroupScale", "isGroupScaleSupported", "getGroupScalePatchVersion", "hasOwnGroupScale",
	"cancelGroupScale",
}

local listedNames = {}
local patchedThisSession = {}
local gaveUp = {}
local warnedNoRights = {}

--fileExists first: fileOpen warns on a missing file
local function readFile(path)
	if not fileExists(path) then
		return false
	end
	local file = fileOpen(path, true)
	if not file then
		return false
	end
	local size = fileGetSize(file)
	local content = false
	if size == 0 then
		content = ""
	elseif size then
		content = fileRead(file, size)
	end
	fileClose(file)
	return content
end

local function writeFile(path, content)
	local file = fileCreate(path)
	if not file then
		return false
	end
	local written = fileWrite(file, content)
	fileClose(file)
	return written == #content
end

local function firstLine(text)
	return string.match(text, "^([^\r\n]*)")
end

local function isOurScript(node)
	return xmlNodeGetAttribute(node, "src") == SCRIPT_SRC and xmlNodeGetAttribute(node, "type") == "client"
end

--what the meta already has: our script nodes, whether one is the last client script, and the exported names
local function readMetaState(meta)
	local scriptNodes = {}
	local lastClientScript = nil
	local exported = {}
	for _, child in ipairs(xmlNodeGetChildren(meta) or {}) do
		local tag = xmlNodeGetName(child)
		if tag == "script" and xmlNodeGetAttribute(child, "type") == "client" then
			lastClientScript = child
			if isOurScript(child) then
				scriptNodes[#scriptNodes + 1] = child
			end
		elseif tag == "export" then
			local functionName = xmlNodeGetAttribute(child, "function")
			if functionName then
				exported[functionName] = true
			end
		end
	end
	local isLast = lastClientScript ~= nil and isOurScript(lastClientScript)
	return scriptNodes, isLast, exported
end

local function hasAllExports(exported)
	for _, functionName in ipairs(EXPORT_NAMES) do
		if not exported[functionName] then
			return false
		end
	end
	return true
end

local function isCurrent(name, shipped)
	local existing = readFile(":" .. name .. "/" .. SCRIPT_SRC)
	if not existing or firstLine(existing) ~= firstLine(shipped) then
		return false
	end
	local meta = xmlLoadFile(":" .. name .. "/meta.xml", true)
	if not meta then
		return false
	end
	local _, isLast, exported = readMetaState(meta)
	xmlUnloadFile(meta)
	return isLast and hasAllExports(exported)
end

--returns a status and a failure reason (nil unless failed); "unpatched" also gives the shipped file and the resource
local function inspect(name)
	local resource = getResourceFromName(name)
	if not resource then
		return "missing"
	end
	if isResourceArchived(resource) then
		return "archived"
	end
	--reading another resource's files needs the right too
	if not hasObjectPermissionTo(getThisResource(), "general.ModifyOtherObjects", false) then
		return "norights"
	end
	local shipped = readFile(PATCH_PATH)
	if not shipped then
		return "failed", "can't read " .. PATCH_PATH
	end
	if isCurrent(name, shipped) then
		return "current"
	end
	return "unpatched", nil, shipped, resource
end

--the first backup is the pristine one
local function backUpMeta(name)
	local metaBackup = "backups/" .. name .. "/meta.xml"
	if fileExists(metaBackup) then
		return true
	end
	return fileCopy(":" .. name .. "/meta.xml", metaBackup)
end

local function editMeta(name)
	local meta = xmlLoadFile(":" .. name .. "/meta.xml")
	if not meta then
		return false
	end
	local scriptNodes, isLast, exported = readMetaState(meta)
	local ok = true
	for _, functionName in ipairs(EXPORT_NAMES) do
		if ok and not exported[functionName] then
			local export = xmlCreateChild(meta, "export")
			ok = export and xmlNodeSetAttribute(export, "function", functionName) and xmlNodeSetAttribute(export, "type", "client")
		end
	end
	--last client script so it loads after mstu's own, an early one is moved
	if ok and not isLast then
		for _, node in ipairs(scriptNodes) do
			ok = ok and xmlDestroyNode(node)
		end
	end
	if ok and not isLast then
		local script = xmlCreateChild(meta, "script")
		ok = script and xmlNodeSetAttribute(script, "src", SCRIPT_SRC) and xmlNodeSetAttribute(script, "type", "client")
	end
	ok = ok and xmlSaveFile(meta)
	xmlUnloadFile(meta)
	return ok
end

--returns a status and a failure reason (nil unless failed), and whether the resource was restarted (nil unless patched)
local function patch(name)
	local status, reason, shipped, resource = inspect(name)
	if status ~= "unpatched" then
		return status, reason
	end
	if not backUpMeta(name) then
		return "failed", "couldn't back up " .. name .. "'s meta.xml"
	end
	if not writeFile(":" .. name .. "/" .. SCRIPT_SRC, shipped) then
		return "failed", "couldn't write " .. name .. "/" .. SCRIPT_SRC
	end
	if not editMeta(name) then
		return "failed", "couldn't edit " .. name .. "/meta.xml"
	end
	refreshResources(false, resource)
	local restarted = false
	if getResourceState(resource) == "running" then
		restarted = restartResource(resource) == true
	end
	return "patched", nil, restarted
end

MstuPatcher.patch = patch

local function say(text)
	outputChatBox("[mstu_scale] " .. text, root, 255, 170, 60)
end

local function reportFailed(name, reason)
	say("couldn't patch " .. name .. ", see the server log")
	outputDebugString("[mstu_scale] couldn't patch " .. name .. ": " .. tostring(reason))
	outputServerLog("[mstu_scale] couldn't patch " .. name .. ": " .. tostring(reason))
end

local function report(name, status, reason, restarted)
	if status == "patched" then
		if restarted then
			say("patched " .. name .. ", restarting it")
		else
			say("patched " .. name .. ", it loads on its next start")
		end
		outputServerLog("[mstu_scale] patched " .. name)
	elseif status == "norights" then
		if not warnedNoRights[name] then
			warnedNoRights[name] = true
			local ownName = getResourceName(getThisResource())
			say("can't patch " .. name .. ": run 'aclrequest allow " .. ownName .. " all' in the server console")
		end
	elseif status == "archived" then
		say("can't patch " .. name .. ": it's a zip, unzip it first")
	elseif status == "failed" then
		reportFailed(name, reason)
	end
end

--patches once per session; a patched resource that comes back unpatched is reported once and left alone
local function patchAndReport(name)
	if gaveUp[name] then
		return "failed"
	end
	if patchedThisSession[name] then
		local status, reason = inspect(name)
		if status == "current" or status == "missing" then
			return status
		end
		gaveUp[name] = true
		if status == "unpatched" then
			status = "failed"
			reason = "still not patched after its restart"
		end
		report(name, status, reason)
		return status
	end
	local status, reason, restarted = patch(name)
	if status == "patched" then
		patchedThisSession[name] = true
	end
	report(name, status, reason, restarted)
	return status
end

function MstuPatcher.patchAll(names)
	listedNames = names
	for _, name in ipairs(names) do
		patchAndReport(name)
	end
end

function MstuPatcher.resetSession()
	listedNames = {}
	patchedThisSession = {}
	gaveUp = {}
	warnedNoRights = {}
end

--our own start is handled by applying the setting
addEventHandler("onResourceStart", root, function(startedResource)
	if startedResource == getThisResource() then
		return
	end
	local name = getResourceName(startedResource)
	for _, listedName in ipairs(listedNames) do
		if listedName == name then
			patchAndReport(name)
			return
		end
	end
end)
