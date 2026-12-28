local MOD_AUTHOR = "SavageDuck26"
local MOD_VERSION = "1.0.0"
local MOD_DESCRIPTION = "Shared HUD fix when loadout changes."

local MOD_NAME, log_message = Mods.init_mod()

-- player_hud.lua:674-728 caches both ids and only re-reads them while nil, so a loadout changed
-- after the HUD exists keeps the old icon on every board until the cache is cleared.
local function refresh_item_icons(hud, avatar_unit)
    local equipment_state = avatar_unit and EntityAux.state(avatar_unit, "equipment")
    local slots = equipment_state and equipment_state.slots

    if not slots then
        return
    end

    local talisman = slots.talisman and slots.talisman.item_id or false
    local relic = slots.relic and slots.relic.item_id or false

    if hud.talisman ~= talisman then
        hud.talisman = nil
    end

    if hud.relic ~= relic then
        hud.relic = nil
    end
end

Mods.hook:set_object_path("PlayerHud", "update_widget", function(orig, self, dt, go_id, ...)
    local player_info = PlayerManager:get_player_info(go_id)

    refresh_item_icons(self, player_info and player_info.avatar_unit)

    return orig(self, dt, go_id, ...)
end, MOD_NAME .. ".PlayerHud.update_widget", MOD_NAME)

