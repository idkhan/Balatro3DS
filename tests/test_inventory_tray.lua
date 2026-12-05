--- The joker and consumable areas are on screen before you own anything.
---
--- The reference builds a CardArea's `area_uibox` unconditionally for joker-type areas -- both
--- rows are `type = 'joker'` (`game.lua:2235-2245`) and neither is in `invisible_area_types` --
--- so the tray marks the slots from the first blind (`cardarea.lua:280-290`). This port drew it
--- only once the area held something, so a fresh run had nothing showing where a joker goes.
local T = require("tests.testlib")
local bootstrap = require("tests.bootstrap")

local suite = T.suite()

--- Every rectangle `TopUI:draw` puts on the top screen.
local function capture_rects(top)
    local rects = {}
    local real = love.graphics.rectangle
    love.graphics.rectangle = function(mode, x, y, w, h, ...)
        rects[#rects + 1] = { mode = mode, x = x, y = y, w = w, h = h }
        return real(mode, x, y, w, h, ...)
    end
    local ok, err = pcall(top.draw, top, "top")
    love.graphics.rectangle = real
    T.assert_true(ok, tostring(err))
    return rects
end

--- A rectangle covering most of `x..x+w` at `y`, in either fill or line mode.
local function covers(rects, x, w, y_lo, y_hi)
    for _, r in ipairs(rects) do
        if r.w and r.h and r.w >= w * 0.8 and r.h >= 40
            and r.x <= x + 8 and r.x + r.w >= x + w - 8
            and r.y >= y_lo and r.y <= y_hi then
            return r
        end
    end
    return nil
end

local function fresh_game()
    bootstrap.load()
    local g = Game()
    _G.G = g
    g:init(4401)
    g.STATE = g.STATES.SELECTING_HAND
    return g, TopUI()
end

suite.test("the joker tray is drawn with nothing in it", function()
    local g, top = fresh_game()
    T.assert_eq(#g.jokers, 0, "a fresh run owns no jokers")

    local dims = g:get_top_inventory_dims()
    local rects = capture_rects(top)
    T.assert_not_nil(covers(rects, 0, dims.joker_panel_w, 20, 200),
        "the empty joker area still marks its slots")
end)

suite.test("the consumable tray is drawn with nothing in it", function()
    local g, top = fresh_game()
    T.assert_eq(#g.consumables, 0, "a fresh run holds no consumables")

    local dims = g:get_top_inventory_dims()
    local rects = capture_rects(top)
    T.assert_not_nil(covers(rects, dims.consumable_panel_x, dims.consumable_panel_w, 20, 200),
        "the empty consumable area still marks its slots")
end)

suite.test("an empty tray is outlined and a full one is filled", function()
    local g, top = fresh_game()
    local dims = g:get_top_inventory_dims()

    local empty = capture_rects(top)
    local empty_tray = covers(empty, 0, dims.joker_panel_w, 20, 200)
    T.assert_not_nil(empty_tray)

    T.assert_true(g:add_joker_by_def("j_joker"), "own a joker")
    local full = capture_rects(top)
    local full_tray = covers(full, 0, dims.joker_panel_w, 20, 200)
    T.assert_not_nil(full_tray, "the tray is still there once it holds something")

    -- The empty tray draws an outline pass the occupied one does not. Matched on the tray's
    -- own box, since plenty of other things on this screen are also stroked rectangles.
    local function outlines_tray(rects, tray)
        for _, r in ipairs(rects) do
            if r.mode == "line"
                and math.abs(r.w - tray.w) < 2 and math.abs(r.h - tray.h) < 2
                and math.abs(r.y - tray.y) < 2 then
                return true
            end
        end
        return false
    end
    T.assert_true(outlines_tray(empty, empty_tray), "empty is outlined")
    T.assert_false(outlines_tray(full, full_tray), "occupied is not")
end)

suite.test("the tray stays put when the row is pulled to the bottom screen", function()
    local g, top = fresh_game()
    local dims = g:get_top_inventory_dims()

    g.jokers_on_bottom = true
    local rects = capture_rects(top)
    T.assert_not_nil(covers(rects, 0, dims.joker_panel_w, 20, 200),
        "the joker slots are still marked while the row is down on the playfield")

    -- The consumable row is the one that hides its tray when pulled down, because the whole
    -- area moves rather than just its cards.
    g.consumables_on_bottom = true
    local down = capture_rects(top)
    T.assert_eq(covers(down, dims.consumable_panel_x, dims.consumable_panel_w, 20, 200), nil,
        "the consumable tray goes with it")
end)


--- Every slot count ("1/5", "0/2") the top screen draws, with the face it was drawn in.
local function capture_counts(top)
    local TextCache = require("text_cache")
    local counts = {}
    local real = TextCache.printf
    TextCache.printf = function(text, x, y, limit, align)
        if tostring(text):match("^%d+/%d+$") then
            counts[#counts + 1] = { text = text, y = y, font = love.graphics.getFont() }
        end
        return real(text, x, y, limit, align)
    end
    local ok, err = pcall(top.draw, top, "top")
    TextCache.printf = real
    T.assert_true(ok, tostring(err))
    return counts
end

suite.test("slot counts use the label face and step down to stay clear of the screen edge", function()
    local Fonts = require("fonts")
    local g, top = fresh_game()
    -- The hardware faces: under the shared profile LABEL is SMALL's size, so nothing steps down.
    g.FONTS.PIXEL = Fonts.build("native")
    T.assert_true(g:add_joker_by_def("j_joker"), "own a joker")

    local plain = capture_counts(top)
    T.assert_eq(#plain, 2, "a joker count and a consumable count")
    T.assert_eq(plain[1].font, g.FONTS.PIXEL.LABEL, "the count has room for the label face")

    -- Joker readouts hang under the cards and push the counts towards the bottom edge.
    g.SETTINGS.JOKER_DISPLAY = true
    local pushed = capture_counts(top)
    T.assert_eq(#pushed, 2)
    T.assert_true(pushed[1].y > plain[1].y, "the readouts take the room under the tray")
    for _, c in ipairs(pushed) do
        local ink_top, ink_h = Fonts.ink(g, c.font)
        -- Letters end at least 2 px above the 240 px screen's bottom edge, not on it.
        T.assert_true(c.y + ink_top + ink_h <= 238,
            c.text .. "'s letters end at row " .. (c.y + ink_top + ink_h - 1))
    end
end)

--- #102: with the buttons driving, each top-screen row shows the shoulder button that brings it
--- down, in its outer corner; on touch, or with nothing in the row, it shows nothing.
suite.test("the top rows carry their L and R pips while the buttons drive", function()
    local g, top = fresh_game()
    T.assert_true(g:add_joker_by_def("j_joker"))
    T.assert_true(g:add_consumable("tarot_fool") ~= false)
    if g.layout_consumables then g:layout_consumables() end
    local drawn = {}
    local real = g.draw_button_pip
    g.draw_button_pip = function(self, button, x, y, size)
        drawn[#drawn + 1] = { button = button, x = x, y = y }
        return true
    end
    local focus = g.gamepad_focus_visible
    local ok, err = pcall(function()
        g.gamepad_focus_visible = function() return false end
        top:draw("top")
        T.assert_eq(#drawn, 0, "no pips on touch")
        g.gamepad_focus_visible = function() return true end
        top:draw("top")
    end)
    g.draw_button_pip, g.gamepad_focus_visible = real, focus
    if not ok then error(err, 0) end
    local by = {}
    for _, d in ipairs(drawn) do by[d.button] = d end
    local l = by[g:get_button_for_role("shoulder_l")]
    local r = by[g:get_button_for_role("shoulder_r")]
    T.assert_not_nil(l, "L on the Joker row")
    T.assert_not_nil(r, "R on the consumable row")
    local dims = g:get_top_inventory_dims()
    T.assert_true(l.x < dims.joker_panel_w * 0.25, "L sits at the Joker row's left corner")
    T.assert_true(r.x > dims.consumable_panel_x + dims.consumable_panel_w * 0.5,
        "R sits at the consumable row's right corner")
end)

return suite
