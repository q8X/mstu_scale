ScaleMath = {}

local MIN_SIZE = 0.01
local MAX_SIZE = 50
local MAX_STEP = 0.1
local SNAP = 1e-9

local function snapSize(size)
	if math.abs(size - MAX_SIZE) < MAX_SIZE * SNAP then
		return MAX_SIZE
	end
	if math.abs(size - MIN_SIZE) < MIN_SIZE * SNAP then
		return MIN_SIZE
	end
	return size
end

local function readSize(element, elementType)
	if elementType == "object" then
		local scaleX = getObjectScale(element)
		return scaleX
	end
	if elementType == "marker" then
		return getMarkerSize(element)
	end
	return nil
end

local function writeSize(element, elementType, size)
	if elementType == "object" then
		setObjectScale(element, size)
	elseif elementType == "marker" then
		setMarkerSize(element, size)
	end
end

function ScaleMath.takeBaseline(elements, pivot)
	local baseline = {
		pivot = {x = pivot.x, y = pivot.y, z = pivot.z},
		pieces = {},
	}
	for element, elementType in pairs(elements) do
		local x, y, z = getElementPosition(element)
		baseline.pieces[element] = {elementType, x, y, z, readSize(element, elementType)}
	end
	return baseline
end

function ScaleMath.grow(factor, rate, dt)
	local step = math.min(dt, MAX_STEP)
	return factor * 2 ^ (rate * step)
end

function ScaleMath.holdFactor(baseline, wanted, current)
	local result = wanted
	for _, piece in pairs(baseline.pieces) do
		local size = piece[5]
		if size ~= nil and size > 0 then
			if wanted > current then
				local upper = math.max(MAX_SIZE / size, current)
				if result > upper then
					result = upper
				end
			elseif wanted < current then
				local lower = math.min(MIN_SIZE / size, current)
				if result < lower then
					result = lower
				end
			end
		end
	end
	return result
end

--scales about the pivot from where pieces are now, so mstu moves and turns in between are kept
function ScaleMath.step(baseline, pivot, ratio, factor)
	local pieces = {}
	for element, piece in pairs(baseline.pieces) do
		if isElement(element) then
			local elementType = piece[1]
			local oldSize = piece[5]
			local newSize = nil
			if oldSize ~= nil then
				newSize = snapSize(oldSize * factor)
				writeSize(element, elementType, newSize)
			end
			local x, y, z = getElementPosition(element)
			local nx = pivot.x + (x - pivot.x) * ratio
			local ny = pivot.y + (y - pivot.y) * ratio
			local nz = pivot.z + (z - pivot.z) * ratio
			setElementPosition(element, nx, ny, nz)
			pieces[element] = {oldSize = oldSize, newSize = newSize}
		end
	end
	return pieces
end

--puts every piece back exactly as the baseline took it
function ScaleMath.restore(baseline)
	for element, piece in pairs(baseline.pieces) do
		if isElement(element) then
			if piece[5] ~= nil then
				writeSize(element, piece[1], piece[5])
			end
			setElementPosition(element, piece[2], piece[3], piece[4])
		end
	end
end
