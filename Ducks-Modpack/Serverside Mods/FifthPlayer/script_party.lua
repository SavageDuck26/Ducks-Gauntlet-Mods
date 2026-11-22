-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: FifthPlayer, part 2 -- party array guards.
--
--   The replicated party object's players/types arrays are 4 wide in its binary layout: widening them
--   from Lua overran the layout (it read back as raw memory), so the virtual slots live in
--   script_party_slot.lua. What is left here guards the handlers that index those arrays.
-- =================================================================================================


local MOD_NAME, _ = Mods.init_mod()

local SLOTS = 8

-- OFF, and it stays off: growing the arrays overran the object's field layout (it read back as raw
-- memory), so virtual slots live in script_party_slot.lua. Left as a switch because it is the
-- one change that touches the replicated object.
local GROW_PARTY_ARRAY = false

local function log(fmt, ...)
    local message = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)

    local mods = rawget(_G, "Mods")

    if type(mods) == "table" and type(mods.log) == "function" then
        mods.log("INFO", message)
    end

    print("[" .. MOD_NAME .. "] " .. message)
end

local function grow(array, filler, label)
    if type(array) ~= "table" then
        return 0
    end

    local added = 0

    for i = #array + 1, SLOTS do
        array[i] = filler
        added = added + 1
    end

    if added > 0 then
        log("grew party %s from %d to %d", label, #array - added, #array)
    end

    return added
end

-- create_game_object is called with a dot (party_lead_manager.lua:47), so the first argument is
-- the session, not the GameSession table.
local function is_host()
    return rawget(_G, "is_host_ducks_mods") == true
end

Mods.hook:set_object_path("GameSession", "create_game_object", function(orig, session, type_name, fields, ...)
    if not is_host() then
        return orig(session, type_name, fields, ...)
    end

    if GROW_PARTY_ARRAY and type_name == "party" and type(fields) == "table" then
        grow(fields.players, INVALID_GAME_OBJECT_ID, "players")
        grow(fields.types, 0, "types")
    end

    return orig(session, type_name, fields, ...)
end, MOD_NAME .. ".GameSession.create_game_object", MOD_NAME)

-- `fields.players` is the very table stored in party_data, so the local length proves nothing:
-- the game object's own copy is what PartyManager and add_player read.
Mods.hook:set_object_path("PartyLeadManager", "setup", function(orig, self, ...)
    if not is_host() then
        return orig(self, ...)
    end

    local result = orig(self, ...)

    local party_data = self and self.party_data

    if type(party_data) ~= "table" or type(party_data.players) ~= "table" then
        return result
    end

    local handler = self.network_session_handler
    local session = handler and type(handler.get_network_session) == "function"
        and handler:get_network_session() or nil

    if not session or not self.party_id then
        return result
    end

    local function replicated_slots()
        local field = GameSession.game_object_field(session, self.party_id, "players")

        return type(field) == "table" and #field or -1
    end

    local slots = replicated_slots()

    log("party array: local=%d replicated=%d (growth=%s)", #party_data.players, slots,
        tostring(GROW_PARTY_ARRAY))

    -- Only ever write to the object when the growth is switched on. With it off this is the vanilla
    -- 4-slot object and there is nothing to push -- and writing to it is the path that overran the
    -- field layout in the first place.
    if GROW_PARTY_ARRAY and slots ~= -1 and slots < SLOTS then
        GameSession.set_game_object_field(session, self.party_id, "players", party_data.players)
        GameSession.set_game_object_field(session, self.party_id, "types", party_data.players_type)

        log("re-pushed the party array: now %d slots (if it is still short, the replicated schema is the limit)",
            replicated_slots())
    end

    return result
end, MOD_NAME .. ".PartyLeadManager.setup", MOD_NAME)

-- The tail of PartyManager.update (:93-106) is a hardcoded for 1,4 that feeds the voice widgets.
Mods.hook:set_object_path("PartyManager", "update", function(orig, self, dt, ...)
    if not is_host() then
        return orig(self, dt, ...)
    end

    local result = orig(self, dt, ...)

    local party_data = self and self.party_data

    if type(party_data) ~= "table" or type(party_data.players) ~= "table" then
        return result
    end

    local voice = rawget(_G, "VoiceWidgetManager")

    if type(voice) ~= "table" or type(voice.set_id) ~= "function" then
        return result
    end

    -- Bounded on purpose: this runs every frame, and a party array that has been overrun reads back
    -- with tens of thousands of entries (see GROW_PARTY_ARRAY above), which would make this loop the
    -- frame cost. A real party never has more than SLOTS members.
    local count = #party_data.players

    if count > SLOTS then
        count = SLOTS
    end

    for i = 5, count do
        local widgets = voice.widgets_lookup and voice.widgets_lookup[i]
        local has_widget = type(widgets) == "table" and widgets.name ~= nil

        if has_widget then
            local go_id = party_data.players[i]
            local player_info = go_id ~= INVALID_GAME_OBJECT_ID
                and PlayerManager and PlayerManager:get_player_info(go_id) or nil

            voice:set_id(i, player_info and player_info.name or nil)
        end
    end

    return result
end, MOD_NAME .. ".PartyManager.update", MOD_NAME)

-- game_server.lua:368-386 assigns avatar_lookup[types[i]] unguarded: an unknown id is "table index
-- is nil". The array only feeds the lobby mask, so zeroing it is safe.
local TYPES_SCAN_LIMIT = 8
local guard_logs = 0
local MAX_GUARD_LOGS = 3

Mods.hook:set_object_path("GameServer", "on_party_changed", function(orig, self, players, players_map, players_type, players_count, ...)
    if not is_host() then
        return orig(self, players, players_map, players_type, players_count, ...)
    end

    local avatars = rawget(_G, "AvatarSettings")

    if type(players_type) == "table" and type(avatars) == "table" and type(avatars.avatar_lookup) == "table" then
        local length = #players_type
        local scan = length < TYPES_SCAN_LIMIT and length or TYPES_SCAN_LIMIT
        local zeroed = 0

        for i = 1, scan do
            local value = players_type[i]

            if value ~= 0 and (type(value) ~= "number" or avatars.avatar_lookup[value] == nil) then
                zeroed = zeroed + 1
                players_type[i] = 0
            end
        end

        if guard_logs < MAX_GUARD_LOGS and (zeroed > 0 or length > TYPES_SCAN_LIMIT) then
            guard_logs = guard_logs + 1

            log("on_party_changed: count=%s types_len=%d zeroed=%d%s", tostring(players_count),
                length, zeroed,
                length > TYPES_SCAN_LIMIT and " -- array is longer than any sane slot count; field layout overrun"
                    or "")
        end
    end

    return orig(self, players, players_map, players_type, players_count, ...)
end, MOD_NAME .. ".GameServer.on_party_changed", MOD_NAME)

-- assign_player_type writes players_type[get_player_index(go_id)] with neither value checked, so
-- a player with no slot, or an unknown hero, raises or punches a hole in the array. Skip it.
Mods.hook:set_object_path("PartyLeadManager", "assign_player_type", function(orig, self, player_go_id, avatar_type, ...)
    if not is_host() then
        return orig(self, player_go_id, avatar_type, ...)
    end

    local avatars = rawget(_G, "AvatarSettings")
    local index = type(self.get_player_index) == "function" and self:get_player_index(player_go_id) or nil
    local avatar_id = type(avatars) == "table" and type(avatars.avatar_lookup) == "table"
        and avatars.avatar_lookup[avatar_type] or nil

    log("assign_player_type: go_id=%s slot=%s hero=%s -> id=%s", tostring(player_go_id),
        tostring(index), tostring(avatar_type), tostring(avatar_id))

    if index == nil then
        log("assign_player_type: that player has no party slot; skipping the write instead of raising")

        return
    end

    if avatar_id == nil then
        -- Writing nil would punch a hole in the array; leave the slot alone instead.
        log("assign_player_type: '%s' is not a known hero; leaving slot %s alone",
            tostring(avatar_type), tostring(index))

        return
    end

    return orig(self, player_go_id, avatar_type, ...)
end, MOD_NAME .. ".PartyLeadManager.assign_player_type", MOD_NAME)

log("party array patched for %d slots (growth=%s)", SLOTS, tostring(GROW_PARTY_ARRAY))
