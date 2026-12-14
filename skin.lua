-- Costume Guide's native Antique Gold chrome uses the first-party Raid Frames atlas.
local Skin = {}
local ATLAS = "Addon/mazrim_costume_guide/gilded_reliquary.dds"
local buttonStates = {neutral=0, selected=1, action=2, hover=4, pressed=5, unavailable=6}

local function call(object, key, ...)
    local ok, result = pcall(function(...)
        local method = object and object[key]
        if type(method) ~= "function" then return false end
        return method(object, ...)
    end, ...)
    return ok and result ~= false
end

local function show(drawable, visible)
    local ok, hasSetVisible = pcall(function()return type(drawable.SetVisible) == "function"end)
    return ok and call(drawable, hasSetVisible and "SetVisible" or "Show", visible)
end

local function hideImages(images)
    for _, drawable in ipairs(images) do show(drawable, false) end
end

local function place(drawable, parent, x, y, width, height)
    return call(drawable, "RemoveAllAnchors")
        and call(drawable, "SetExtent", width, height)
        and call(drawable, "AddAnchor", "TOPLEFT", parent, x, y)
end

function Skin.new()
    local self = {}
    local atlasChecked, unavailable = false, false

    local function image(parent, images, alpha)
        if unavailable then return nil end
        local ok, drawable = pcall(function()return parent:CreateImageDrawable(ATLAS, "background")end)
        if ok and drawable then
            images[#images+1] = drawable
            if show(drawable, false) and call(drawable, "SetTexture", ATLAS) then
                if not atlasChecked then
                    local checked, width, height = pcall(function()return drawable:GetTextureSize()end)
                    if checked and type(width) == "number" and type(height) == "number"
                        and (width ~= 512 or height ~= 256) then
                        unavailable = true
                        return nil
                    end
                    atlasChecked = true
                end
                if call(drawable, "SetColor", 1, 1, 1, alpha or 1) then return drawable end
            end
        end
        unavailable = true
        return nil
    end

    function self:frame(parent, width, height, headerHeight, crest)
        if unavailable or width <= 32 or height <= 32 then return false end
        local images = {}
        local function tile(sx, sy, sw, sh, x, y, w, h, alpha)
            local drawable = image(parent, images, alpha)
            return drawable and call(drawable, "SetCoords", sx, sy, sw, sh)
                and place(drawable, parent, x, y, w, h)
        end

        local sourceX, sourceY = {280,296,328}, {8,24,56}
        local targetX, targetY = {0,16,width-16}, {0,16,height-16}
        local sourceSize = {16,32,16}
        local targetWidth, targetHeight = {16,width-32,16}, {16,height-32,16}
        for row=1,3 do
            for column=1,3 do
                if not tile(sourceX[column], sourceY[row], sourceSize[column], sourceSize[row],
                    targetX[column], targetY[row], targetWidth[column], targetHeight[row]) then
                    hideImages(images)
                    return false
                end
            end
        end

        if headerHeight and headerHeight > 6 then
            local h = headerHeight - 6
            local headerReady = tile(8,8,8,76,6,6,8,h)
                and tile(16,8,240,76,14,6,width-28,h)
                and tile(256,8,8,76,width-14,6,8,h)
            if crest and width >= 600 and headerHeight >= 70 then
                headerReady = headerReady and tile(8,204,40,44,18,15,40,44)
                    and tile(8,108,210,75,width-480,-1,210,75,0.38)
            end
            if not headerReady then
                hideImages(images)
                return false
            end
        end
        for _, drawable in ipairs(images) do
            if not show(drawable, true) then
                hideImages(images)
                return false
            end
        end
        -- Reuse the nine slices when short lists replace long ones.
        return true,function(h)
            if h==height or h<32 then return end
            height=h
            for i=1,3 do
                place(images[3+i],parent,targetX[i],16,targetWidth[i],h-32)
                place(images[6+i],parent,targetX[i],h-16,targetWidth[i],16)
            end
        end
    end

    function self:button(parent, width, height)
        if unavailable or width <= 16 or height <= 0 then return nil end
        local images = {}
        for _=1,3 do
            if not image(parent, images) then
                hideImages(images)
                return nil
            end
        end

        local lastState, lastWidth, lastHeight
        local failed = false
        return function(state, nextWidth, nextHeight)
            if failed then return false end
            local index = buttonStates[state] or buttonStates.neutral
            local w = nextWidth or lastWidth or width
            local h = nextHeight or lastHeight or height
            if w <= 16 or h <= 0 then
                hideImages(images)
                failed = true
                return false
            end
            local resize = w ~= lastWidth or h ~= lastHeight
            if not resize and index == lastState then return true end

            local sx = 296 + (index % 2)*112
            local sy = 88 + math.floor(index/2)*44
            local offsets, cropWidths = {0,8,88}, {8,80,8}
            local x, widths = {0,8,w-8}, {8,w-16,8}
            for i, drawable in ipairs(images) do
                if (index ~= lastState and not call(drawable, "SetCoords", sx+offsets[i], sy, cropWidths[i], 28))
                    or (resize and not place(drawable, parent, x[i], 0, widths[i], h))
                    or (lastState == nil and not show(drawable, true)) then
                    hideImages(images)
                    failed = true
                    return false
                end
            end
            lastState, lastWidth, lastHeight = index, w, h
            return true
        end
    end

    return self
end

return Skin
