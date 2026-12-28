-- =================================================================================================
-- Author: SavageDuck26
-- Purpose: MeteorStorm mod configuration interface
-- =================================================================================================

local MOD_AUTHOR = "SavageDuck26"
local MOD_DESCRIPTION = "MeteorStorm UI"


local MOD_NAME = "MeteorStormUI"

MeteorStorm = MeteorStorm or {}

-- Local variable for current overlay widget
local current_overlay_widget = nil

-- The base script owns the clamps and defaults; an import or preset load just re-derives from CONFIG
function MeteorStorm.load_config()
    MeteorStorm.normalize_config()
end

-- Legacy alias for backwards compatibility
update_meteorstorm_from_config = MeteorStorm.load_config

-- Handle enabled toggle with auto-apply
function toggle_meteorstorm_enabled()
    MeteorStorm.CONFIG.enabled = not MeteorStorm.CONFIG.enabled

    if current_overlay_widget then
        local checkbox_widget = current_overlay_widget:get("enabled_checkbox")
        if checkbox_widget then
            checkbox_widget:set_checked(MeteorStorm.CONFIG.enabled)
        end
    end
end

-- Handle friendly fire toggle with auto-apply
function toggle_meteorstorm_friendly_fire()
    MeteorStorm.CONFIG.friendly_fire = not MeteorStorm.CONFIG.friendly_fire

    if current_overlay_widget then
        local checkbox_widget = current_overlay_widget:get("friendly_fire_checkbox")
        if checkbox_widget then
            checkbox_widget:set_checked(MeteorStorm.CONFIG.friendly_fire)
        end
    end
end

-- Handle follow player toggle with auto-apply
function toggle_meteorstorm_follow_player()
    MeteorStorm.CONFIG.follow_player = not MeteorStorm.CONFIG.follow_player

    if current_overlay_widget then
        local checkbox_widget = current_overlay_widget:get("follow_player_checkbox")
        if checkbox_widget then
            checkbox_widget:set_checked(MeteorStorm.CONFIG.follow_player)
        end
    end
end


local SLIDER_FORMATS = {
    cooldown = "%.1fs",
    start_delay = "%.1fs",
    ramp_time = "%.0fs",
    blast_radius = "%.2f",
}

-- One title, slider and live readout per tunable
local function create_slider_row(key, title, y_pos)
    local limits = MeteorStorm.LIMITS[key]
    local format = SLIDER_FORMATS[key]

    return {
        layout = "horizontal",
        spacing = 12,
        type = "container",
        position = {"center", y_pos},
        children = {
            {
                text_align = "left",
                type = "label",
                text = title,
                font_size = 20,
                color = "yellow",
                size = {210, 45}
            },
            {
                id = key .. "_slider",
                type = "slider",
                inherit = "slider",
                min = limits.min,
                max = limits.max,
                step = limits.step,
                value = MeteorStorm.CONFIG[key],
                size = {300, 45},
                on = {
                    changed = function(widget, value)
                        MeteorStorm.set_option(key, value)

                        local readout = current_overlay_widget and current_overlay_widget:get(key .. "_value")
                        if readout then
                            readout:set_text(string.format(format, MeteorStorm.CONFIG[key]))
                        end
                    end
                }
            },
            {
                id = key .. "_value",
                type = "label",
                text = string.format(format, MeteorStorm.CONFIG[key]),
                font_size = 20,
                color = "white",
                size = {90, 45},
                text_align = "left"
            }
        }
    }
end

-- Function to create MeteorStorm config overlay UI definition
local function create_meteorstorm_config_overlay_ui()
    return {
        css = "gui/default_css",
        id = "meteorstorm_config_overlay_ui",
        position = "center",
        top_priority = 250,
        type = "container",
        size = {"100%", "100%"},
        children = {
            -- Semi-transparent background
            {
                alpha = 0.8,
                bg_img = "black",
                id = "meteorstorm_config_background",
                position = {"center", "top"},
                size = {"100%", "100%"}
            },
            -- Main config container
            {
                bg_img = "menu_standard_background_stone",
                position = {"center", "center"},
                size = {720, 470},
                type = "container",
                children = {
                    -- Enabled checkbox (top left)
                    {
                        layout = "horizontal",
                        spacing = 8,
                        type = "container",
                        position = {"left + 20", "top + 20"},
                        children = {
                            {
                                checked = MeteorStorm.CONFIG.enabled,
                                id = "enabled_checkbox",
                                type = "checkbox",
                                text = "Enabled",
                                size = {120, 40},
                                font_size = 18,
                                on = {
                                    clicked = function()
                                        toggle_meteorstorm_enabled()
                                    end
                                }
                            }
                        }
                    },
                    -- Title
                    {
                        id = "meteorstorm_config_title",
                        type = "label",
                        text = "MeteorStorm Config",
                        font_size = 32,
                        color = "white",
                        position = {"center", "top + 30"},
                        text_align = "center"
                    },
                    -- Instructions
                    {
                        id = "meteorstorm_instructions",
                        type = "label",
                        text = "Cooldown is the gap between meteors once the storm is at full intensity.",
                        font_size = 18,
                        color = "white",
                        position = {"center", "top + 75"},
                        text_align = "center"
                    },
                    {
                        id = "meteorstorm_instructions_2",
                        type = "label",
                        text = "Start Delay is added on the floor's first seconds and fades out over Ramp-Up Time.",
                        font_size = 18,
                        color = "white",
                        position = {"center", "top + 98"},
                        text_align = "center"
                    },
                    create_slider_row("cooldown", "Meteor Cooldown:", "top + 135"),
                    create_slider_row("start_delay", "Start Delay:", "top + 185"),
                    create_slider_row("ramp_time", "Ramp-Up Time:", "top + 235"),
                    create_slider_row("blast_radius", "Blast Radius:", "top + 285"),
                    -- Friendly Fire and Follows Player checkboxes (one row)
                    {
                        layout = "horizontal",
                        spacing = 14,
                        type = "container",
                        position = {"center", "top + 340"},
                        children = {
                            {
                                text_align = "left",
                                type = "label",
                                text = "Friendly Fire:",
                                font_size = 18,
                                color = "white",
                                size = {120, 40}
                            },
                            {
                                checked = MeteorStorm.CONFIG.friendly_fire,
                                id = "friendly_fire_checkbox",
                                type = "checkbox",
                                text = "Enabled",
                                size = {100, 40},
                                font_size = 16,
                                on = {
                                    clicked = function()
                                        toggle_meteorstorm_friendly_fire()
                                    end
                                }
                            },
                            {
                                text_align = "left",
                                type = "label",
                                text = "Follows Player:",
                                font_size = 18,
                                color = "white",
                                size = {135, 40}
                            },
                            {
                                checked = MeteorStorm.CONFIG.follow_player,
                                id = "follow_player_checkbox",
                                type = "checkbox",
                                text = "Enabled",
                                size = {100, 40},
                                font_size = 16,
                                on = {
                                    clicked = function()
                                        toggle_meteorstorm_follow_player()
                                    end
                                }
                            }
                        }
                    },
                    -- Back button
                    {
                        id = "meteorstorm_config_back_button",
                        type = "button",
                        text = "Back",
                        font_size = 20,
                        color = "white",
                        position = {"center", "top + 390"},
                        size = {180, 50},
                        style = "button_standard",
                        on = {
                            clicked = function()
                                MeteorStorm.hide_config()
                            end
                        }
                    }
                }
            }
        }
    }
end

-- Function to show the MeteorStorm config overlay
function MeteorStorm.show_config()
    if current_overlay_widget then
        return -- Already showing
    end
    if not MeteorStorm.loaded then
        return
    end
    
    current_overlay_widget = GUI:load_proto(create_meteorstorm_config_overlay_ui())
    
    GUI:add_modal_widget(current_overlay_widget, GUI.MAIN_CONTROLLER)
end

function MeteorStorm.hide_config()
    if not current_overlay_widget then
        return -- Nothing to hide
    end
        
    GUI:remove_modal_widget(current_overlay_widget)
    
    GUI:destroy_widget(current_overlay_widget)
    current_overlay_widget = nil
end
