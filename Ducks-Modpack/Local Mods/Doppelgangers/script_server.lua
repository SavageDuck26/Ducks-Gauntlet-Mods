-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: Host: accept a drop-in on a hero already in the party.
--
--   is_avatar_type_in_use (game_server.lua:775) is the only duplicate gate. AddUtility answers it per
--   peer: a board without the mod has none of the by-avatar-type guards.
-- =================================================================================================

local MOD_NAME, _ = Mods.init_mod()

Mods.hook:set_object(_G, "require", function(orig, path, ...)
    local result = orig(path, ...)

    -- is_avatar_type_in_use is the host's only duplicate gate (game_server.lua:775) and it gets the
    -- hero, not the peer -- AddUtility answers per peer.
    if path == "lua/managers/party_lead_manager" and PartyLeadManager then
        Mods.hook:set_object_path("PartyLeadManager", "is_avatar_type_in_use", function(orig, self, avatar_type)
            if not Doppelgangers.is_host() then
                return orig(self, avatar_type)
            end

            return AddUtility.duplicate_blocked(avatar_type)
        end, MOD_NAME .. ".PartyLeadManager.is_avatar_type_in_use", MOD_NAME)
    end

    return result
end, MOD_NAME .. ".require", MOD_NAME)
