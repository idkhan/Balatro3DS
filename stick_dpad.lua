--- The Circle Pad as a second D-pad.
---
--- Polled once a frame and turned into the same `dpup`/`dpdown`/`dpleft`/`dpright` presses and
--- releases the D-pad sends, so every screen that already navigates on the D-pad navigates on
--- the stick with no changes of its own. The polls that read a held direction directly
--- (`Game:_dpad_horizontal_dir`'s auto-repeat) ask `StickDpad.is_down` as well.
---
--- One direction at a time: the dominant axis wins, so a diagonal push moves the cursor one
--- way rather than two. Hysteresis keeps a stick resting near the threshold from chattering.

local M = {}

--- Deflection (0..1) that starts a press, and the lower one that ends it.
M.PRESS = 0.55
M.RELEASE = 0.35

local BUTTONS = {
    h = { [-1] = "dpleft", [1] = "dpright" },
    v = { [-1] = "dpup", [1] = "dpdown" },
}

local state = { axis = nil, dir = 0 }

--- Which way up is. LÖVE Potion on 3DS passes `hidCircleRead`'s `dy` through unchanged, which
--- is positive upwards (`joystick_ext.cpp`, `GetAxis`); desktop SDL reports positive down.
local function up_is_positive()
    return love and love.system and love.system.getOS and love.system.getOS() == "Horizon"
end

local function current_button()
    return state.axis and BUTTONS[state.axis][state.dir] or nil
end

--- Whether the stick is holding `button` down.
---@param button string
---@return boolean
function M.is_down(button)
    return button ~= nil and current_button() == button
end

--- Forget the held direction without sending a release (a new game, a lost controller).
function M.reset()
    state.axis, state.dir = nil, 0
end

local function sign(v) return v > 0 and 1 or (v < 0 and -1 or 0) end

--- Work out the direction for a stick at (x, y), where y is already positive-down.
---@return string|nil axis, integer dir
function M.resolve(x, y)
    x, y = tonumber(x) or 0, tonumber(y) or 0
    -- Holding: keep the direction while the stick stays past the release line on that axis
    -- and has not swung the other way.
    if state.axis then
        local v = state.axis == "h" and x or y
        if math.abs(v) >= M.RELEASE and sign(v) == state.dir then
            return state.axis, state.dir
        end
    end
    local ax, ay = math.abs(x), math.abs(y)
    if ax < M.PRESS and ay < M.PRESS then return nil, 0 end
    if ax >= ay then return "h", sign(x) end
    return "v", sign(y)
end

--- Poll the stick and send presses and releases for any change.
---@param joystick table|nil the first gamepad
---@param press fun(joystick, button: string)
---@param release fun(joystick, button: string)
function M.update(joystick, press, release)
    local x, y = 0, 0
    if joystick and joystick.isGamepad and joystick:isGamepad() and joystick.getGamepadAxis then
        x = tonumber(joystick:getGamepadAxis("leftx")) or 0
        y = tonumber(joystick:getGamepadAxis("lefty")) or 0
        if up_is_positive() then y = -y end
    end
    local axis, dir = M.resolve(x, y)
    if axis == state.axis and dir == state.dir then return end
    local old = current_button()
    state.axis, state.dir = axis, dir
    local new = current_button()
    if old and release then release(joystick, old) end
    if new and press then press(joystick, new) end
end

return M
