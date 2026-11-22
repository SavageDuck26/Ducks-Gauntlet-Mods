-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: FifthPlayer, part 4 -- the places a player COUNT reaches a four-entry table.
--
--   1. Monster HP: damage_receiver_component.lua:164-167 indexes settings.hitpoints[players_count]
--      and every table has four entries -- clamp to the four-player value.
--   2. Hotjoin prompt: game_hud.lua:546-560 builds four rows while the widget lookup is built for
--      MAX_PLAYERS_COUNT, and add_joining_player (:488-513) writes their fields unguarded.
-- =================================================================================================

local MOD_NAME, _ = Mods.init_mod()

local clamp_logged = false

local function log(fmt, ...)
    local message = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)

    local mods = rawget(_G, "Mods")

    if type(mods) == "table" and type(mods.log) == "function" then
        mods.log("INFO", message)
    end

    print("[" .. MOD_NAME .. "] " .. message)
end

-- Both fixes below are per-board state: every board's DamageReceiverComponent reads the hitpoints
-- table (the completed party mirror re-fires on_party_changed on clients too), and the joining prompt
-- is that board's own HUD. They run wherever the mod is loaded, host or client.
Mods.hook:set_object_path("DamageReceiverComponent", "get_max_hitpoints", function(orig, self, context, players_count, ...)
    local settings = context and context.settings
    local hitpoints = settings and settings.hitpoints

    if type(hitpoints) == "table" and type(players_count) == "number" then
        local max_index = #hitpoints

        if max_index > 0 and players_count > max_index then
            if not clamp_logged then
                clamp_logged = true

                log("hitpoints tables hold %d player counts; clamping so five players share the 4-player value",
                    max_index)
            end

            players_count = max_index
        end
    end

    return orig(self, context, players_count, ...)
end, MOD_NAME .. ".DamageReceiverComponent.get_max_hitpoints", MOD_NAME)

-- remove_joining_player reads info.widgets unguarded (game_hud.lua:515-521), so a row past the
-- GUI's four elements gets inert widgets.
local function inert_widget()
    local widget = { children = {} }

    widget.set_text = function() end
    widget.set_visible = function() end
    widget.set_visible_instant = function() end

    return widget
end

local function joining_widgets_for(lookup)
    local widgets = {
        status_text = inert_widget(),
        join_container = inert_widget(),
        user_name = inert_widget(),
    }

    if type(lookup) == "table" then
        widgets.status_text = lookup.status_text or widgets.status_text
        widgets.join_container = lookup.join_container or widgets.join_container
        widgets.user_name = lookup.user_name or widgets.user_name
    end

    return widgets
end

Mods.hook:set_object_path("GameHud", "setup_joining_widget", function(orig, self, ...)
    local result = orig(self, ...)

    local list = self and self.joining_players
    local cap = _G.MAX_PLAYERS_COUNT or 4
    -- The reference UI lists five prompt rows (the normal game plus one). The network cap may be
    -- higher, but the prompt panel itself stays at the default size: slots 6-8 can join without a
    -- prompt row of their own.
    local fifth_player = rawget(_G, "FifthPlayer")
    local slots = type(fifth_player) == "table" and fifth_player.DEFAULT_SLOTS or 5

    if type(list) ~= "table" or #list >= slots then
        return result
    end

    -- add_joining_player copies the lookup entry, then writes its fields unguarded (:488-513).
    for i = 5, cap do
        local lookup = type(self.joining_widgets_lookup) == "table" and self.joining_widgets_lookup[i] or nil

        if type(lookup) == "table" then
            lookup.status_text = lookup.status_text or inert_widget()
            lookup.join_container = lookup.join_container or inert_widget()
            lookup.user_name = lookup.user_name or inert_widget()
        end
    end

    for i = #list + 1, slots do
        local lookup = type(self.joining_widgets_lookup) == "table" and self.joining_widgets_lookup[i] or nil

        list[i] = {
            is_free = true,
            widgets = joining_widgets_for(lookup),
        }
    end

    log("hotjoin prompt list extended to %d slots", #list)

    return result
end, MOD_NAME .. ".GameHud.setup_joining_widget", MOD_NAME)

log("HP clamp and hotjoin list patch installed")
