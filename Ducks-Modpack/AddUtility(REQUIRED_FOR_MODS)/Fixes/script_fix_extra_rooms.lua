
local MOD_AUTHOR = "SavageDuck26"
local MOD_DESCRIPTION = "Remove preset boss spawn fields that fire before a room locks."

local MOD_NAME = Mods.init_mod()

local SPAWN_FIELD = "gameobjects/spawn_field/spawn_field"

local BOSS_SPAWN_FIELDS = {
    demon_heavy = true,
    spider_queen = true,
}

local function is_boss_field(unit_path)
    if not unit_path then
        return false
    end

    if BOSS_SPAWN_FIELDS[unit_path] then
        return true
    end

    return BOSS_SPAWN_FIELDS[unit_path:match("([^/]+)$") or ""] == true
end

-- Runs once per spawned block/room during level generation. Nested prefab levels are walked too
-- (the original only recurses when a layout has unit_replacements, which none ship with).
local function cull_boss_fields(self, level)
    local world = self.world_proxy:get_world()

    local function process(lvl)
        local doomed = {}

        for _, unit in ipairs(Level.units(lvl)) do
            if Unit.is_a(unit, SPAWN_FIELD) and is_boss_field(Unit.get_data(unit, "unit_path")) then
                doomed[#doomed + 1] = unit
            end
        end

        for _, unit in ipairs(doomed) do
            LevelAux.replace_unit(world, lvl, unit, nil)
        end

        for _, sub_level in LevelAux.nested_levels_iterator(lvl) do
            process(sub_level)
        end
    end

    process(level)
end

Mods.hook:set_object(_G, "require", function (orig, path, ...)
    local result = orig(path, ...)

    if path == "lua/dungeon/dungeon_generator" then
        Mods.hook:set_object_path("DungeonGenerator", "do_unit_replacements", function (orig2, self, level, ...)
            local res = orig2(self, level, ...)

            cull_boss_fields(self, level)

            return res
        end, MOD_NAME .. ".DungeonGenerator.do_unit_replacements", MOD_NAME)
    end

    return result
end, MOD_NAME .. ".require", MOD_NAME)
