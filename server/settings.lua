MstuSettings = {}

local SETTING_NAME = "mstuResources"
local DEFAULT_NAMES = "mstu,mstu16"
local SETTING_KEY = "*" .. getResourceName(getThisResource()) .. "." .. SETTING_NAME

function MstuSettings.parseNames(value)
	local names = {}
	if type(value) ~= "string" then
		return names
	end
	for part in string.gmatch(value, "[^,]+") do
		local name = string.match(part, "^%s*(.-)%s*$")
		if name ~= "" then
			names[#names + 1] = name
		end
	end
	return names
end

--publishes the names to the clients and patches the listed mstus
function MstuSettings.applySetting(value)
	if type(value) ~= "string" then
		value = DEFAULT_NAMES
	end
	local names = MstuSettings.parseNames(value)
	setElementData(resourceRoot, SETTING_NAME, names)
	if MstuPatcher then
		MstuPatcher.patchAll(names)
	end
end

addEventHandler("onResourceStart", resourceRoot, function()
	MstuSettings.applySetting(get(SETTING_NAME))
end)

--the new value arrives as json
addEventHandler("onSettingChange", root, function(setting, _, newValue)
	if setting == SETTING_KEY then
		MstuSettings.applySetting(fromJSON(newValue))
	end
end)
