-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: Lobby: every slot may pick the same hero.
--
--   screen_lobby force-reselects a slot holding a hero locked elsewhere (screen_lobby.lua:212-223);
--   the query behind that is TeamPreview.get_locked_hero_named (:430-438), so answering nil lifts it.
--   Every peer sitting in the lobby needs the mod, or that client reselects the duplicate anyway.
-- =================================================================================================

local MOD_NAME, _ = Mods.init_mod()

Mods.hook:set_object(_G, "require", function(orig, path, ...)
    local result = orig(path, ...)

    -- get_locked_hero_named is the force-reselect gate (screen_lobby.lua:212-223): answer nil.
    -- The query is per board, so every peer in the lobby needs the mod.
    if path == "lua/menu/team_preview" and TeamPreview then
        Mods.hook:set_object_path("TeamPreview", "get_locked_hero_named", function(orig, self, name)
            return nil
        end, MOD_NAME .. ".TeamPreview.get_locked_hero_named", MOD_NAME)
    end

    -- Cycling a lobby hero with the loadout arrows asks is_assigned first and skips every
    -- hero already on the board, so a duplicate can never be reached that way. Re-walk the
    -- same circle without the check.
    if path == "lua/menu/avatar_loadout" and AvatarLoadout then
        Mods.hook:set_object_path("AvatarLoadout", "assign_next_hero", function(orig, self, controller_name, direction)
            local position = self.team_preview.positions[self.index]
            local hero_index = AvatarSettings.avatar_lookup[position.hero.name]

            for i = 1, #AvatarSettings.avatars do
                local index = math.wrap_index(hero_index + direction * i, #AvatarSettings.avatars)
                local new_hero = self.team_preview:assign_hero_to_pos(position, AvatarSettings.avatars[index])

                if new_hero then
                    self.current_state:set_selection(index)

                    break
                end
            end

            self:update_current_gold_widget()
        end, MOD_NAME .. ".AvatarLoadout.assign_next_hero", MOD_NAME)
    end

    return result
end, MOD_NAME .. ".require", MOD_NAME)
