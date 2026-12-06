--mstu_scale group scale patch v1

local scaleRun = nil

--forks that scale groups themselves keep their own scaling and undo
local function hasOwnScaling()
	return mstu.applyGroupScale ~= nil
end

--mstu reads no rotation for markers; newer editors rotate rings and checkpoints and fail on that
local function readMarkerRotation(element)
	local ok, rx, ry, rz = pcall(function()
		return exports.edf:edfGetElementRotation(element)
	end)
	if ok and tonumber(rx) and tonumber(ry) and tonumber(rz) then
		return rx, ry, rz
	end
	return 0, 0, 0
end

local originalGetElementRotation = edfGetElementRotation
if originalGetElementRotation and not hasOwnScaling() then
	edfGetElementRotation = function(element, ...)
		local rx, ry, rz = originalGetElementRotation(element, ...)
		if rx == false and getElementType(element) == "marker" then
			return readMarkerRotation(element)
		end
		return rx, ry, rz
	end
end

local originalGetRotation = edfGetRotation
if originalGetRotation and not hasOwnScaling() then
	edfGetRotation = function(element, ...)
		local rotation = originalGetRotation(element, ...)
		if rotation == false and getElementType(element) == "marker" then
			return Vector3(readMarkerRotation(element))
		end
		return rotation
	end
end

local function hasGroup()
	if hasOwnScaling() then
		return false
	end
	return mstu.selection and mstu.selection:groupExists() and mstu.attachment.pivot and true or false
end

local function copyVector(vector)
	return Vector3(vector.x, vector.y, vector.z)
end

local function readFrame()
	local attachment = mstu.attachment
	return {
		pivot = copyVector(attachment.pivot),
		offset = copyVector(mstu.selection.pivot_offset),
		dimension = copyVector(attachment.dimension),
		radius = attachment.radius,
		ePos = copyVector(attachment.ePos),
		sPos = copyVector(attachment.sPos),
	}
end

local function applyFrame(frame)
	local attachment = mstu.attachment
	attachment.pivot = copyVector(frame.pivot)
	attachment.dimension = copyVector(frame.dimension)
	attachment.radius = frame.radius
	attachment.ePos = copyVector(frame.ePos)
	attachment.sPos = copyVector(frame.sPos)
	mstu.selection.pivot_offset = copyVector(frame.offset)
end

local originalChangePos = mstu.undo_redo.change_pos

--puts pieces, centre and pivot objects back with their rotations; posData is from getSavePos
local function applySavePos(posData)
	if originalChangePos and mstu.selection:groupExists() then
		originalChangePos(mstu.undo_redo, "undo", {posData, posData})
		attach.blip:setPosition(attach.pivot_object:getPosition())
		return
	end
	for element, pos in pairs(posData[1] or {}) do
		if isElement(element) then
			element:setPosition(Vector3(pos[1], pos[2], pos[3]))
			element:setRotation(Vector3(pos[4], pos[5], pos[6]))
		end
	end
end

--named fields: mstu writes data[2][2] into the top record after a move
--data is {pieces = {[element] = {oldSize, newSize}}, frameBefore, frameAfter, posBefore, posAfter}
local function undoScaleGroup(_, action, data)
	local undoing = action == "undo"
	applySavePos(undoing and data.posBefore or data.posAfter)

	for element, piece in pairs(data.pieces) do
		if isElement(element) then
			local size = piece.newSize
			if undoing then
				size = piece.oldSize
			end
			local elementType = getElementType(element)
			if size ~= nil and elementType == "object" then
				exports.edf:edfSetElementProperty(element, "scale", size)
			elseif size ~= nil and elementType == "marker" then
				exports.edf:edfSetElementProperty(element, "size", size)
			end
		end
	end

	if mstu.attachment and mstu.selection:groupExists() then
		applyFrame(undoing and data.frameBefore or data.frameAfter)
		mstu.selection.data.start_pos = mstu.selection:getSavePos()
	end
end

--only added, never over a handler mstu already has
if mstu.undo_redo.scale_group == nil then
	mstu.undo_redo.scale_group = undoScaleGroup
end

--mstu's move undo leaves the group pivot at the moved spot
if originalChangePos and not hasOwnScaling() then
	mstu.undo_redo.change_pos = function(self, action, data)
		local result = originalChangePos(self, action, data)
		if mstu.attachment then
			mstu.attachment.pivot = attach.pivot_object:getPosition() - mstu.selection.pivot_offset
		end
		return result
	end
end

--moves and turns during a scale run belong to its record
local originalOnPosChange = mstu.undo_redo.onPosChange
if originalOnPosChange and not hasOwnScaling() then
	mstu.undo_redo.onPosChange = function(self, ...)
		if scaleRun then
			scaleRun.moved = true
			return
		end
		return originalOnPosChange(self, ...)
	end
end

--undo and redo wait for the scale run, its record is not in the history yet
local originalUndo = mstu.undo
if originalUndo and not hasOwnScaling() then
	mstu.undo = function(...)
		if scaleRun then
			return
		end
		return originalUndo(...)
	end
end

local originalRedo = mstu.redo
if originalRedo and not hasOwnScaling() then
	mstu.redo = function(...)
		if scaleRun then
			return
		end
		return originalRedo(...)
	end
end

--mstu only clears a stale undo block on key presses
local function clearStaleBlock()
	local undoRedo = mstu.undo_redo
	if undoRedo.block_action and getTickCount() - undoRedo.block_action > 50 then
		undoRedo.block_action = false
	end
end

function getGroupScaleElements()
	local elements = {}
	if hasGroup() then
		for element, elementType in pairs(mstu.selection.data.elements) do
			elements[element] = elementType
		end
	end
	return elements
end

local function addPoint(box, x, y, z)
	box.minX = math.min(box.minX or x, x)
	box.minY = math.min(box.minY or y, y)
	box.minZ = math.min(box.minZ or z, z)
	box.maxX = math.max(box.maxX or x, x)
	box.maxY = math.max(box.maxY or y, y)
	box.maxZ = math.max(box.maxZ or z, z)
end

--matrix rows 1-3 as unit axes, a scaled matrix would stretch the box twice
local function readAxes(matrix)
	local axes = {}
	for i = 1, 3 do
		local row = matrix[i]
		local length = math.sqrt(row[1]*row[1] + row[2]*row[2] + row[3]*row[3])
		if length == 0 then
			length = 1
		end
		axes[i] = {row[1]/length, row[2]/length, row[3]/length}
	end
	return axes
end

local function readPosition(element)
	local position = edfGetPosition and edfGetPosition(element)
	if position then
		return position
	end
	return element:getPosition()
end

local function isPickupModel(model)
	local models = mstu.race_pickup_model
	if not models then
		return false
	end
	return model == models.nitro or model == models.repair or model == models.vehiclechange
end

--the same child mstu's getElementCorners measures
local function pickModelElement(element, elementType)
	local withParent = mstu.selection.types_with_parent
	if not withParent or not withParent[elementType] then
		return element
	end
	for _, child in ipairs(getElementChildren(element) or {}) do
		local childType = getElementType(child)
		if elementType == "spawnpoint" and childType == "vehicle" then
			return child
		end
		if elementType == "racepickup" and childType == "object" and isPickupModel(getElementModel(child)) then
			return child
		end
	end
	return element
end

--false when the model isn't streamed in
local function addModelBox(box, element)
	local minX, minY, minZ, maxX, maxY, maxZ = getElementBoundingBox(element)
	if not minX then
		return false
	end
	local matrix = getElementMatrix(element)
	if not matrix then
		return false
	end
	local scaleX, scaleY, scaleZ = 1, 1, 1
	if getElementType(element) == "object" then
		scaleX, scaleY, scaleZ = getObjectScale(element)
	end
	local axes = readAxes(matrix)
	local origin = matrix[4]
	for _, x in ipairs({minX*scaleX, maxX*scaleX}) do
		for _, y in ipairs({minY*scaleY, maxY*scaleY}) do
			for _, z in ipairs({minZ*scaleZ, maxZ*scaleZ}) do
				addPoint(box,
					origin[1] + x*axes[1][1] + y*axes[2][1] + z*axes[3][1],
					origin[2] + x*axes[1][2] + y*axes[2][2] + z*axes[3][2],
					origin[3] + x*axes[1][3] + y*axes[2][3] + z*axes[3][3])
			end
		end
	end
	return true
end

local function addElementBox(box, element, elementType)
	local model = pickModelElement(element, elementType)
	if getElementType(model) == "marker" then
		local position = readPosition(model)
		local half = (getMarkerSize(model) or 0)/2
		addPoint(box, position.x - half, position.y - half, position.z - half)
		addPoint(box, position.x + half, position.y + half, position.z + half)
		return
	end
	if not addModelBox(box, model) then
		local position = readPosition(element)
		addPoint(box, position.x, position.y, position.z)
	end
end

--mstu's own box skips object scale and keeps its pivot through turns
local function findTrueCentre()
	local box = {}
	for element, elementType in pairs(mstu.selection.data.elements) do
		if isElement(element) then
			addElementBox(box, element, elementType)
		end
	end
	if box.minX == nil then
		return mstu.attachment.pivot + mstu.selection.pivot_offset
	end
	return Vector3((box.minX + box.maxX)/2, (box.minY + box.maxY)/2, (box.minZ + box.maxZ)/2)
end

--centre_object turns and moves with the group, so the centre rides along in its frame
local function readCentreFrame()
	local centreObject = attach.centre_object
	local matrix = getElementMatrix(centreObject)
	local axes = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}
	if matrix then
		axes = readAxes(matrix)
	end
	return centreObject:getPosition(), axes
end

local function toCentreFrame(point)
	local origin, axes = readCentreFrame()
	local delta = point - origin
	local offset = {}
	for i = 1, 3 do
		offset[i] = delta.x*axes[i][1] + delta.y*axes[i][2] + delta.z*axes[i][3]
	end
	return offset
end

local function fromCentreFrame(offset, factor)
	local origin, axes = readCentreFrame()
	local x = offset[1]*factor
	local y = offset[2]*factor
	local z = offset[3]*factor
	return Vector3(
		origin.x + x*axes[1][1] + y*axes[2][1] + z*axes[3][1],
		origin.y + x*axes[1][2] + y*axes[2][2] + z*axes[3][2],
		origin.z + x*axes[1][3] + y*axes[2][3] + z*axes[3][3])
end

local function currentCentre()
	if scaleRun then
		return fromCentreFrame(scaleRun.centreOffset, scaleRun.factor)
	end
	return findTrueCentre()
end

function getGroupScalePivot()
	if not hasGroup() then
		return false
	end
	local centre = currentCentre()
	return centre.x, centre.y, centre.z
end

function beginGroupScale()
	if not hasGroup() then
		return false
	end

	--close an open move record the way insertAction does
	local undoRedo = mstu.undo_redo
	local lastAction = undoRedo.undo_array[#undoRedo.undo_array]
	local moveOpen = undoRedo.posChanged and tostring(undoRedo.last_action) == "change_pos"
	if moveOpen and lastAction and lastAction[2] and lastAction[2][2] then
		mstu.selection.data.start_pos = mstu.selection:getSavePos()
		lastAction[2][2] = mstu.selection.data.start_pos
		undoRedo.posChanged = false
	end

	scaleRun = {
		frame = readFrame(),
		posBefore = mstu.selection:getSavePos(),
		factor = 1,
		moved = false,
		centreOffset = toCentreFrame(findTrueCentre()),
	}
	return true
end

--scales about the true centre from where the group is now, so mstu moves and turns during the run are kept
function previewGroupScale(factor)
	factor = tonumber(factor)
	if not scaleRun or not factor or factor <= 0 or not hasGroup() then
		return false
	end

	local frame = scaleRun.frame
	local attachment = mstu.attachment
	local centre = currentCentre()
	local ratio = factor / scaleRun.factor
	local point = attachment.pivot + mstu.selection.pivot_offset
	local newPoint = centre + (point - centre)*ratio
	local offset = frame.offset*factor
	attachment.pivot = newPoint - offset
	mstu.selection.pivot_offset = offset
	attachment.dimension = frame.dimension*factor
	attachment.radius = frame.radius*factor
	attachment.ePos = frame.ePos*factor
	attachment.sPos = frame.sPos*factor

	local centrePosition = attach.centre_object:getPosition()
	attach.centre_object:setPosition(centre + (centrePosition - centre)*ratio)
	attach.pivot_object:setPosition(newPoint)
	attach.blip:setPosition(newPoint)
	scaleRun.factor = factor
	return true
end

--a run that scaled nothing hands its moves to mstu's own move record
local function closeUnscaledRun()
	local run = scaleRun
	scaleRun = nil
	if run.moved and hasGroup() then
		local undoRedo = mstu.undo_redo
		clearStaleBlock()
		mstu.selection.data.start_pos = run.posBefore
		undoRedo:insertAction("change_pos", {run.posBefore, mstu.selection:getSavePos()})
		undoRedo.posChanged = true
	end
	return true
end

function endGroupScale(pieces, factor)
	factor = tonumber(factor)
	if type(pieces) ~= "table" or not scaleRun or not factor or factor <= 0 then
		return false
	end
	if factor == 1 then
		return closeUnscaledRun()
	end
	if not hasGroup() then
		return false
	end

	local undoRedo = mstu.undo_redo
	clearStaleBlock()
	--keep the run so the caller can revert with cancelGroupScale
	if undoRedo.block_action then
		return false
	end

	--undo_redo:start() rebuilds the description table
	if undoRedo.description then
		undoRedo.description.scale_group = "scale group"
	end

	previewGroupScale(factor)
	local run = scaleRun
	scaleRun = nil
	local posAfter = mstu.selection:getSavePos()
	undoRedo:insertAction("scale_group", {
		pieces = pieces,
		frameBefore = run.frame,
		frameAfter = readFrame(),
		posBefore = run.posBefore,
		posAfter = posAfter,
	})
	mstu.selection.data.start_pos = mstu.selection:getSavePos()
	return true
end

--puts the group back where the run began, turns included
function cancelGroupScale()
	if not scaleRun then
		return false
	end
	local run = scaleRun
	scaleRun = nil
	applySavePos(run.posBefore)
	if hasGroup() then
		applyFrame(run.frame)
		mstu.selection.data.start_pos = mstu.selection:getSavePos()
	end
	return true
end

function isGroupScaleSupported()
	return not hasOwnScaling()
end

function hasOwnGroupScale()
	return hasOwnScaling()
end

function getGroupScalePatchVersion()
	return 1
end
