-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: Floor end: credit banked gold, mastery and cape unlocks to the right player.
--
--   score_synchronizer's getters resolve the player by avatar_type (score_synchronizer.lua:86-183),
--   which cannot tell twins apart. screen_floor_end builds one sheet per player just before those
--   reads, so remember that player and answer the lookup with it. Score tables are go_id-keyed.
-- =================================================================================================

local MOD_NAME, _ = Mods.init_mod()

-- Remember the sheet's player so the avatar_type lookup answers with it.
local sheet_player_info = nil

Mods.hook:set_object(_G, "require", function(orig, path, ...)
    local result = orig(path, ...)

    if path == "foundation/lua/player/player_manager" and PlayerManager then
        Mods.hook:set_object_path("PlayerManager", "get_player_info_by_avatar_type", function(orig2, self, avatar_type, ...)
            local player_info = sheet_player_info

            if player_info and player_info.avatar_type == avatar_type then
                return player_info
            end

            return orig2(self, avatar_type, ...)
        end, MOD_NAME .. ".PlayerManager.get_player_info_by_avatar_type", MOD_NAME)
    end

    if path == "lua/menu/result_sheet" and ResultSheet then
        Mods.hook:set_object_path("ResultSheet", "init", function(orig2, self, screen_end, index, score_info, player_info)
            sheet_player_info = player_info

            return orig2(self, screen_end, index, score_info, player_info)
        end, MOD_NAME .. ".ResultSheet.init", MOD_NAME)
    end

    -- Bound the override to the sheet-building pass so it can never reach a later lookup.
    if path == "lua/menu/screen_floor_end" and ScreenFloorEnd then
        Mods.hook:set_object_path("ScreenFloorEnd", "on_enter", function(orig2, self, ...)
            sheet_player_info = nil

            local first, second = orig2(self, ...)

            sheet_player_info = nil

            return first, second
        end, MOD_NAME .. ".ScreenFloorEnd.on_enter", MOD_NAME)
    end

    return result
end, MOD_NAME .. ".require", MOD_NAME)
