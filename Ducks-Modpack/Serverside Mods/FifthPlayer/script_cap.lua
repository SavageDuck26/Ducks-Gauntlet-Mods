-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: FifthPlayer, part 1 -- raise MAX_PLAYERS_COUNT and make the join budget count players.
--
--   MAX_PLAYERS_COUNT is the player cap, the lobby's member limit (lobby_manager.lua:25) and
--   NetworkHost's slot budget. lua/boot/game.lua:129 resets it to 4, so it is re-asserted after that
--   module and again in Game.setup. The engine also charges every joining peer a slot of its own
--   (network_client.lua:231), so a peer costs 0 here and a player costs 1 (network_host.lua:159-187).
-- =================================================================================================

local MOD_NAME, _ = Mods.init_mod()

local SLOTS = 8

-- _MODS_LOGGING_ENABLED is off for mods outside _test/_testing (logger.lua:119-125), so log_message is
-- a no-op here; Mods.log bypasses the mod logger and lands in the loader's own lua log.
local function log(fmt, ...)
    local message = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)

    local mods = rawget(_G, "Mods")

    if type(mods) == "table" and type(mods.log) == "function" then
        mods.log("INFO", message)
    end

    print("[" .. MOD_NAME .. "] " .. message)
end

-- Server-side hooks only answer on the board that owns the lobby. AddUtility's flag is the usual
-- answer; LobbyManager:is_server() is the engine's own authority and covers the first frames after
-- the lobby is created, before check_host_ducks_mods has run. A client answers false either way.
local function is_host()
    if rawget(_G, "is_host_ducks_mods") == true then
        return true
    end

    local lobby = rawget(_G, "LobbyManager")

    return type(lobby) == "table" and type(lobby.is_server) == "function" and lobby:is_server() == true
end

-- 1. Function mods load before the game's own scripts, so this covers anything that reads the cap
--    before lua/boot/game runs.
_G.MAX_PLAYERS_COUNT = SLOTS

-- The cap is per-peer state, so every board sets it: lua/boot/game.lua:129 resets it to 4 and
-- voice_widget_manager.lua:8 captures it at load, long before any board knows it is the host.

Mods.hook:set_object(_G, "require", function(orig, path, ...)
    local result = orig(path, ...)

    if path == "lua/boot/game" then
        _G.MAX_PLAYERS_COUNT = SLOTS

        log("MAX_PLAYERS_COUNT raised to %d after lua/boot/game", SLOTS)
    end

    return result
end, MOD_NAME .. ".require", MOD_NAME)

-- 3. Belt and braces: Game.setup runs at boot and is where the rest of the boot chain hangs off.
Mods.hook:set_object_path("Game", "setup", function(orig, self, ...)
    local result = orig(self, ...)

    _G.MAX_PLAYERS_COUNT = SLOTS

    return result
end, MOD_NAME .. ".Game.setup", MOD_NAME)

-- A peer's connection is not a player: a joining peer costs 0 and every unnamed peer is zeroed,
-- while add_slot still charges one per player (network_host.lua:159-187).
Mods.hook:set_object_path("NetworkHost", "from_client_join_request", function(orig, self, sender, cookie, engine_hash, game_hash, platform_id, required_slots, ...)
    if not is_host() then
        return orig(self, sender, cookie, engine_hash, game_hash, platform_id, required_slots, ...)
    end

    return orig(self, sender, cookie, engine_hash, game_hash, platform_id, 0, ...)
end, MOD_NAME .. ".NetworkHost.from_client_join_request", MOD_NAME)

Mods.hook:set_object_path("NetworkHost", "set_slots_per_peer", function(orig, self, slots_per_peer, ...)
    if not is_host() then
        return orig(self, slots_per_peer, ...)
    end

    local peers = self and self.peers

    if type(peers) ~= "table" then
        return orig(self, slots_per_peer, ...)
    end

    -- nil is "no explicit map": pairs() would raise on it, and the zeroing below still has to run.
    if type(slots_per_peer) ~= "table" then
        slots_per_peer = {}
    end

    -- network_host.lua:173-178 dereferences self.peers[peer_id]: filter out peers that are gone.
    local known = {}

    for peer_id, slots in pairs(slots_per_peer) do
        if peers[peer_id] ~= nil then
            known[peer_id] = slots
        end
    end

    local result = orig(self, known, ...)

    -- network_host.lua:173-187 floors unnamed peers at one slot; a connection is not a player.
    local total = 0

    for peer_id, peer_info in pairs(peers) do
        if known[peer_id] == nil then
            peer_info.num_slots = 0
        end

        total = total + (peer_info.num_slots or 0)
    end

    if type(self.set_slots) == "function" then
        self:set_slots(total)
    end

    return result
end, MOD_NAME .. ".NetworkHost.set_slots_per_peer", MOD_NAME)

-- network_host.lua:159-171 reads self.peers[peer_id].num_slots unguarded; a leaver's last slot
-- request would raise inside the network callback.
local add_slot_refusals = 0
local MAX_ADD_SLOT_REFUSALS = 3

Mods.hook:set_object_path("NetworkHost", "add_slot", function(orig, self, peer_id, controller_name, num_slots, ...)
    if is_host() then
        local peers = self and self.peers

        if type(peers) == "table" and peers[peer_id] == nil then
            if add_slot_refusals < MAX_ADD_SLOT_REFUSALS then
                add_slot_refusals = add_slot_refusals + 1

                log("slot request from peer %s, which is no longer connected; refusing it", tostring(peer_id))
            end

            return false
        end
    end

    return orig(self, peer_id, controller_name, num_slots, ...)
end, MOD_NAME .. ".NetworkHost.add_slot", MOD_NAME)

-- Peers are budgeted at zero slots; unregister still takes one back (game_server.lua:635), which
-- would publish a negative taken-slot count to the lobby.
Mods.hook:set_object_path("NetworkHost", "remove_slot", function(orig, self, peer_id, num_slots, ...)
    local result = orig(self, peer_id, num_slots, ...)

    if not is_host() then
        return result
    end

    local peers = self and self.peers
    local peer_info = type(peers) == "table" and peers[peer_id] or nil

    if peer_info and type(peer_info.num_slots) == "number" and peer_info.num_slots < 0 then
        peer_info.num_slots = 0

        local total = 0

        for _, info in pairs(peers) do
            total = total + (type(info.num_slots) == "number" and info.num_slots or 0)
        end

        if type(self.set_slots) == "function" then
            self:set_slots(total)
        end
    end

    return result
end, MOD_NAME .. ".NetworkHost.remove_slot", MOD_NAME)

log("cap is %d, join budget counts players", SLOTS)
