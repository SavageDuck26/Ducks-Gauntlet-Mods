local MOD_AUTHOR = "SavageDuck26"
local MOD_VERSION = "1.0.0"
local MOD_DESCRIPTION = "Shared cross-mod plumbing: a key/value post/get store, peer mod detection and the duplicate-hero gate."

local MOD_NAME, log_message = Mods.init_mod()

AddUtility = AddUtility or {}
AddUtility._shared = AddUtility._shared or {}

AddUtility.post = function(key, value)
    AddUtility._shared[key] = value

    return value
end

AddUtility.get = function(key)
    return AddUtility._shared[key]
end

-- The loader has no handshake, and every peer -> host channel is traffic a vanilla board sends too, so
-- a board flags itself in Steam lobby member data and every board reads what it finds.
local MEMBER_KEY = "ducks_mods"
local DOPPELGANGERS_KEY = "ducks_doppelgangers"
local REQUESTER_KEY = "drop_in_requester"

-- Member data lands a frame or two after the member does; rescan briefly, then stop.
local MEMBER_DATA_SCANS = 60

AddUtility.modded_peers = {}
AddUtility.doppelgangers_peers = {}

local tracked_lobby
local tracked_members
local scans_left

AddUtility.track_peers = function(lobby)
    if lobby == nil then
        return
    end

    if lobby:state() ~= "joined" then
        return
    end

    if lobby ~= tracked_lobby then
        tracked_lobby = lobby
        tracked_members = nil
        scans_left = 0
        AddUtility.modded_peers = {}
        AddUtility.doppelgangers_peers = {}

        -- NetworkLobby.update re-pushes pending member data until the lobby echoes it, so one write
        -- per lobby is enough.
        lobby:set_member_data(MEMBER_KEY, "1")

        -- FifthPlayer seats a 6th-8th player only for a board that can render a twin, so a board that
        -- runs Doppelgangers (the namespace its script_main sets at load) says so separately.
        if rawget(_G, "Doppelgangers") ~= nil then
            lobby:set_member_data(DOPPELGANGERS_KEY, "1")
        end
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
        AddUtility.doppelgangers_peers[peer_id] = lobby:member_data(peer_id, DOPPELGANGERS_KEY) ~= nil
    end
end

AddUtility.peer_runs_mod = function(peer_id)
    if peer_id == nil then
        return nil
    end

    if peer_id == Network.peer_id() then
        return true
    end

    return AddUtility.modded_peers[peer_id]
end

AddUtility.peer_runs_doppelgangers = function(peer_id)
    if peer_id == nil then
        return nil
    end

    if peer_id == Network.peer_id() then
        return rawget(_G, "Doppelgangers") ~= nil
    end

    return AddUtility.doppelgangers_peers[peer_id]
end

-- is_avatar_type_in_use gets the hero, not the peer (game_server.lua:775), so remember who asked. A
-- vanilla board has none of the by-avatar-type guards, and an unanswered peer is not proof of the
-- mod: a twin needs BOTH the requester and the holder confirmed modded.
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
    local held = false
    local holder_not_modded = false

    for _, player_info in PlayerManager:players_iterator() do
        if player_info.avatar_type == avatar_type then
            held = true

            if AddUtility.peer_runs_mod(player_info.peer_id) ~= true then
                holder_not_modded = true
            end
        end
    end

    if not held then
        return false
    end

    return holder_not_modded or AddUtility.peer_runs_mod(AddUtility.get(REQUESTER_KEY)) ~= true
end
