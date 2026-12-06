Panel = {}

local WINDOW_WIDTH = 260
local EDITOR_KEYS_HEIGHT = 108
local OWN_KEYS_HEIGHT = 164

local window = nil
local infoLabel = nil
local noticeLabel = nil
local upButton = nil
local downButton = nil
local closeButton = nil
local listening = nil
local releasePending = nil
local keyHandlerOn = false
local ownUp = KeyStore.DEFAULT_UP
local ownDown = KeyStore.DEFAULT_DOWN

local FRIENDLY_NAMES = {
	num_add = "Num +",
	num_sub = "Num -",
	lshift = "LShift",
	lalt = "LAlt",
	lctrl = "LCtrl",
}

local function friendlyName(key)
	if type(key) ~= "string" then
		return "?"
	end
	return FRIENDLY_NAMES[key] or key:upper()
end

local function readEditorControlKeys()
	local controls = Scale.getEditorControls()
	if not controls then
		return nil, nil
	end
	return controls.element_scale_up, controls.element_scale_down
end

local function setNotice(text, red)
	guiSetText(noticeLabel, text)
	if red then
		guiLabelSetColor(noticeLabel, 255, 80, 80)
	else
		guiLabelSetColor(noticeLabel, 255, 255, 255)
	end
end

local function refreshButtons()
	guiSetText(infoLabel, "Keys: " .. friendlyName(ownUp) .. " / " .. friendlyName(ownDown))
	guiSetText(upButton, "Scale up: " .. friendlyName(ownUp))
	guiSetText(downButton, "Scale down: " .. friendlyName(ownDown))
end

local function updateKeyHandler()
	local wanted = listening ~= nil or releasePending ~= nil
	if wanted and not keyHandlerOn then
		addEventHandler("onClientKey", root, Panel.onKey)
		keyHandlerOn = true
	elseif not wanted and keyHandlerOn then
		removeEventHandler("onClientKey", root, Panel.onKey)
		keyHandlerOn = false
	end
end

function Panel.startListening(which)
	listening = which
	updateKeyHandler()
	setNotice("press a key...", false)
end

local function finishBinding(button)
	listening = nil
	releasePending = button
	updateKeyHandler()
end

function Panel.onKey(button, pressed)
	if not pressed then
		if button == releasePending then
			cancelEvent()
			releasePending = nil
			updateKeyHandler()
		end
		return
	end
	if not listening or button == "mouse1" then
		return
	end
	cancelEvent()
	if button == "escape" then
		finishBinding(button)
		setNotice("", false)
		return
	end
	local newUp = ownUp
	local newDown = ownDown
	if listening == "up" then
		newUp = button
	else
		newDown = button
	end
	if newUp == newDown then
		finishBinding(button)
		setNotice("up and down need different keys", true)
		return
	end
	if not KeyStore.save(newUp, newDown) then
		finishBinding(button)
		if KeyStore.isRefused(newUp) or KeyStore.isRefused(newDown) then
			setNotice("that key is not allowed", true)
		else
			setNotice("couldn't save the key", true)
		end
		return
	end
	ownUp = newUp
	ownDown = newDown
	Scale.setOwnKeys(ownUp, ownDown)
	finishBinding(button)
	refreshButtons()
	setNotice("", false)
end

function Panel.close()
	if not window then
		return
	end
	listening = nil
	releasePending = nil
	updateKeyHandler()
	local oldWindow = window
	window = nil
	infoLabel = nil
	noticeLabel = nil
	upButton = nil
	downButton = nil
	closeButton = nil
	guiSetVisible(oldWindow, false)
	showCursor(false)
	setTimer(function()
		destroyElement(oldWindow)
	end, 50, 1)
end

function Panel.open()
	if window then
		return
	end
	Scale.refreshEditorKeys()
	ownUp, ownDown = KeyStore.load()
	local editorMode = Scale.usesEditorKeys()
	local height = OWN_KEYS_HEIGHT
	if editorMode then
		height = EDITOR_KEYS_HEIGHT
	end
	local screenWidth, screenHeight = guiGetScreenSize()
	local x = (screenWidth - WINDOW_WIDTH) / 2
	local y = (screenHeight - height) / 2
	window = guiCreateWindow(x, y, WINDOW_WIDTH, height, "mstu group scale", false)
	guiWindowSetSizable(window, false)
	infoLabel = guiCreateLabel(10, 28, 240, 18, "", false, window)
	if editorMode then
		local editorUp, editorDown = readEditorControlKeys()
		guiSetText(infoLabel, "Keys: editor's " .. friendlyName(editorUp) .. " / " .. friendlyName(editorDown))
		noticeLabel = guiCreateLabel(10, 50, 240, 18, "", false, window)
		closeButton = guiCreateButton(10, 74, 240, 26, "Close", false, window)
	else
		upButton = guiCreateButton(10, 48, 240, 26, "", false, window)
		downButton = guiCreateButton(10, 78, 240, 26, "", false, window)
		noticeLabel = guiCreateLabel(10, 108, 240, 18, "", false, window)
		closeButton = guiCreateButton(10, 130, 240, 26, "Close", false, window)
		refreshButtons()
	end
	showCursor(true, false)
end

function Panel.toggle()
	if window then
		Panel.close()
	else
		Panel.open()
	end
end

function Panel.onGuiClick(button)
	if button ~= "left" or not window then
		return
	end
	if source == closeButton then
		Panel.close()
	elseif source == upButton then
		Panel.startListening("up")
	elseif source == downButton then
		Panel.startListening("down")
	end
end

function Panel.onResourceStop(resource)
	if resource == getThisResource() then
		Panel.close()
	end
end

addCommandHandler("mstuscale", Panel.toggle)
addEventHandler("onClientResourceStop", root, Panel.onResourceStop)
addEventHandler("onClientGUIClick", root, Panel.onGuiClick)

local savedUp, savedDown = KeyStore.load()
Scale.setOwnKeys(savedUp, savedDown)
