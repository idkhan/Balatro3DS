--- GitHub issues #98-#105.
local T = require("tests.testlib")
local bootstrap = require("tests.bootstrap")

local suite = T.suite()

bootstrap.load()

--- Play every card in `cards` to the end of its scoring sequence and return the round score.
local function play_all(seed, cards, jokers, boss)
    local g = bootstrap.new_game(seed)
    local old_top = _G.Top
    _G.Top = { addPopup = function() end }
    local hand = Hand(g)
    g.hand = hand
    for _, cd in ipairs(cards) do hand:add_card(cd) end
    for _, id in ipairs(jokers or {}) do g:add_joker_by_def(id) end
    g.STATE = g.STATES.SELECTING_HAND
    if boss then g.get_active_boss_blind_id = function() return boss end end
    for _, node in ipairs(hand.card_nodes) do hand:toggle_selection(node) end
    local ok, err = pcall(function()
        hand:play_selected()
        for _ = 1, 10000 do
            if not hand._play_sequence then break end
            hand:update(1 / 60)
            -- Joker beats run off the game's own clock.
            g:_update_joker_emit_queue(1 / 60)
        end
    end)
    _G.Top = old_top
    if not ok then error(err, 0) end
    T.assert_nil(hand._play_sequence, "the hand finished scoring")
    return tonumber(g.round_score) or 0
end

--- #98. `poker_hands` is built from every played card (`get_poker_hand_info(G.play.cards)`),
--- debuffed or not, and a Four of a Kind contains a Three of a Kind and a Pair
--- (`misc_functions.lua:509-519`).
suite.test("#98 Duo and Trio count debuffed cards in a Four of a Kind", function()
    local quads = function()
        return { { rank = 9, suit = "Clubs" }, { rank = 9, suit = "Clubs" },
            { rank = 9, suit = "Clubs" }, { rank = 9, suit = "Hearts" } }
    end
    local plain = play_all(9801, quads(), {}, "bl_club")
    local boosted = play_all(9801, quads(), { "j_duo", "j_trio" }, "bl_club")
    T.assert_true(plain > 0)
    T.assert_eq(boosted, plain * 6, "X2 from The Duo and X3 from The Trio, with three Clubs debuffed")
end)

--- #99. Canio asks `is_face()`, which Pareidolia makes true of every card.
suite.test("#99 Canio counts a non-face card destroyed while Pareidolia is held", function()
    local g = bootstrap.new_game(9901)
    g.jokers = {}
    g:add_joker_by_def("j_pareidolia")
    g:add_joker_by_def("j_canio")
    local canio
    for _, j in ipairs(g.jokers) do
        if j.def and j.def.id == "j_canio" then canio = j end
    end
    local before = tonumber(canio.stored_xmult) or 1
    JokerEffects.get(canio).apply_effect(canio, { event_name = "on_destroy",
        destroyed_cards = { { rank = 4, suit = "Clubs" } }, VT = canio.VT })
    T.assert_eq(canio.stored_xmult, before + 1, "the Four of Clubs counts as a face")

    g.jokers = { canio }
    JokerEffects.get(canio).apply_effect(canio, { event_name = "on_destroy",
        destroyed_cards = { { rank = 4, suit = "Clubs" } }, VT = canio.VT })
    T.assert_eq(canio.stored_xmult, before + 1, "and does not without Pareidolia")
end)

--- #101 / #105. A Straight Flush of 10-A is shown as a Royal Flush (`state_events.lua:557-565`),
--- and discarding one unlocks Brainstorm (`common_events.lua:1570-1581`).
local function select_cards(g, cards)
    local hand = Hand(g)
    g.hand = hand
    for _, cd in ipairs(cards) do hand:add_card(cd) end
    for _, node in ipairs(hand.card_nodes) do hand:toggle_selection(node) end
    return hand
end

local function royal()
    local out = {}
    for r = 10, 14 do out[#out + 1] = { rank = r, suit = "Spades" } end
    return out
end

suite.test("#101 a 10-to-Ace Straight Flush reads as a Royal Flush", function()
    local g = bootstrap.new_game(10101)
    g.jokers = {}
    select_cards(g, royal())
    T.assert_eq(g.handlist[g.selectedHand], "Straight Flush", "it still scores as a Straight Flush")
    T.assert_true(g.selectedHandRoyal == true, "but is named a Royal Flush")

    local nine_high = {}
    for r = 9, 13 do nine_high[#nine_high + 1] = { rank = r, suit = "Spades" } end
    select_cards(g, nine_high)
    T.assert_eq(g.handlist[g.selectedHand], "Straight Flush")
    T.assert_false(g.selectedHandRoyal == true, "9 to King is an ordinary Straight Flush")
end)

suite.test("#105 discarding a Royal Flush unlocks Brainstorm", function()
    local g = bootstrap.new_game(10501)
    g._pending_deck_id = "b_red"
    g._pending_stake_id = "stake_white"
    g:start_run_from_main_menu()
    g.is_joker_unlocked = function() return false end
    g.jokers = {}
    local unlocked = {}
    g.check_unlock = function(self, kind, data)
        for _, id in ipairs(JokerUnlocks.evaluate(self, kind, data)) do unlocked[id] = true end
    end
    local hand = select_cards(g, royal())
    g.discards = 3
    hand:discard_selected()
    T.assert_true(unlocked.j_brainstorm == true, "Brainstorm unlocks")

    unlocked = {}
    local nine_high = {}
    for r = 9, 13 do nine_high[#nine_high + 1] = { rank = r, suit = "Spades" } end
    hand = select_cards(g, nine_high)
    hand:discard_selected()
    T.assert_nil(unlocked.j_brainstorm, "a 9-high Straight Flush does not")
end)

--- #103. The Circle Pad sends the D-pad's own presses, one direction at a time.
suite.test("#103 the Circle Pad drives the D-pad", function()
    local StickDpad = require("stick_dpad")
    StickDpad.reset()
    local events = {}
    local press = function(_, b) events[#events + 1] = "+" .. b end
    local release = function(_, b) events[#events + 1] = "-" .. b end
    local x, y = 0, 0
    local joy = {
        isGamepad = function() return true end,
        getGamepadAxis = function(_, axis) return axis == "leftx" and x or y end,
    }
    local function poll(nx, ny) x, y = nx, ny; StickDpad.update(joy, press, release) end

    poll(0.9, 0)
    T.assert_eq(events[1], "+dpright")
    T.assert_true(StickDpad.is_down("dpright"))
    poll(0.45, 0)
    T.assert_eq(#events, 1, "easing off but past the release line keeps it held")
    poll(0.1, 0)
    T.assert_eq(events[2], "-dpright")
    -- The stub reports the 3DS, where `lefty` is positive upwards.
    poll(0, 0.9)
    T.assert_eq(events[3], "+dpup")
    poll(0.6, 0.8)
    T.assert_eq(#events, 3, "a diagonal stays on the axis already held")
    poll(0, -0.9)
    T.assert_eq(events[4], "-dpup")
    T.assert_eq(events[5], "+dpdown")
    poll(0, 0)
    StickDpad.reset()
end)

--- #100. A texture load that fails is retried once after a full collection, which finalises
--- textures nothing references any more; a missing file is not.
suite.test("#100 a failed texture load is retried after a collection", function()
    local ImageLoad = require("image_load")
    local real, real_info = love.graphics.newImage, love.filesystem.getInfo
    local present = "resources/textures/1x/chips.png"
    local calls = 0
    love.graphics.newImage = function(path, ...)
        calls = calls + 1
        -- Both forms of the first attempt fail, as a full heap would.
        if calls <= 2 then error("out of linear memory") end
        return real(path, ...)
    end
    -- The stub's filesystem is in memory; report the sheet as present and nothing else.
    love.filesystem.getInfo = function(path) return path == present and { type = "file" } or nil end
    local before = ImageLoad.reclaims
    local ok, img = pcall(ImageLoad.new_image, present, { mipmaps = false })
    love.graphics.newImage = real
    if not ok then love.filesystem.getInfo = real_info; error(img, 0) end
    T.assert_not_nil(img, "the retry loads it")
    T.assert_eq(ImageLoad.reclaims, before + 1)

    love.graphics.newImage = function() error("cannot open file") end
    local missing = ImageLoad.new_image("resources/textures/1x/does_not_exist.png")
    love.graphics.newImage, love.filesystem.getInfo = real, real_info
    T.assert_nil(missing)
    T.assert_eq(ImageLoad.reclaims, before + 1, "a file that is not there costs no collection")
end)

return suite
