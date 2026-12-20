-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: FifthPlayer, part 7 -- lobby safety, plus quick-join counts when the host lists publicly.
--
--   A 5th player has no lobby panel: TeamPreview has four authored positions, and LobbyLogic kicks a
--   peer it cannot seat (lobby_logic.lua:237-244, :377-392). Answer that kick while the party has
--   room so the peer stays and drops in; the engine's kick stands when it is really full. A public
--   listing advertises at most 3 taken slots below the 8 cap, because a vanilla browser caps at 4,
--   so quick join fills the mod's default five; past five it advertises the truth and stops being
--   listed. A 6th-8th player is a second duplicate hero, which only Doppelgangers can seat, so those
--   slots are kept for boards that run it.
-- =================================================================================================

local MOD_NAME, _ = Mods.init_mod()

local function log(fmt, ...)
    local message = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)

    local mods = rawget(_G, "Mods")

    if type(mods) == "table" and type(mods.log) == "function" then
        mods.log("INFO", message)
    end

    print("[" .. MOD_NAME .. "] " .. message)
end

-- AddUtility owns the host answer; a client answers false. Do not index FlowCallbacks.state_game
-- outside a game state (state_game.lua:155).
local function is_host()
    if rawget(_G, "is_host_ducks_mods") == true then
        return true
    end

    local lobby = rawget(_G, "LobbyManager")

    return type(lobby) == "table" and type(lobby.is_server) == "function" and lobby:is_server() == true
end


local VANILLA_QUICK_JOIN_LIMIT = 3


local function advertised_count(count)
    if type(count) ~= "number" then
        return count
    end

    local fifth_player = rawget(_G, "FifthPlayer")
    local default_slots = type(fifth_player) == "table" and fifth_player.DEFAULT_SLOTS or 5

    if count >= default_slots then
        return count
    end

    return math.min(count, VANILLA_QUICK_JOIN_LIMIT)
end

Mods.hook:set_object_path("LobbyManager", "set_taken_slots", function(orig, self, taken_slots, skip, ...)
    if is_host() then
        taken_slots = advertised_count(taken_slots)
    end

    return orig(self, taken_slots, skip, ...)
end, MOD_NAME .. ".LobbyManager.set_taken_slots", MOD_NAME)

Mods.hook:set_object_path("LobbyManager", "set_players_count", function(orig, self, players_count, skip, ...)
    if is_host() then
        players_count = advertised_count(players_count)
    end

    return orig(self, players_count, skip, ...)
end, MOD_NAME .. ".LobbyManager.set_players_count", MOD_NAME)

Mods.hook:set_object_path("ScreenLobby", "can_user_join", function(orig, self, peer_id, user_name, slot_index, ...)
    if not is_host() then
        return orig(self, peer_id, user_name, slot_index, ...)
    end

    local loadouts = self and self.avatar_loadouts

    if type(loadouts) == "table" and type(slot_index) == "number" and slot_index > #loadouts then
        log("peer %s asked for slot %d of %d; no panel exists, allowing the drop-in",
            tostring(user_name), slot_index, #loadouts)

        return true
    end

    return orig(self, peer_id, user_name, slot_index, ...)
end, MOD_NAME .. ".ScreenLobby.can_user_join", MOD_NAME)

-- Both join paths kick through here; answering "full_no_slots" keeps a panel-less peer.
-- A second duplicate hero needs Doppelgangers on the joining board, so the engine's kick stands for
-- the 6th-8th unless that board answered the lobby flag; before five players everyone is kept.
local function party_at_default()
    local manager = rawget(_G, "PartyLeadManager")
    local fifth_player = rawget(_G, "FifthPlayer")
    local default_slots = type(fifth_player) == "table" and fifth_player.DEFAULT_SLOTS or 5

    if type(manager) ~= "table" or type(manager.get_players_count) ~= "function"
        or type(manager.party_data) ~= "table" then
        return false
    end

    return (manager:get_players_count() or 0) >= default_slots
end

local function twins_board(peer_id)
    local add_utility = rawget(_G, "AddUtility")

    return type(add_utility) == "table" and type(add_utility.peer_runs_doppelgangers) == "function"
        and add_utility.peer_runs_doppelgangers(peer_id) == true
end

Mods.hook:set_object_path("LobbyLogic", "kick", function(orig, self, peer_id, reason, ...)
    if not is_host() or reason ~= "full_no_slots" then
        return orig(self, peer_id, reason, ...)
    end

    local fifth_player = rawget(_G, "FifthPlayer")

    if type(fifth_player) == "table" and type(fifth_player.has_party_room) == "function"
        and fifth_player.has_party_room() and (not party_at_default() or twins_board(peer_id)) then
        log("lobby has no panel for peer %s; keeping them connected as a drop-in", tostring(peer_id))

        return
    end

    return orig(self, peer_id, reason, ...)
end, MOD_NAME .. ".LobbyLogic.kick", MOD_NAME)

log("lobby slot guard installed (a panel-less peer drops in instead of being kicked)")
