-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: Doppelgangers -- two players on the same hero. Shared namespace and host detection; the
--          engine fixes are one sibling script each (avatar_loadout, team_preview, game_client,
--          party_lead_manager, revive, floor end, stat HUD).
-- =================================================================================================



local MOD_NAME, _ = Mods.init_mod()

-- Each unique-hero assumption is relaxed by one sibling script; this file is the namespace.
Doppelgangers = Doppelgangers or {}
Doppelgangers.loaded = true

-- AddUtility's flag freezes after leave_lobby(), so the engine's own server flag is honoured too;
-- a client never builds GameServer, so a stale true cannot run anything.
Doppelgangers.is_host = function()
    -- AddUtility owns the answer: _G.is_host_ducks_mods is defined at load and refreshed from the
    -- lobby by _G.check_host_ducks_mods.
    if _G.is_host_ducks_mods == true then
        return true
    end

    -- FlowCallbacks.state_game is a function outside a game state (state_game.lua:155); indexing
    -- it is the lobby crash.
    local state_game = _G.FlowCallbacks and FlowCallbacks.state_game

    return type(state_game) == "table"
        and (state_game.is_server == true or state_game.game_server ~= nil)
end

-- print("[" .. MOD_NAME .. "] Making a few doubles, doubles, doubles, doubles...")
