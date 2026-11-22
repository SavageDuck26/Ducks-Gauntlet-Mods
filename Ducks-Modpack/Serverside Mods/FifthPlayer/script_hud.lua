-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: FifthPlayer, part 6 -- keep a virtual player's HUD widget.
--
--   Taking the host out of the four-slot array makes the engine's four-entry pass clear its widget
--   from hud_widgets, and the five-entry pass right after sees "not dirty" (game_hud.lua:160-178),
--   so the widget never comes back. Rebuild the WIDGET LIST from the cached PlayerHud objects in
--   party order: nothing is destroyed and no HUD is constructed.
-- =================================================================================================

local MOD_NAME, _ = Mods.init_mod()

local INVALID_GO_ID = rawget(_G, "INVALID_GAME_OBJECT_ID") or 65535

local function log(fmt, ...)
    local message = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)

    local mods = rawget(_G, "Mods")

    if type(mods) == "table" and type(mods.log) == "function" then
        mods.log("INFO", message)
    end

    print("[" .. MOD_NAME .. "] " .. message)
end

local function replace_list(list, values)
    for i = #list, 1, -1 do
        list[i] = nil
    end

    for i, value in ipairs(values) do
        list[i] = value
    end
end

local hud_fixes = 0
local MAX_HUD_FIX_LOGS = 3

Mods.hook:set_object_path("GameHud", "on_party_changed", function(orig, self, players, players_map, avatar_types, players_count, ...)
    local result = orig(self, players, players_map, avatar_types, players_count, ...)

    local widgets = self and self.hud_widgets
    local stats = self and self.stat_widgets
    local objects = self and self.player_hud_objects
    local manager = rawget(_G, "PlayerManager")
    local infos = type(manager) == "table" and manager.player_infos or nil

    if type(widgets) ~= "table" or type(stats) ~= "table" or type(objects) ~= "table"
        or type(infos) ~= "table" then
        return result
    end

    local wanted_widgets = {}
    local wanted_stats = {}
    local expected = 0
    local seen = {}

    for i = 1, #(players or {}) do
        local go_id = players[i]

        -- One widget per player: a party array naming the same player twice would add it twice.
        if go_id ~= INVALID_GO_ID and infos[go_id] ~= nil and not seen[go_id] then
            seen[go_id] = true
            expected = expected + 1

            local hud_obj = objects[go_id]

            if hud_obj == nil or type(hud_obj.get_widget) ~= "function" then
                -- A genuinely new HUD: rebuild_huds is dirty for it, so let the engine handle it.
                return result
            end

            local widget = hud_obj:get_widget()

            if widget == nil then
                return result
            end

            wanted_widgets[#wanted_widgets + 1] = widget

            if type(hud_obj.get_stats_widget) == "function" then
                local stat_widget = hud_obj:get_stats_widget()

                if stat_widget ~= nil then
                    wanted_stats[#wanted_stats + 1] = stat_widget
                end
            end
        end
    end

    if #widgets == expected or #wanted_widgets ~= expected then
        return result
    end

    replace_list(widgets, wanted_widgets)
    replace_list(stats, wanted_stats)

    local stat_container = self.widget_lookup and self.widget_lookup.stat_event_hud_container

    if stat_container and type(stat_container.set_children) == "function" then
        stat_container:set_children(stats)
    end

    if hud_fixes < MAX_HUD_FIX_LOGS then
        hud_fixes = hud_fixes + 1

        log("restored %d HUD widget(s) from the cached HUD objects", expected)
    end

    return result
end, MOD_NAME .. ".GameHud.on_party_changed", MOD_NAME)

log("HUD widget restore installed")
