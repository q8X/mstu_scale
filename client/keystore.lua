KeyStore = {}

local FILE_PATH = "@mstu_scale.xml"
KeyStore.DEFAULT_UP = "num_add"
KeyStore.DEFAULT_DOWN = "num_sub"

function KeyStore.isRefused(key)
	return type(key) ~= "string" or key == "" or key:lower() == "p"
end

function KeyStore.load()
	local root = xmlLoadFile(FILE_PATH)
	if not root then
		return KeyStore.DEFAULT_UP, KeyStore.DEFAULT_DOWN
	end
	local up = xmlNodeGetAttribute(root, "up")
	local down = xmlNodeGetAttribute(root, "down")
	xmlUnloadFile(root)
	if KeyStore.isRefused(up) then
		up = KeyStore.DEFAULT_UP
	end
	if KeyStore.isRefused(down) then
		down = KeyStore.DEFAULT_DOWN
	end
	return up, down
end

function KeyStore.save(up, down)
	if KeyStore.isRefused(up) or KeyStore.isRefused(down) then
		return false
	end
	local root = xmlLoadFile(FILE_PATH)
	if not root then
		root = xmlCreateFile(FILE_PATH, "keys")
	end
	if not root then
		return false
	end
	xmlNodeSetAttribute(root, "up", up)
	xmlNodeSetAttribute(root, "down", down)
	local saved = xmlSaveFile(root)
	xmlUnloadFile(root)
	return saved
end
