local MOD_AUTHOR = "SavageDuck26"
local MOD_VERSION = "1.0.0"
local MOD_DESCRIPTION = "Shared cross-mod plumbing: a key/value post/get store, peer mod detection and the duplicate-hero gate."

local MOD_NAME, log_message = Mods.init_mod()

AddUtility = AddUtility or {}
AddUtility._shared = AddUtility._shared or {}

-- post(key, value) publishes, get(key) reads. Nothing else: a mod that needs to share state with
-- another mod (or with this compat layer) puts it here instead of inventing a global.
AddUtility.post = function(key, value)
    AddUtility._shared[key] = value

    return value
end

AddUtility.get = function(key)
    return AddUtility._shared[key]
end

-- -------------------------------------------------------------------------------------------------
-- Which peers run the loader.
--
-- Several mods only work when every board that shares the state they touch runs them too (a
-- duplicate hero is the big one). The loader has no handshake, and every peer->host channel the
-- engine offers -- drop-in requests, revives, party slots -- is traffic a vanilla board sends as
-- well, so the one silent slot left is Steam lobby member data: each board that loads AddUtility
-- flags itself there and every board records what it reads. A peer the lobby lists without the flag
-- is unmodded; one whose data cannot be read stays unknown (nil) and callers keep the engine's
-- answer for it, so a platform change cannot turn a mod off for everybody.
-- -------------------------------------------------------------------------------------------------
local MEMBER_KEY = "ducks_mods"

-- Steam member data lands a frame or two after the member does: rescan for a second after the member
-- count changes, then stop paying for it every frame.
local MEMBER_DATA_SCANS = 60
local REQUESTER_KEY = "drop_in_requester"

AddUtility.modded_peers = {}

local tracked_lobby
local tracked_members
local scans_left

AddUtility.track_peers = function(lobby)
    if type(lobby) ~= "table"
        or type(lobby.set_member_data) ~= "function"
        or type(lobby.members) ~= "function"
        or type(lobby.member_data) ~= "function" then
        return
    end

    if type(lobby.state) == "function" and lobby:state() ~= "joined" then
        return
    end

    if lobby ~= tracked_lobby then
        tracked_lobby = lobby
        tracked_members = nil
        scans_left = 0
        AddUtility.modded_peers = {}

        -- NetworkLobby.update re-pushes pending member data until the lobby echoes it, so one write
        -- per lobby is enough.
        lobby:set_member_data(MEMBER_KEY, "1")
    end

    local members = lobby:members()

    if type(members) ~= "table" then
        return
    end

    if #members ~= tracked_members then
        tracked_members = #members
        scans_left = MEMBER_DATA_SCANS
    elseif scans_left <= 0 then
        return
    end

    scans_left = scans_left - 1

    for _, peer_id in ipairs(members) do
        AddUtility.modded_peers[peer_id] = lobby:member_data(peer_id, MEMBER_KEY) ~= nil
    end
end

-- true: that peer runs AddUtility (every loader user does). false: the lobby lists it without the
-- flag, so it does not. nil: no answer from this board -- callers keep the engine's behaviour.
AddUtility.peer_runs_mod = function(peer_id)
    if peer_id == nil then
        return nil
    end

    local network = rawget(_G, "Network")

    if type(network) == "table" and type(network.peer_id) == "function" and peer_id == network.peer_id() then
        return true
    end

    return AddUtility.modded_peers[peer_id]
end

-- -------------------------------------------------------------------------------------------------
-- The host's duplicate-hero gate.
--
-- PartyLeadManager:is_avatar_type_in_use is the only place a duplicate drop-in is refused
-- (game_server.lua:775), and it is handed the hero, not the peer. The peer is what decides whether a
-- twin is safe: a board without the mod has none of the by-avatar-type guards (floor-end score sync,
-- the revive owner fallback, the denial handler) and crashes the first time the other copy is dead.
-- Remember the requester around the handler, then refuse only when a board involved -- the requester,
-- or a player already on that hero -- is known to be unmodded. A free hero, every board modded, or an
-- unknown peer is not blocked, so this can only stop twins, never remove a pick the engine allows.
-- -------------------------------------------------------------------------------------------------
Mods.hook:set_object_path("GameServer", "handle_from_client_player_drop_in_request", function(orig, self, peer_id, ...)
    AddUtility.post(REQUESTER_KEY, peer_id)

    local result = orig(self, peer_id, ...)

    AddUtility.post(REQUESTER_KEY, nil)

    return result
end, MOD_NAME .. ".GameServer.handle_from_client_player_drop_in_request", MOD_NAME)

Mods.hook:set_object_path("LobbyManager", "update", function(orig, self, dt, ...)
    local result = orig(self, dt, ...)

    -- pcall: member data is a platform binding the engine itself never exercises from Lua.
    pcall(AddUtility.track_peers, self and self._network_lobby)

    return result
end, MOD_NAME .. ".LobbyManager.update", MOD_NAME)

AddUtility.duplicate_blocked = function(avatar_type)
    local players = rawget(_G, "PlayerManager")

    if type(players) ~= "table" or type(players.players_iterator) ~= "function" then
        return false
    end

    local held = false
    local holder_is_vanilla = false

    for _, player_info in players:players_iterator() do
        if player_info.avatar_type == avatar_type then
            held = true

            if AddUtility.peer_runs_mod(player_info.peer_id) == false then
                holder_is_vanilla = true
            end
        end
    end

    if not held then
        return false
    end

    return holder_is_vanilla or AddUtility.peer_runs_mod(AddUtility.get(REQUESTER_KEY)) == false
end

-- print("[" .. MOD_NAME .. "] " .. MOD_DESCRIPTION)