
local MOD_AUTHOR = "SavageDuck26"
local MOD_DESCRIPTION = "Swap pre-lock boss spawn fields for normal enemies (field kept intact)."

local MOD_NAME = Mods.init_mod()

local SPAWN_FIELD = "gameobjects/spawn_field/spawn_field"

-- boss spawn-field unit_path -> the normal enemy it becomes. Short names; spawn_entity_with_tags
-- resolves them through SHORT_PATHS.
local BOSS_REPLACEMENTS = {
    demon_heavy = "demon_melee",
    spider_queen = "spider_warrior",
}

local function replacement_for(unit_path)
    if not unit_path then
        return nil
    end

    return BOSS_REPLACEMENTS[unit_path] or BOSS_REPLACEMENTS[unit_path:match("([^/]+)$") or ""]
end

-- Deleting the field is unsafe: its flow holds the unit, and a floor teardown then calls
-- Unit.flow_event(nil), crashing the engine. Swap the boss for a normal enemy at spawn time and
-- leave the field and its flow intact.
local function on_spawn_entity_with_tags(orig, params)
    local field_unit = params and params.field_unit

    if field_unit and Unit.is_a(field_unit, SPAWN_FIELD) then
        local replacement = replacement_for(params.unit_path)

        if replacement then
            local original = params.unit_path

            params.unit_path = replacement

            local result = orig(params)

            params.unit_path = original

            return result
        end
    end

    return orig(params)
end

local function attach()
    local flow = rawget(_G, "FlowCallbacks")

    if type(flow) == "table" and type(flow.spawn_entity_with_tags) == "function" then
        Mods.hook:set_object(flow, "spawn_entity_with_tags", on_spawn_entity_with_tags, MOD_NAME .. ".FlowCallbacks.spawn_entity_with_tags", MOD_NAME)
    end
end

attach()

Mods.hook:set_object(_G, "require", function (orig, path, ...)
    local result = orig(path, ...)

    if path == "lua/flow/flow_callbacks" then
        attach()
    end

    return result
end, MOD_NAME .. ".require", MOD_NAME)
