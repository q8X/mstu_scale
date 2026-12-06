Scale = {}

local BASE_RATE = 0.25
local DEFAULT_SPEEDS = {0.01, 0.1, 1}

--set by the panel from the saved keys
local ownUpKey = nil
local ownDownKey = nil
local editorKeys = nil
local run = nil
local commandState = {}

addEvent("onControlPressed")
addEventHandler("onControlPressed", root, function(control, keyState)
	commandState[control] = keyState == "down"
end)

local function clearCommandState()
	commandState = {}
end

addEvent("onEditorSuspended")
addEventHandler("onEditorSuspended", root, clearCommandState)

function Scale.onResourceStop(resource)
	if resource and getResourceName(resource) == "editor_main" then
		clearCommandState()
	end
end

local function getCommandState(name)
	return commandState[name] == true
end

function Scale.setOwnKeys(upKey, downKey)
	ownUpKey = upKey
	ownDownKey = downKey
end

--the editor's controls table, or nil without the editor
function Scale.getEditorControls()
	local ok, controls = pcall(function()
		return exports.editor_main:getControls()
	end)
	if not ok or type(controls) ~= "table" then
		return nil
	end
	return controls
end

local function readEditorKeys()
	local controls = Scale.getEditorControls()
	if not controls then
		return false
	end
	return controls.element_scale_up ~= nil and controls.element_scale_down ~= nil
end

function Scale.refreshEditorKeys()
	editorKeys = readEditorKeys()
end

function Scale.usesEditorKeys()
	if editorKeys == nil then
		Scale.refreshEditorKeys()
	end
	return editorKeys
end

local function readKeys()
	if Scale.usesEditorKeys() then
		return getCommandState("element_scale_up"), getCommandState("element_scale_down")
	end
	return getKeyState(ownUpKey), getKeyState(ownDownKey)
end

local function readSpeeds()
	local ok, slow, medium, fast = pcall(function()
		return exports.move_keyboard:getScalingSpeeds()
	end)
	if ok and slow and medium and fast then
		return slow, medium, fast
	end
	return DEFAULT_SPEEDS[1], DEFAULT_SPEEDS[2], DEFAULT_SPEEDS[3]
end

local function currentRate(upHeld, downHeld, speeds)
	if upHeld == downHeld then
		return 0
	end
	local slow, medium, fast = speeds[1], speeds[2], speeds[3]
	local slowHeld, fastHeld
	if Scale.usesEditorKeys() then
		slowHeld = getCommandState("mod_slow_speed")
		fastHeld = getCommandState("mod_fast_speed")
	else
		slowHeld = getKeyState("lalt")
		fastHeld = getKeyState("lshift")
	end
	local speed = medium
	if slowHeld then
		speed = slow
	elseif fastHeld then
		speed = fast
	end
	local rate = BASE_RATE * (speed / medium)
	if downHeld then
		rate = -rate
	end
	return rate
end

local function sameMembers(first, second)
	for element in pairs(first) do
		if second[element] == nil then
			return false
		end
	end
	for element in pairs(second) do
		if first[element] == nil then
			return false
		end
	end
	return true
end

local function copyMembers(elements)
	local members = {}
	for element, elementType in pairs(elements) do
		members[element] = elementType
	end
	return members
end

local function isEmpty(elements)
	return next(elements) == nil
end

local function writeEdfSizes(baseline, pieces)
	for element, piece in pairs(pieces) do
		local oldSize = piece.oldSize
		local newSize = piece.newSize
		if newSize ~= nil and newSize ~= oldSize and isElement(element) then
			local property = "scale"
			if baseline.pieces[element][1] == "marker" then
				property = "size"
			end
			exports.edf:edfSetElementProperty(element, property, newSize)
		end
	end
end

local function revertRun(link)
	local failed = run
	run = nil
	ScaleMath.restore(failed.baseline)
	if link then
		link:cancelGroupScale()
	end
end

local function endRun(link)
	local finished = run
	--nothing scaled: mstu still records the moves and turns of the run
	if finished.factor == 1 or finished.pieces == nil then
		run = nil
		--nothing to scale, the call closes the block and records the run's moves and turns, so the result doesn't matter
		link:endGroupScale({}, 1)
		return
	end
	if link:endGroupScale(finished.pieces, finished.factor) then
		run = nil
		writeEdfSizes(finished.baseline, finished.pieces)
	else
		revertRun(link)
	end
end

local function startRun(link, linkName)
	local elements = link:getGroupScaleElements()
	if not elements or isEmpty(elements) then
		return
	end
	local x, y, z = link:getGroupScalePivot()
	if not x then
		return
	end
	if not link:beginGroupScale() then
		return
	end
	run = {
		linkName = linkName,
		members = copyMembers(elements),
		baseline = ScaleMath.takeBaseline(elements, {x = x, y = y, z = z}),
		factor = 1,
		pieces = nil,
		speeds = {readSpeeds()},
	}
end

local function stepRun(link, dt, upHeld, downHeld)
	local elements = link:getGroupScaleElements()
	if not elements or isEmpty(elements) or not sameMembers(run.members, elements) then
		endRun(link)
		return
	end
	local rate = currentRate(upHeld, downHeld, run.speeds)
	if rate ~= 0 then
		--mstu moves shift the pivot during a run
		local x, y, z = link:getGroupScalePivot()
		if not x then
			endRun(link)
			return
		end
		local wanted = ScaleMath.grow(run.factor, rate, dt)
		local factor = ScaleMath.holdFactor(run.baseline, wanted, run.factor)
		run.pieces = ScaleMath.step(run.baseline, {x = x, y = y, z = z}, factor / run.factor, factor)
		run.factor = factor
		if not link:previewGroupScale(run.factor) then
			endRun(link)
		end
	end
end

--an open run would keep mstu from recording its own moves
function Scale.onOwnStop()
	if not run then
		return
	end
	if MstuLink.has(run.linkName) then
		endRun(exports[run.linkName])
	else
		revertRun(false)
	end
end

function Scale.onFrame(ms)
	local upHeld, downHeld = readKeys()
	local anyHeld = upHeld or downHeld
	--idle frames skip the cross-resource calls
	if not run and not anyHeld then
		return
	end
	--a run stays with the mstu it started on
	local link, linkName
	if run then
		linkName = run.linkName
		link = MstuLink.has(linkName) and exports[linkName]
	else
		link, linkName = MstuLink.find()
	end
	if not link then
		if run then
			revertRun(false)
		end
		return
	end
	if run then
		if not anyHeld then
			endRun(link)
			return
		end
		stepRun(link, ms / 1000, upHeld, downHeld)
	elseif anyHeld then
		startRun(link, linkName)
		if run then
			stepRun(link, ms / 1000, upHeld, downHeld)
		end
	end
end

function Scale.reset()
	run = nil
	editorKeys = nil
	clearCommandState()
end

addEventHandler("onClientPreRender", root, Scale.onFrame)
addEventHandler("onClientResourceStart", root, Scale.refreshEditorKeys)
addEventHandler("onClientResourceStop", root, Scale.refreshEditorKeys)
addEventHandler("onClientResourceStop", root, Scale.onResourceStop)
addEventHandler("onClientResourceStop", resourceRoot, Scale.onOwnStop)
