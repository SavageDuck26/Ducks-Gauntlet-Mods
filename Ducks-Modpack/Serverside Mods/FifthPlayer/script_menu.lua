-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: FifthPlayer, part 8 -- the in-game lists and popups that stop at four players.
--
--   The protos are edited before the engine builds them, so no engine code is replaced:
--     kick list     gui/kick_menu_ui.lua has four rows for every peer and invite (kick_menu.lua:118)
--     Drop In       ScreenIngameMain.setup_widget:92 counts player ENTITIES, not party members
--     portal popup  EndlessClient's portal_unlocked_player_name_1..4 labels
--     floor end     screen_floor_end_ui's position/info columns 1-4
-- =================================================================================================

local MOD_NAME, _ = Mods.init_mod()

local VANILLA_ROWS = 4
local VANILLA_ROW_HEIGHT = 60
local VANILLA_SPACING = 5
local COMPACT_ROW_HEIGHT = 44
local COMPACT_SPACING = 3
local PANEL_MIN_HEIGHT = 305
local SLOTS_TOP = 30
local PANEL_BOTTOM_PADDING = 25
local BAR_GAP = 53

local function log(fmt, ...)
    local message = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)

    local mods = rawget(_G, "Mods")

    if type(mods) == "table" and type(mods.log) == "function" then
        mods.log("INFO", message)
    end

    print("[" .. MOD_NAME .. "] " .. message)
end

-- The kick menu and the host's in-game menu are host UI. AddUtility owns the answer:
-- _G.is_host_ducks_mods (AddUtility script_main.lua:6-16), always present, refreshed from the lobby.
local function is_host()
    return rawget(_G, "is_host_ducks_mods") == true
end

-- The GUI files return plain protos: load_widget_at clones one and load_proto gets the clone.
local function find_by_id(proto, id)
    if type(proto) ~= "table" then
        return nil
    end

    if proto.id == id then
        return proto
    end

    for _, child in ipairs(proto.children or {}) do
        local found = find_by_id(child, id)

        if found then
            return found
        end
    end
end

local function find_parent_of(proto, target)
    for _, child in ipairs(type(proto) == "table" and proto.children or {}) do
        if child == target then
            return proto
        end

        local found = find_parent_of(child, target)

        if found then
            return found
        end
    end
end

local function find_bg(proto, image)
    if type(proto) ~= "table" then
        return nil
    end

    if proto.bg_img == image then
        return proto
    end

    for _, child in ipairs(proto.children or {}) do
        local found = find_bg(child, image)

        if found then
            return found
        end
    end
end

-- The back/select strip is the root's centred container that the shipped file places at
-- "center + 205" (gui/kick_menu_ui.lua:64-77). Its position is the marker the resize follows.
local function find_bottom_bar(proto)
    if type(proto) ~= "table" then
        return nil
    end

    local position = proto.position

    if proto.type == "container" and type(position) == "table" and position[1] == "center"
        and position[2] == "center + 205" and type(proto.children) == "table" then
        return proto
    end

    for _, child in ipairs(proto.children or {}) do
        local found = find_bottom_bar(child)

        if found then
            return found
        end
    end
end

-- One row per entry kick_get_slots can return: every peer the local client knows, plus every
-- whitelisted invite that is not connected yet. The engine's GUI only has four rows, so this is also
-- the number of rows the popup needs.
local function kick_row_count()
    local client = rawget(_G, "NetworkClient")

    if type(client) ~= "table" or type(client.peers_iterator) ~= "function" then
        return VANILLA_ROWS
    end

    local seen = {}
    local count = 0

    for _, peer_id in client:peers_iterator() do
        if not seen[peer_id] then
            seen[peer_id] = true
            count = count + 1
        end
    end

    local host = rawget(_G, "NetworkHost")

    if type(host) == "table" and type(host.whitelist_iterator) == "function" then
        for peer_id in host:whitelist_iterator() do
            if not seen[peer_id] then
                seen[peer_id] = true
                count = count + 1
            end
        end
    end

    local fifth_player = rawget(_G, "FifthPlayer")
    local max_rows = type(fifth_player) == "table" and fifth_player.SLOTS or 8

    return math.min(math.max(count, VANILLA_ROWS), max_rows)
end

-- gui/kick_slot_ui.lua hardcodes a 60-point black background and a 48-point name box inside each
-- row. Compact rows have to bring those down too, or they draw past the row and cover the next one.
local function fit_kick_row(row, height)
    if type(row) ~= "table" then
        return
    end

    if type(row.size) == "table" then
        row.size[2] = height
    end

    local background = find_bg(row, "black")

    if type(background) == "table" and type(background.size) == "table" then
        background.size[2] = height
    end

    local name = find_by_id(row, "name")

    if type(name) == "table" and type(name.size) == "table" and type(name.size[2]) == "number" then
        -- The name box sits inside the button, which is five points shorter than the row.
        name.size[2] = math.min(name.size[2], height - 5)
    end
end

local function expand_kick_menu(proto)
    local slots = find_by_id(proto, "slots")
    local existing = type(slots) == "table" and type(slots.children) == "table" and #slots.children or 0

    if existing == 0 then
        return
    end

    local rows = kick_row_count()

    if rows <= existing then
        return
    end

    -- Five rows still fit the shipped 60-point row. From six on the popup would run past the screen,
    -- so the rows tighten and the panel grows by the exact amount the extra rows need.
    local compact = rows > 5
    local row_height = compact and COMPACT_ROW_HEIGHT or VANILLA_ROW_HEIGHT
    local spacing = compact and COMPACT_SPACING or VANILLA_SPACING
    local template = slots.children[existing]

    for i = 1, existing do
        local child = slots.children[i]

        if type(child) == "table" then
            fit_kick_row(child, row_height)
        end
    end

    for i = existing + 1, rows do
        local child = table.clone(template)

        fit_kick_row(child, row_height)

        slots.children[i] = child
    end

    slots.spacing = spacing

    local content_height = rows * row_height + (rows - 1) * spacing

    if type(slots.size) == "table" then
        slots.size[2] = content_height
    else
        slots.size = { 620, content_height }
    end

    local panel = find_parent_of(proto, slots)
    local panel_height = math.max(PANEL_MIN_HEIGHT, SLOTS_TOP + content_height + PANEL_BOTTOM_PADDING)

    if type(panel) == "table" and type(panel.size) == "table" then
        panel.size[2] = panel_height
    end

    local stone = find_bg(proto, "menu_standard_background_stone")

    if type(stone) == "table" and type(stone.size) == "table" then
        stone.size[2] = panel_height
    end

    local bar = find_bottom_bar(proto)

    if type(bar) == "table" and type(bar.position) == "table" then
        bar.position[2] = "center + " .. math.floor(panel_height / 2 + BAR_GAP)
    end

    log("kick menu: %d row(s) for the current peer list", rows)
end

-- One row per kick_get_slots entry (peers + pending invites), compacted past the vanilla four,
-- with the panel, slots box and bottom bar resized around them.
local function clone_with_index(proto, index)
    local copy = table.clone(proto)

    local function rename(node)
        if type(node) ~= "table" then
            return
        end

        if type(node.id) == "string" and node.id:sub(-2) == "_4" then
            node.id = node.id:sub(1, -2) .. tostring(index)
        end

        for _, child in ipairs(node.children or {}) do
            rename(child)
        end
    end

    rename(copy)

    return copy
end

local function expand_floor_end_ui(proto)
    local positions = find_by_id(proto, "positions_container")
    local infos = find_by_id(proto, "info_positions_container")
    local last_position = find_by_id(proto, "position_4")
    local last_info = find_by_id(proto, "position_info_4")

    if type(positions) ~= "table" or type(infos) ~= "table"
        or type(positions.children) ~= "table" or type(infos.children) ~= "table"
        or type(last_position) ~= "table" or type(last_info) ~= "table" then
        return
    end

    if find_by_id(proto, "position_5") ~= nil then
        return
    end

    local fifth_player = rawget(_G, "FifthPlayer")
    local slots = type(fifth_player) == "table" and fifth_player.SLOTS or 8

    for i = 5, slots do
        positions.children[#positions.children + 1] = clone_with_index(last_position, i)
        infos.children[#infos.children + 1] = clone_with_index(last_info, i)
    end

    log("floor-end results: player columns extended to %d", slots)
end

-- ScreenIngameMain.setup_widget:92 gates "Drop In" on PlayerManager's ENTITY count, which
-- includes players outside the party; ask the party instead (mirror size on a client).
local function expand_endless_ui(proto)
    if find_by_id(proto, "portal_unlocked_player_name_5") ~= nil then
        return
    end

    local last = find_by_id(proto, "portal_unlocked_player_name_4")

    if type(last) ~= "table" then
        return
    end

    local parent = find_parent_of(proto, last)
    local panel = find_by_id(proto, "portal_unlocked_text")

    if type(parent) ~= "table" or type(parent.children) ~= "table" then
        return
    end

    local fifth_player = rawget(_G, "FifthPlayer")
    local slots = type(fifth_player) == "table" and fifth_player.SLOTS or 8

    -- The shipped rows are at top + 40/70/100/130 in 30-point steps.
    for i = 5, slots do
        local label = table.clone(last)

        label.id = "portal_unlocked_player_name_" .. i

        if type(label.position) == "table" then
            label.position[2] = "top + " .. (130 + (i - 4) * 30)
        end

        parent.children[#parent.children + 1] = label
    end

    -- Vanilla: a 100-high label stack centred in a 320-high plate -> its top is top + 100. Pin it
    -- there and grow the plate by the 100 points the four extra 30-point rows need.
    if type(parent.position) == "table" then
        parent.position[2] = "top + 100"
    end

    if type(panel) == "table" and type(panel.size) == "table" then
        panel.size[2] = math.max(panel.size[2] or 0, 420)
    end

    log("endless portal popup: player-name rows extended to %d", slots)
end

Mods.hook:set_object_path("GUI", "load_proto", function(orig, self, proto, parent, ...)
    if type(proto) == "table" then
        if proto.id == "kick_menu_ui" then
            if is_host() then
                expand_kick_menu(proto)
            end
        elseif proto.id == "endless_ui" then
            expand_endless_ui(proto)
        elseif proto.id == "screen_floor_end_ui" then
            expand_floor_end_ui(proto)
        end
    end

    return orig(self, proto, parent, ...)
end, MOD_NAME .. ".GUI.load_proto", MOD_NAME)

-- The portal popup and the floor-end screen only have name/column widgets 1-4; grow both protos
-- to FifthPlayer.SLOTS and rename the nested ids per column.
local function board_has_room()
    local fifth_player = rawget(_G, "FifthPlayer")
    local slots = type(fifth_player) == "table" and fifth_player.SLOTS or 8

    if is_host() and type(fifth_player) == "table" and type(fifth_player.has_party_room) == "function" then
        return fifth_player.has_party_room()
    end

    local manager = rawget(_G, "PartyManager")
    local data = type(manager) == "table" and manager.party_data or nil
    local map = type(data) == "table" and data.players_map or nil

    if type(map) ~= "table" then
        return false
    end

    return table.map_size(map) < slots
end

local drop_in_logged = false

local function keep_drop_in(self, widget)
    local user_name = self and self.user_name
    local keyboard_user = rawget(_G, "INPUT_USER_KEYBOARD_MOUSE")

    if type(user_name) ~= "string" or user_name ~= keyboard_user then
        return
    end

    local game_type = self.app_state and self.app_state.game_type

    if game_type == rawget(_G, "GAME_TYPE_COLOSSEUM") then
        return
    end

    local manager = rawget(_G, "PlayerManager")

    if type(manager) ~= "table" or type(manager.get_player_info_by_controller_name) ~= "function" then
        return
    end

    if manager:get_player_info_by_controller_name(user_name) ~= nil then
        return
    end

    local fifth_player = rawget(_G, "FifthPlayer")

    if type(fifth_player) ~= "table" or not board_has_room() then
        return
    end

    local buttons = widget and type(widget.get) == "function" and widget:get("buttons") or nil

    if type(buttons) ~= "table" or type(buttons.children) ~= "table" then
        return
    end

    for _, child in ipairs(buttons.children) do
        if child.id == "drop_in" then
            return
        end
    end

    if type(buttons.add_child_proto) ~= "function" then
        return
    end

    local child = buttons:add_child_proto({
        id = "drop_in",
        style = "button_list",
        type = "button",
        text = tr("loc_menu_drop_in"),
    }, false)

    if child == nil then
        return
    end

    -- add_child appends; put it where the engine's own list has it (after the divider/control
    -- scheme, before How To Play).
    local children = buttons.children

    for i, other in ipairs(children) do
        if other == child then
            table.remove(children, i)

            break
        end
    end

    local index = #children + 1

    for i, other in ipairs(children) do
        if other.id == "how_to_play" then
            index = i

            break
        end
    end

    table.insert(children, index, child)

    if type(buttons.schedule_layout) == "function" then
        buttons:schedule_layout()
    end

    if not drop_in_logged then
        drop_in_logged = true

        log("in-game menu: the party has room; keeping Drop In available")
    end
end

Mods.hook:set_object_path("ScreenIngameMain", "setup_widget", function(orig, self, widget, ...)
    local result = orig(self, widget, ...)

    keep_drop_in(self, widget)

    return result
end, MOD_NAME .. ".ScreenIngameMain.setup_widget", MOD_NAME)

log("menu patches installed (kick rows follow the peer count, Drop In follows the party)")
