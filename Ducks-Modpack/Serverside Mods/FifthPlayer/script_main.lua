-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: FifthPlayer -- the manifest. Each sibling file is self-contained (own Mods.init_mod), so
--          load order inside the folder does not matter.
--
--   Host authority: party slots, drop-in acceptance, spawn markers and revives answer the engine
--   unless the board is the host (AddUtility's _G.is_host_ducks_mods). The party mirror, HUD, hero
--   list and in-game menus run on every board that loads the mod. Do not use FlowCallbacks.state_game
--   for the host check: outside a game state it is a function, and indexing it is the lobby crash
--   (state_game.lua:155).
--
--   MAX_PLAYERS_COUNT is per-peer and set on every board (voice_widget_manager.lua:8 captures it at
--   load). Default game is five players; SLOTS is 8, handed out as peers join. The virtual slot goes
--   to the player running the mod, who re-drops each floor (game_server.lua:233-241).
-- =================================================================================================

local MOD_VERSION = "2.5.1"

local MOD_NAME, _ = Mods.init_mod()

local function log(fmt, ...)
    local message = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)

    local mods = rawget(_G, "Mods")

    if type(mods) == "table" and type(mods.log) == "function" then
        mods.log("INFO", message)
    end

    print("[" .. MOD_NAME .. "] " .. message)
end

-- AddUtility owns the host answer: _G.is_host_ducks_mods (AddUtility script_main.lua:6-16), always
-- present, refreshed from the lobby. FlowCallbacks.state_game is a function outside a game state in
-- the retail build, so it must not be indexed.
local function is_host()
    return rawget(_G, "is_host_ducks_mods") == true
end

FifthPlayer = FifthPlayer or {}

FifthPlayer.is_host = is_host
FifthPlayer.MOD_NAME = MOD_NAME
FifthPlayer.MOD_VERSION = MOD_VERSION
-- The normal game is five players: the engine's four slots plus one virtual. The cap the engine
-- needs for the network session is the hard maximum, so peers 6-8 can join when they show up.
FifthPlayer.DEFAULT_SLOTS = 5
FifthPlayer.SLOTS = 8
FifthPlayer.FILES = {
    "script_cap.lua",
    "script_party.lua",
    "script_party_slot.lua",
    "script_spawn.lua",
    "script_damage.lua",
    "script_heroes.lua",
    "script_revive.lua",
    "script_hud.lua",
    "script_lobby.lua",
    "script_menu.lua",
}

-- Server-side mod: only the host hands out party slots. A client is identifiable without either host
-- signal -- the engine addresses the host as self.host_id on every board -- so that is what decides
-- whether to say why this board is doing nothing.
local warned_not_host = false

Mods.hook:set_object_path("GameClient", "on_party_changed", function(orig, self, ...)
    -- Peer ids are STRINGS in this game (a hex steam id), and host_id is one of them: compare as text
    -- so a number-typed id on either side cannot fake a mismatch.
    if not warned_not_host and self.host_id ~= nil
        and tostring(Network.peer_id()) ~= tostring(self.host_id) then
        warned_not_host = true

        log("this board is a client -- party slots are handed out by the host only (the local " ..
            "mirror, HUD and hero list still run here; MAX_PLAYERS_COUNT is per-peer and already " ..
            "raised)")
    end

    return orig(self, ...)
end, MOD_NAME .. ".GameClient.on_party_changed", MOD_NAME)

log("v%s loaded -- cap=%s, files=%s",
    MOD_VERSION,
    tostring(_G.MAX_PLAYERS_COUNT),
    table.concat(FifthPlayer.FILES, ", "))
