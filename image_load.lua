--- Texture loading that survives a full linear heap once.
---
--- Lua's collector only sees the few bytes of an Image or Quad handle, not the texture behind
--- it, so a dropped image that nobody `release()`d can pin megabytes of linear memory until a
--- cycle happens to finalise it -- and `Game:update` paces the collector to avoid full cycles.
--- On an Old 3DS that is enough for the next large sheet to fail after a run ends: the menu
--- backdrop, the title card, then run art. A failed load is rare, so it is worth
--- one full collection (~24 ms) to finalise whatever is unreachable before giving up.

local M = {}

local function try_new_image(path, options)
    local ok, img = pcall(love.graphics.newImage, path, options or {})
    if ok then return img, nil end
    local err = img
    -- Some paths reject the options table; the bare call is the long-standing fallback.
    if options then
        ok, img = pcall(love.graphics.newImage, path, {})
        if ok then return img, nil end
        err = img
    end
    return nil, err
end

--- How many loads have needed the reclaiming retry, for diagnostics and tests.
M.reclaims = 0

--- Load `path` as an Image. On failure, run a full collection and try once more.
---@param path string
---@param options table|nil passed to `love.graphics.newImage`
---@return userdata|nil image, string|nil error
function M.new_image(path, options)
    if not (love and love.graphics and love.graphics.newImage) then
        return nil, "no graphics module"
    end
    local img, err = try_new_image(path, options)
    if img then return img, nil end
    -- A file that is not there will not appear after a collection.
    local fs = love.filesystem
    if fs and fs.getInfo and not fs.getInfo(path) then return nil, tostring(err) end
    M.reclaims = M.reclaims + 1
    collectgarbage("collect")
    img, err = try_new_image(path, options)
    if img then return img, nil end
    return nil, tostring(err)
end

return M
