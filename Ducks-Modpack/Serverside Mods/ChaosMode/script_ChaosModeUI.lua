local MOD_AUTHOR = "SavageDuck26"
local MOD_DESCRIPTION = "ChaosMode configuration UI"


ChaosMode = ChaosMode or {}

local current_chaos_config_widget = nil

ChaosMode.CONFIG = ChaosMode.CONFIG or {
    enabled = true,
    prevent_backtrack_spawns = true,
    controlled_chaos = false,
    room_stones = 0,
    hallway_stones = 0,
    room_credits = 0,
    hallway_credits = 0,
    boss_enabled = {},
    boss_count = {},
    boss_hallway_count = {},
}

-- Each sub-boss slider caps how many of that sub-boss a single room can be given.
local BOSS_COUNT_MAX = 10
local MAX_CREDITS = 10000

-- Credits are stored as an amount; the slider works in thousands and 0 means "game default".
local function credits_to_slider(credits)
    return (tonumber(credits) or 0) / 1000
end

local function slider_to_credits(value)
    return math.min(MAX_CREDITS, math.floor(value * 10 + 0.5) * 100)
end

local function credits_text(credits)
    local amount = tonumber(credits) or 0

    return amount > 0 and tostring(amount) or "Default"
end

-- Refresh the live value labels (spawner stones and each sub-boss count).
function ChaosMode.update_config_displays()
    if not current_chaos_config_widget or not current_chaos_config_widget.get then
        return
    end

    local room_stones_widget = current_chaos_config_widget:get("room_stones_value")
    if room_stones_widget and room_stones_widget.set_text then
        room_stones_widget:set_text(tostring(ChaosMode.CONFIG.room_stones or 0))
    end

    local hallway_stones_widget = current_chaos_config_widget:get("hallway_stones_value")
    if hallway_stones_widget and hallway_stones_widget.set_text then
        hallway_stones_widget:set_text(tostring(ChaosMode.CONFIG.hallway_stones or 0))
    end

    local room_credits_widget = current_chaos_config_widget:get("room_credits_value")
    if room_credits_widget and room_credits_widget.set_text then
        room_credits_widget:set_text(credits_text(ChaosMode.CONFIG.room_credits))
    end

    local hallway_credits_widget = current_chaos_config_widget:get("hallway_credits_value")
    if hallway_credits_widget and hallway_credits_widget.set_text then
        hallway_credits_widget:set_text(credits_text(ChaosMode.CONFIG.hallway_credits))
    end

    for _, boss in ipairs(ChaosMode.boss_list or {}) do
        local hallway_widget = current_chaos_config_widget:get(boss.id .. "_hallway_count_value")
        if hallway_widget and hallway_widget.set_text then
            hallway_widget:set_text(tostring(ChaosMode.CONFIG.boss_hallway_count[boss.id] or 0))
        end

        local widget = current_chaos_config_widget:get(boss.id .. "_count_value")
        if widget and widget.set_text then
            widget:set_text(tostring(ChaosMode.CONFIG.boss_count[boss.id] or 0))
        end
    end
end

-- One sub-boss row: on/off checkbox, name, then the hallway and room ceilings.
local function create_boss_row(boss, x, y)
    return {
        layout = "horizontal",
        spacing = 8,
        type = "container",
        position = {x, y},
        children = {
            {
                checked = ChaosMode.CONFIG.boss_enabled[boss.id] ~= false,
                id = boss.id .. "_checkbox",
                type = "checkbox",
                size = {30, 30},
                on = {
                    clicked = function()
                        local enabled = ChaosMode.CONFIG.boss_enabled[boss.id] ~= false
                        ChaosMode.CONFIG.boss_enabled[boss.id] = not enabled
                        ChaosMode.hide_config()
                        ChaosMode.show_config()
                    end
                }
            },
            {
                text_align = "left",
                type = "label",
                text = boss.label,
                font_size = 16,
                color = "white",
                size = {140, 30}
            },
            {
                id = boss.id .. "_hallway_slider",
                type = "slider",
                inherit = "slider",
                min = 0,
                max = BOSS_COUNT_MAX + 0.1,
                value = ChaosMode.CONFIG.boss_hallway_count[boss.id] or 0,
                size = {130, 30},
                on = {
                    changed = function(widget, value)
                        ChaosMode.CONFIG.boss_hallway_count[boss.id] = math.max(0, math.min(BOSS_COUNT_MAX, math.floor(value + 0.5)))
                        ChaosMode.update_config_displays()
                    end
                }
            },
            {
                id = boss.id .. "_hallway_count_value",
                type = "label",
                text = tostring(ChaosMode.CONFIG.boss_hallway_count[boss.id] or 0),
                font_size = 16,
                color = "white",
                size = {30, 30}
            },
            {
                id = boss.id .. "_count_slider",
                type = "slider",
                inherit = "slider",
                min = 0,
                max = BOSS_COUNT_MAX + 0.1,
                value = ChaosMode.CONFIG.boss_count[boss.id] or 0,
                size = {130, 30},
                on = {
                    changed = function(widget, value)
                        ChaosMode.CONFIG.boss_count[boss.id] = math.max(0, math.min(BOSS_COUNT_MAX, math.floor(value + 0.5)))
                        ChaosMode.update_config_displays()
                    end
                }
            },
            {
                id = boss.id .. "_count_value",
                type = "label",
                text = tostring(ChaosMode.CONFIG.boss_count[boss.id] or 0),
                font_size = 16,
                color = "white",
                size = {30, 30}
            }
        }
    }
end

function ChaosMode.show_config()
    if current_chaos_config_widget then
        return
    end
    if not ChaosMode.loaded then
        return -- Base mod not loaded
    end

    local main_children = {
        -- Title
        {
            id = "chaos_config_title",
            type = "label",
            text = "ChaosMode Config",
            font_size = 30,
            color = "white",
            position = {"center", "top + 22"},
            text_align = "center"
        },

        -- Master switch for everything this mod adds.
        {
            layout = "horizontal",
            spacing = 10,
            type = "container",
            position = {"center", "top + 60"},
            children = {
                {
                    checked = ChaosMode.CONFIG.enabled ~= false,
                    id = "enabled_checkbox",
                    type = "checkbox",
                    size = {30, 30},
                    on = {
                        clicked = function()
                            ChaosMode.CONFIG.enabled = ChaosMode.CONFIG.enabled == false
                            ChaosMode.hide_config()
                            ChaosMode.show_config()
                        end
                    }
                },
                {
                    text_align = "left",
                    type = "label",
                    text = "Enabled",
                    font_size = 20,
                    color = "yellow",
                    size = {140, 30}
                }
            }
        },

        -- Checked = the chaos may spawn in hallways; controlled_chaos is the inverse.
        {
            layout = "horizontal",
            spacing = 10,
            type = "container",
            position = {"center", "top + 100"},
            children = {
                {
                    checked = ChaosMode.CONFIG.controlled_chaos ~= true,
                    id = "allow_hallway_spawns_checkbox",
                    type = "checkbox",
                    size = {30, 30},
                    on = {
                        clicked = function()
                            ChaosMode.CONFIG.controlled_chaos = not ChaosMode.CONFIG.controlled_chaos
                            ChaosMode.hide_config()
                            ChaosMode.show_config()
                        end
                    }
                },
                {
                    text_align = "left",
                    type = "label",
                    text = "Allow Hallway Spawns",
                    font_size = 20,
                    color = "yellow",
                    size = {240, 30}
                }
            }
        },
        {
            id = "allow_hallway_spawns_hint",
            type = "label",
            text = "Checked: regular ChaosMode spawners also appear in hallways.",
            font_size = 13,
            color = "white",
            position = {"center", "top + 132"},
            text_align = "center"
        },

        -- Extra spawner stones, one count per room and one per floor of hallways.
        {
            layout = "horizontal",
            spacing = 10,
            type = "container",
            position = {"center", "top + 168"},
            children = {
                {
                    text_align = "left",
                    type = "label",
                    text = "Room Stones",
                    font_size = 18,
                    color = "yellow",
                    size = {170, 34}
                },
                {
                    id = "room_stones_slider",
                    type = "slider",
                    inherit = "slider",
                    min = 0,
                    max = 10.1,
                    value = ChaosMode.CONFIG.room_stones or 0,
                    size = {130, 34},
                    on = {
                        changed = function(widget, value)
                            ChaosMode.CONFIG.room_stones = math.max(0, math.min(10, math.floor(value + 0.5)))
                            ChaosMode.update_config_displays()
                        end
                    }
                },
                {
                    id = "room_stones_value",
                    type = "label",
                    text = tostring(ChaosMode.CONFIG.room_stones or 0),
                    font_size = 18,
                    color = "white",
                    size = {30, 34}
                }
            }
        },
        {
            layout = "horizontal",
            spacing = 10,
            type = "container",
            position = {"center", "top + 202"},
            children = {
                {
                    text_align = "left",
                    type = "label",
                    text = "Hallway Stones",
                    font_size = 18,
                    color = "yellow",
                    size = {170, 34}
                },
                {
                    id = "hallway_stones_slider",
                    type = "slider",
                    inherit = "slider",
                    min = 0,
                    max = 10.1,
                    value = ChaosMode.CONFIG.hallway_stones or 0,
                    size = {130, 34},
                    on = {
                        changed = function(widget, value)
                            ChaosMode.CONFIG.hallway_stones = math.max(0, math.min(10, math.floor(value + 0.5)))
                            ChaosMode.update_config_displays()
                        end
                    }
                },
                {
                    id = "hallway_stones_value",
                    type = "label",
                    text = tostring(ChaosMode.CONFIG.hallway_stones or 0),
                    font_size = 18,
                    color = "white",
                    size = {30, 34}
                }
            }
        },
        -- Credits: 0 keeps the game's own budget; anything above it is a flat per-encounter amount.
        {
            layout = "horizontal",
            spacing = 10,
            type = "container",
            position = {"center", "top + 236"},
            children = {
                {
                    text_align = "left",
                    type = "label",
                    text = "Room Credits",
                    font_size = 18,
                    color = "yellow",
                    size = {170, 34}
                },
                {
                    id = "room_credits_slider",
                    type = "slider",
                    inherit = "slider",
                    min = 0,
                    max = 10.1,
                    value = credits_to_slider(ChaosMode.CONFIG.room_credits),
                    size = {130, 34},
                    on = {
                        changed = function(widget, value)
                            ChaosMode.CONFIG.room_credits = slider_to_credits(value)
                            ChaosMode.update_config_displays()
                        end
                    }
                },
                {
                    id = "room_credits_value",
                    type = "label",
                    text = credits_text(ChaosMode.CONFIG.room_credits),
                    font_size = 18,
                    color = "white",
                    size = {70, 34}
                }
            }
        },
        {
            layout = "horizontal",
            spacing = 10,
            type = "container",
            position = {"center", "top + 270"},
            children = {
                {
                    text_align = "left",
                    type = "label",
                    text = "Hallway Credits",
                    font_size = 18,
                    color = "yellow",
                    size = {170, 34}
                },
                {
                    id = "hallway_credits_slider",
                    type = "slider",
                    inherit = "slider",
                    min = 0,
                    max = 10.1,
                    value = credits_to_slider(ChaosMode.CONFIG.hallway_credits),
                    size = {130, 34},
                    on = {
                        changed = function(widget, value)
                            ChaosMode.CONFIG.hallway_credits = slider_to_credits(value)
                            ChaosMode.update_config_displays()
                        end
                    }
                },
                {
                    id = "hallway_credits_value",
                    type = "label",
                    text = credits_text(ChaosMode.CONFIG.hallway_credits),
                    font_size = 18,
                    color = "white",
                    size = {70, 34}
                }
            }
        },

        {
            id = "bosses_hint",
            type = "label",
            text = "Hallway sliders are per-floor totals, room sliders per room; each step away is a third as likely.",
            font_size = 13,
            color = "white",
            position = {"center", "top + 306"},
            text_align = "center"
        },
        -- Same 530-wide row as create_boss_row, so the headers sit over their columns.
        {
            id = "boss_columns_header",
            layout = "horizontal",
            spacing = 8,
            type = "container",
            position = {"center", "top + 334"},
            children = {
                { type = "label", text = "", size = {30, 30} },
                { type = "label", text = "", size = {140, 30} },
                { type = "label", text = "Hallways", font_size = 16, color = "yellow", text_align = "center", size = {168, 30} },
                { type = "label", text = "Rooms", font_size = 16, color = "yellow", text_align = "center", size = {168, 30} }
            }
        },
    }

    -- Sub-boss rows are appended last; positions are absolute so draw order does not matter.
    for i, boss in ipairs(ChaosMode.boss_list or {}) do
        table.insert(main_children, create_boss_row(boss, "center", "top + " .. (366 + (i - 1) * 40)))
    end

    -- Back button
    table.insert(main_children, {
        id = "chaos_back_button",
        type = "button",
        text = "Back",
        font_size = 20,
        color = "white",
        position = {"center", "bottom - 25"},
        size = {200, 45},
        style = "button_standard",
        on = {
            clicked = function()
                ChaosMode.hide_config()
            end
        }
    })

    local chaos_config_ui = {
        css = "gui/default_css",
        id = "chaos_config_ui",
        position = "center",
        top_priority = 250,
        type = "container",
        size = {"100%", "100%"},
        children = {
            {
                alpha = 0.7,
                bg_img = "black",
                id = "chaos_config_background",
                position = {"center", "top"},
                size = {"100%", "100%"}
            },
            {
                bg_img = "menu_standard_background_stone",
                position = {"center", "center"},
                size = {1000, 620},
                type = "container",
                children = main_children
            }
        }
    }

    current_chaos_config_widget = GUI:load_proto(chaos_config_ui)
    GUI:add_modal_widget(current_chaos_config_widget, GUI.MAIN_CONTROLLER)
    -- Initialise the value labels to reflect the saved settings.
    ChaosMode.update_config_displays()
end

-- Function to hide chaos config overlay
function ChaosMode.hide_config()
    if not current_chaos_config_widget then
        return
    end

    GUI:remove_modal_widget(current_chaos_config_widget)
    GUI:destroy_widget(current_chaos_config_widget)
    current_chaos_config_widget = nil
end

