-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: FifthPlayer, part 3 -- where the players past the four authored markers spawn.
--
--   Levels have four player_spawn_marker units, and get_entrance_transform (game_client.lua:322-360)
--   falls back to the world origin for a missing index. Every board with the mod derives markers 5-8
--   from marker 1; at floor load the host sends virtual players the engine's plain
--   from_server_spawn_avatar with an explicit position, so even an unmodded client lands correctly.
-- =================================================================================================

local MOD_NAME, _ = Mods.init_mod()

local EXTRA_SPAWN_OFFSET = 0.15 -- metres between derived markers (5 -> 0.15, 6 -> 0.30, ...)

-- The engine hands positions back as live handles: Unit.world_position and snap_to_navgrid return
-- INF/NaN when their source is gone, and spawning an avatar at one spins the engine forever.
-- NaN fails x == x; infinity fails the magnitude bound.
local POSITION_LIMIT = 100000

local function is_finite(position)
    if position == nil then
        return false
    end

    local x, y, z = position.x, position.y, position.z

    return type(x) == "number" and type(y) == "number" and type(z) == "number"
        and x == x and y == y and z == z
        and math.abs(x) < POSITION_LIMIT and math.abs(y) < POSITION_LIMIT and math.abs(z) < POSITION_LIMIT
end

-- Engine vectors are recycled scratch buffers, so copy to a fresh Vector3 before anything keeps it.
local function finite_copy(position)
    if not is_finite(position) then
        return nil
    end

    return Vector3(position.x, position.y, position.z)
end

local function unboxed_position(position)
    if type(Vector3Aux) == "table" and type(Vector3Aux.unbox) == "function" then
        return Vector3Aux.unbox(position)
    end

    return position
end

local function log(fmt, ...)
    local message = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)

    local mods = rawget(_G, "Mods")

    if type(mods) == "table" and type(mods.log) == "function" then
        mods.log("INFO", message)
    end

    print("[" .. MOD_NAME .. "] " .. message)
end

-- Every hook below answers the engine unless the board is the host. AddUtility's flag keeps the
-- host's value after the lobby closes; FlowCallbacks.state_game must not be indexed outside a
-- game state (state_game.lua:155).
local function is_host()
    return rawget(_G, "is_host_ducks_mods") == true
end

-- The engine boxes marker positions (game_client.lua:369) and get_entrance_transform unboxes
-- them; the test harness stores plain vectors, so handle both.
local function marker_beside(source, offset)
    if type(source) ~= "table" or source.position == nil or source.rotation == nil then
        return nil
    end

    local source_position = unboxed_position(source.position)

    if not is_finite(source_position) then
        return nil
    end

    local position = Vector3(source_position.x + offset, source_position.y, source_position.z)

    if type(Vector3Aux) == "table" and type(Vector3Aux.box) == "function" then
        position = Vector3Aux.box({}, position)
    end

    return {
        position = position,
        rotation = source.rotation,
        entry_id = source.entry_id,
        avatar_type = source.avatar_type,
    }
end

-- Last line of defence for every avatar spawn: the native path and its navgrid fallback can both
-- hand back INF/NaN, and one infinite spawn position spins the engine forever. Degrade to the first
-- finite marker, else to the world origin, rather than letting the value through.
local function entrance_fallback(self, index)
    local markers = self and self.spawn_markers
    local fallback = type(markers) == "table" and markers[1] or nil
    local fallback_position = fallback and fallback.position and unboxed_position(fallback.position)

    if is_finite(fallback_position) and fallback.rotation ~= nil then
        local start_position = finite_copy(fallback_position)
        local fallback_rotation = fallback.rotation

        if type(QuaternionAux) == "table" and type(QuaternionAux.unbox) == "function" then
            fallback_rotation = QuaternionAux.unbox(fallback_rotation)
        end

        log("entrance index %s resolved to a non-finite position; using marker 1 instead", tostring(index))

        return start_position, start_position, fallback_rotation, true
    end

    local origin = Vector3.zero()

    log("entrance index %s resolved to a non-finite position; using the world origin", tostring(index))

    return origin, origin, Quaternion.identity(), false
end

Mods.hook:set_object_path("GameClient", "get_entrance_transform", function(orig, self, dropped_in, index, ...)
    if type(FifthPlayer) == "table" then
        -- The server-side floor-load spawn below needs the host's GameClient to resolve a virtual
        -- slot into a position. Capture it here; this is the method that owns spawn_markers.
        FifthPlayer.game_client = self
    end

    local markers = self and self.spawn_markers
    local count = type(markers) == "table" and #markers or 0

    if count == 0 or type(index) ~= "number" or index <= count then
        local position, camera_position, rotation, ok = orig(self, dropped_in, index, ...)

        if is_finite(position) and is_finite(camera_position) and rotation ~= nil then
            return position, camera_position, rotation, ok
        end

        return entrance_fallback(self, index)
    end

    -- Every board with the mod derives the same extra markers, so the host, a modded client and the
    -- engine's native paths all agree on virtual slots 5-8. spawn_markers is rebuilt on every level
    -- load, so these are re-created the first time the index is asked for on each floor.
    local source = markers[1]
    local built = 0

    for extra = count + 1, index do
        if markers[extra] == nil then
            markers[extra] = marker_beside(source, EXTRA_SPAWN_OFFSET * (extra - count))

            if markers[extra] ~= nil then
                built = built + 1
            end
        end
    end

    if built > 0 then
        log("entrance index %d has no marker; using marker 1 as a local marker (%.2fm offset)",
            index, EXTRA_SPAWN_OFFSET * (index - count))
    end

    -- With the extra marker in place the native path computes the transform; if marker 1 was
    -- missing it falls through to the engine's navgrid fallback, which can be INF.
    local position, camera_position, rotation, ok = orig(self, dropped_in, index, ...)

    if is_finite(position) and is_finite(camera_position) and rotation ~= nil then
        return position, camera_position, rotation, ok
    end

    return entrance_fallback(self, index)
end, MOD_NAME .. ".GameClient.get_entrance_transform", MOD_NAME)

-- Virtual slots are outside the 4-wide array, so the floor-load pass (:233-242) never sends them
-- an entrance message; spawn the host's own local virtual players here.
local function spawn_local_virtual_players(client)
    local fifth_player = rawget(_G, "FifthPlayer")
    local manager = rawget(_G, "PlayerManager")

    if type(fifth_player) ~= "table" or type(fifth_player.virtual_slots) ~= "table"
        or type(manager) ~= "table" or type(client) ~= "table"
        or type(client.spawn_markers) ~= "table" then
        return
    end

    for go_id, slot in pairs(fifth_player.virtual_slots) do
        local info = manager:get_player_info(go_id)

        if info and info.is_local_player and info.avatar_type and info.avatar_unit == nil then
            local position, _, rotation, ok = client:get_entrance_transform(false, slot)
            local start_position = finite_copy(position)
            local start_rotation = rotation or Quaternion.identity()

            if ok and start_position then
                log("floor load: spawning local player %s at virtual slot %d", tostring(go_id), slot)
            else
                -- A finite wrong spot still beats an infinite one, which spins the engine.
                log("floor load: virtual slot %d has no finite entrance; spawning player %s at the world origin",
                    slot, tostring(go_id))

                start_position = start_position or Vector3.zero()
            end

            client:spawn_avatar(go_id, start_position, start_rotation)
        end
    end
end

Mods.hook:set_object_path("GameClient", "from_server_ready_players", function(orig, self, ...)
    local result = orig(self, ...)

    if type(FifthPlayer) == "table" then
        FifthPlayer.game_client = self
    end

    if is_host() then
        spawn_local_virtual_players(self)
    end

    return result
end, MOD_NAME .. ".GameClient.from_server_ready_players", MOD_NAME)

-- The owner may be unmodded, so the host resolves the slot from its own markers and sends the
-- plain from_server_spawn_avatar once remove_from_unready flips the server to in_game.
local function spawn_remote_virtual_players(game_server)
    local fifth_player = rawget(_G, "FifthPlayer")
    local client = type(fifth_player) == "table" and fifth_player.game_client or nil
    local manager = rawget(_G, "PlayerManager")
    local network = rawget(_G, "Network")
    local my_peer_id = type(network) == "table" and network.peer_id() or nil

    if type(client) ~= "table" or type(fifth_player.virtual_slots) ~= "table"
        or type(manager) ~= "table" or type(game_server) ~= "table"
        or type(client.spawn_markers) ~= "table"
        or game_server.network_router == nil then
        return
    end

    local peers = NetworkHost.peers

    -- A dropped peer's player is still registered; a session with no peers yet sends as the engine does.
    local function peer_connected(peer_id)
        return peers == nil or next(peers) == nil or peers[peer_id] ~= nil
    end

    for go_id, slot in pairs(fifth_player.virtual_slots) do
        local info = manager:get_player_info(go_id)

        if info and info.avatar_type and type(info.peer_id) == "string" and info.peer_id ~= my_peer_id
            and peer_connected(info.peer_id) then
            local position, _, rotation, ok = client:get_entrance_transform(false, slot)
            local start_position = finite_copy(position)

            if ok and start_position and rotation ~= nil then
                game_server.network_router:transmit_to(info.peer_id, "from_server_spawn_avatar", go_id,
                    start_position, rotation)

                log("floor load: spawning player %s at virtual slot %d", tostring(go_id), slot)
            else
                -- The engine's own fallback when a spawn position is unusable: entrance 1.
                game_server.network_router:transmit_to(info.peer_id, "from_server_spawn_avatar_entrance_drop_in",
                    go_id, 1)

                log("floor load: virtual slot %d has no finite entrance; using entrance 1 for player %s",
                    slot, tostring(go_id))
            end
        end
    end
end

Mods.hook:set_object_path("GameServer", "remove_from_unready", function(orig, self, peer_id, ...)
    local state_before = self and self.state
    local result = orig(self, peer_id, ...)

    if state_before ~= "in_game" and self and self.state == "in_game" then
        spawn_remote_virtual_players(self)
    end

    return result
end, MOD_NAME .. ".GameServer.remove_from_unready", MOD_NAME)

log("entrance fallback installed for indices past the marker count")
