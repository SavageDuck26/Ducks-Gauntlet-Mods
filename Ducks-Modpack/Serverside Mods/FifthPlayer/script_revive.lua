-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: FifthPlayer, part 8 -- revives stay safe when two players share a hero.
--
--   The engine's revive path is not defensive: rpc_revive_request and rpc_revive_for_free_request
--   read player_info with no nil check (game_server.lua:840-865), revive_player transmits to
--   EntityAux.owner_go_id (:887-899), which can come back empty, and get_spawn_position (:498-537)
--   can hand back a stale or non-finite position. A grant needs a player, a connected owner and a
--   finite position.
-- =================================================================================================

local MOD_NAME, _ = Mods.init_mod()

-- Doppelgangers has a script_revive.lua too, and init_mod() names a mod after its file, so the
-- hook ids are explicit: both can be installed, whichever loads last is the outer hook.
local HOOK_ID = "FifthPlayerRevive"
local HOOK_OWNER = "FifthPlayerRevive"

-- Positions outside this magnitude are not world coordinates; NaN fails x == x, infinity fails the
-- bound, so one check covers both.
local POSITION_LIMIT = 100000

local function log(fmt, ...)
    local message = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)

    local mods = rawget(_G, "Mods")

    if type(mods) == "table" and type(mods.log) == "function" then
        mods.log("INFO", message)
    end

    print("[" .. MOD_NAME .. "] " .. message)
end

local function is_host()
    if rawget(_G, "is_host_ducks_mods") == true then
        return true
    end

    local lobby = rawget(_G, "LobbyManager")

    return type(lobby) == "table" and type(lobby.is_server) == "function" and lobby:is_server() == true
end

local function is_finite(position)
    if position == nil then
        return false
    end

    -- The engine's Vector3 is a native userdata; the test harness uses plain tables. Do not check
    -- type() here: a "table" test rejects every real position and turns a drop-in into an entrance
    -- spawn at marker 1. Index .x/.y/.z defensively instead.
    local ok, x, y, z = pcall(function()
        return position.x, position.y, position.z
    end)

    if not ok then
        return false
    end

    return type(x) == "number" and type(y) == "number" and type(z) == "number"
        and x == x and y == y and z == z
        and math.abs(x) < POSITION_LIMIT and math.abs(y) < POSITION_LIMIT and math.abs(z) < POSITION_LIMIT
end

local function owner_for(player_info, player_go_id)
    local aux = rawget(_G, "EntityAux")
    local owner = type(aux) == "table" and type(aux.owner_go_id) == "function"
        and aux.owner_go_id(player_go_id) or nil

    return owner or (player_info and player_info.peer_id)
end

-- player_info outlives its peer: a grant to that owner is an undeliverable send inside a callback.
local function owner_connected(owner)
    local peers = NetworkHost.peers

    return peers == nil or next(peers) == nil or peers[owner] ~= nil
end

local function deny(server, sender, player_go_id)
    if sender ~= nil then
        server.network_router:transmit_to(sender, "from_server_revive_request_denied", player_go_id)
    end
end

-- Everything a grant needs, resolved BEFORE the skull coin is spent or the flag is set.
local skip_logs = 0
local MAX_SKIP_LOGS = 3

local function log_skip(player_go_id, reason)
    if skip_logs >= MAX_SKIP_LOGS then
        return
    end

    skip_logs = skip_logs + 1

    log("revive for %s not granted: %s", tostring(player_go_id), reason)
end

local function prepare(self, player_go_id)
    local player_info = PlayerManager:get_player_info(player_go_id)

    if not player_info then
        return nil, nil, "no player on this board"
    end

    if player_info.reviving_in_progress then
        return nil, player_info, "already reviving"
    end

    local owner = owner_for(player_info, player_go_id)

    if not owner then
        return nil, player_info, "no owner and no peer fallback"
    end

    if not owner_connected(owner) then
        return nil, player_info, "the owner's peer has disconnected"
    end

    local position = self:get_spawn_position(player_go_id)

    if not is_finite(position) then
        position = CameraManager:get_focus_position()
    end

    if not is_finite(position) then
        return nil, player_info, "no finite spawn position"
    end

    return {
        info = player_info,
        owner = owner,
        position = position,
    }, player_info
end

local function grant(self, prepared, player_go_id, hp_ratio)
    local info = prepared.info

    info.reviving_in_progress = true

    local camera_spin = CameraManager:get_spin()
    local rotation = Quaternion(Vector3.up(), math.pi + camera_spin)

    if hp_ratio ~= nil then
        self.network_router:transmit_to(prepared.owner, "from_server_spawn_avatar_with_hp_ratio",
            player_go_id, prepared.position, rotation, hp_ratio)
    else
        self.network_router:transmit_to(prepared.owner, "from_server_spawn_avatar",
            player_go_id, prepared.position, rotation)
    end

    self.network_router:transmit_to(prepared.owner, "from_server_revive_request_granted", player_go_id)
end

-- One guarded revive for every entry point. `spend_coin` is only true for the skull-coin request;
-- the coin is spent AFTER the player/owner/position checks, so a skipped revive costs nothing.
local function revive_guarded(self, sender, player_go_id, hp_ratio, spend_coin)
    local prepared, player_info, reason = prepare(self, player_go_id)

    if not prepared then
        -- Unknown player: stay silent (a denial would index nil on the client).
        if player_info then
            deny(self, sender, player_go_id)
        end

        log_skip(player_go_id, reason or "not grantable")

        return false
    end

    if spend_coin then
        if not PartyLeadManager:has_skull_coins() then
            deny(self, sender, player_go_id)
            log_skip(player_go_id, "no skull coin")

            return false
        end

        PartyLeadManager:use_skull_coin()
    end

    grant(self, prepared, player_go_id, hp_ratio)

    return true
end


Mods.hook:set_object_path("GameServer", "revive_player", function(orig, self, player_go_id, ...)
    if not is_host() then
        return orig(self, player_go_id, ...)
    end

    revive_guarded(self, nil, player_go_id, nil, false)
end, HOOK_ID .. ".GameServer.revive_player", HOOK_OWNER)

Mods.hook:set_object_path("GameServer", "rpc_revive_request", function(orig, self, sender, player_go_id, ...)
    if not is_host() then
        return orig(self, sender, player_go_id, ...)
    end

    if self.state ~= "in_game" then
        -- Only answer a player this board still knows: a denial naming a dropped player is the
        -- client-side nil dereference.
        if PlayerManager:get_player_info(player_go_id) then
            deny(self, sender, player_go_id)
        end

        return
    end

    revive_guarded(self, sender, player_go_id, nil, true)
end, HOOK_ID .. ".GameServer.rpc_revive_request", HOOK_OWNER)

Mods.hook:set_object_path("GameServer", "rpc_revive_for_free_request", function(orig, self, sender, player_go_id, ...)
    if not is_host() then
        return orig(self, sender, player_go_id, ...)
    end

    if self.state ~= "in_game" then
        -- Only answer a player this board still knows: a denial naming a dropped player is the
        -- client-side nil dereference.
        if PlayerManager:get_player_info(player_go_id) then
            deny(self, sender, player_go_id)
        end

        return
    end

    revive_guarded(self, sender, player_go_id, nil, false)
end, HOOK_ID .. ".GameServer.rpc_revive_for_free_request", HOOK_OWNER)

Mods.hook:set_object_path("GameServer", "rpc_revive_with_hp_ratio_request", function(orig, self, sender, player_go_id, hp_ratio, ...)
    if not is_host() then
        return orig(self, sender, player_go_id, hp_ratio, ...)
    end

    if self.state ~= "in_game" then
        -- Only answer a player this board still knows: a denial naming a dropped player is the
        -- client-side nil dereference.
        if PlayerManager:get_player_info(player_go_id) then
            deny(self, sender, player_go_id)
        end

        return
    end

    revive_guarded(self, sender, player_go_id, hp_ratio, false)
end, HOOK_ID .. ".GameServer.rpc_revive_with_hp_ratio_request", HOOK_OWNER)

-- Every host spawn position funnels through get_spawn_position (revive, drop-in, delayed entrance),
-- and the engine hands back whatever friend_position / last_ground_position held. Report "no
-- position" for a non-finite one so each caller takes its own fallback.
Mods.hook:set_object_path("GameServer", "get_spawn_position", function(orig, self, player_go_id, ...)
    if not is_host() then
        return orig(self, player_go_id, ...)
    end

    local position = orig(self, player_go_id, ...)

    if is_finite(position) then
        return position
    end

    return nil
end, HOOK_ID .. ".GameServer.get_spawn_position", HOOK_OWNER)

-- The host's own client can be sent a denial too (its local player's revive request goes through the
-- same host). The engine's handler indexes player_info with no guard, so a denial naming a player
-- this board already dropped would crash it. Clients without the mod cannot be patched from here.
Mods.hook:set_object_path("GameClient", "from_server_revive_request_denied", function(orig, self, sender, player_go_id, ...)
    if not is_host() then
        return orig(self, sender, player_go_id, ...)
    end

    if PlayerManager:get_player_info(player_go_id) == nil then
        return
    end

    return orig(self, sender, player_go_id, ...)
end, HOOK_ID .. ".GameClient.from_server_revive_request_denied", HOOK_OWNER)

-- combat_revived<hero> is built by concatenating avatar_type (vo_server.lua:303-307); an unknown
-- player or a hero that was never assigned would raise on the host right after a revive.
Mods.hook:set_object_path("VO_Server", "rpc_player_revived", function(orig, self, sender, player_go_id, ...)
    if not is_host() then
        return orig(self, sender, player_go_id, ...)
    end

    local player_info = PlayerManager:get_player_info(player_go_id)

    if not player_info or type(player_info.avatar_type) ~= "string" then
        return
    end

    return orig(self, sender, player_go_id, ...)
end, HOOK_ID .. ".VO_Server.rpc_player_revived", HOOK_OWNER)

log("duplicate-safe revives installed")
