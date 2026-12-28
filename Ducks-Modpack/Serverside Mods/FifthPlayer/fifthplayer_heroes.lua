-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: FifthPlayer, part 5 -- duplicate avatars on every board that loads the mod.
--
--   A full party takes every avatar, so a fifth player duplicates one. The host accepts it --
--   is_avatar_type_in_use is the only drop-in gate (game_server.lua:775) -- the character select is
--   offered every hero, and the host's lobby slot may lock a duplicate. AddUtility decides whether
--   the boards involved can survive a twin.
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

-- AddUtility owns the host answer (_G.is_host_ducks_mods); a client answers false. Do not index
-- FlowCallbacks.state_game outside a game state (state_game.lua:155).
local function is_host()
    if rawget(_G, "is_host_ducks_mods") == true then
        return true
    end

    local lobby = rawget(_G, "LobbyManager")

    return type(lobby) == "table" and type(lobby.is_server) == "function" and lobby:is_server() == true
end

-- is_avatar_type_in_use is the only drop-in gate (game_server.lua:775); AddUtility answers per peer.
Mods.hook:set_object_path("PartyLeadManager", "is_avatar_type_in_use", function(orig, self, avatar_type, ...)
    if not is_host() then
        return orig(self, avatar_type, ...)
    end

    return AddUtility.duplicate_blocked(avatar_type)
end, MOD_NAME .. ".PartyLeadManager.is_avatar_type_in_use", MOD_NAME)

-- Always every hero, and the empty-list guard: the engine's filter can leave nothing selectable,
-- and a nil hero name reaches the native bindings.
local heroes_logged = { host = false, client = false }

Mods.hook:set_object_path("GameClient", "set_available_heroes", function(orig, self, available_heroes, ...)
    local avatars = rawget(_G, "AvatarSettings")
    local full = type(avatars) == "table" and avatars.avatars or nil

    if type(full) ~= "table" or #full == 0 then
        return orig(self, available_heroes, ...)
    end

    local side = is_host() and "host" or "client"

    if not heroes_logged[side] then
        heroes_logged[side] = true

        log("offering all %d heroes to character select, so duplicates can be picked", #full)
    end

    return orig(self, full, ...)
end, MOD_NAME .. ".GameClient.set_available_heroes", MOD_NAME)

-- A nil hero must never reach the native bindings that resolve a name: lua_tostring -> NULL ->
-- lua_getfield(L, idx, NULL) is the engine crash behind the empty-list case. Every board needs
-- this, because every board can run character select.
Mods.hook:set_object_path("GameClient", "hero_selected", function(orig, self, controller_name, avatar_type, loadout_ids, ...)
    if avatar_type == nil then
        log("hero_selected called with no hero; ignoring it instead of passing nil into the engine")

        return false
    end

    return orig(self, controller_name, avatar_type, loadout_ids, ...)
end, MOD_NAME .. ".GameClient.hero_selected", MOD_NAME)


-- Lobby on the host board: a hero locked on one slot is no longer "taken" for another slot, so the
-- host's own loadout may lock the same hero twice. Clients without the mod still force-reselect
-- their own duplicate, which is why the modded host is the one that keeps a duplicate.
Mods.hook:set_object_path("TeamPreview", "get_locked_hero_named", function(orig, self, name, ...)
    if not is_host() then
        return orig(self, name, ...)
    end

    return nil
end, MOD_NAME .. ".TeamPreview.get_locked_hero_named", MOD_NAME)

-- Cycling with the loadout arrows asks is_assigned first and skips every hero already on the board,
-- so re-walk the same circle without the check. The engine's assign_hero_to_pos still creates the
-- preview hero and fires on_changed.
local function wrap_index(index, count)
    if type(math.wrap_index) == "function" then
        return math.wrap_index(index, count)
    end

    return ((index - 1) % count) + 1
end

Mods.hook:set_object_path("AvatarLoadout", "assign_next_hero", function(orig, self, controller_name, direction, ...)
    if not is_host() then
        return orig(self, controller_name, direction, ...)
    end

    local preview = self and self.team_preview
    local positions = type(preview) == "table" and preview.positions or nil
    local position = type(positions) == "table" and positions[self.index] or nil
    local hero = type(position) == "table" and position.hero or nil
    local avatars = rawget(_G, "AvatarSettings")
    local names = type(avatars) == "table" and avatars.avatars or nil

    if type(hero) ~= "table" or type(names) ~= "table" or #names == 0 then
        return orig(self, controller_name, direction, ...)
    end

    local hero_index = type(avatars.avatar_lookup) == "table" and avatars.avatar_lookup[hero.name] or nil

    if type(hero_index) ~= "number" then
        return orig(self, controller_name, direction, ...)
    end

    local step = direction or 1

    for i = 1, #names do
        local index = wrap_index(hero_index + step * i, #names)
        local new_hero = preview:assign_hero_to_pos(position, names[index])

        if new_hero then
            if self.current_state and type(self.current_state.set_selection) == "function" then
                self.current_state:set_selection(index)
            end

            break
        end
    end

    if type(self.update_current_gold_widget) == "function" then
        self:update_current_gold_widget()
    end
end, MOD_NAME .. ".AvatarLoadout.assign_next_hero", MOD_NAME)

log("duplicate avatars allowed on the host board")
