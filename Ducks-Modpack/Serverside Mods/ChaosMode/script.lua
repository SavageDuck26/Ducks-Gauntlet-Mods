
local MOD_AUTHOR = "SavageDuck26"
local MOD_VERSION = "4.3.1"
local MOD_DESCRIPTION = "Extra spawner stones and sub-bosses in rooms and hallways"


local MOD_NAME, log_message = Mods.init_mod(nil, "mods/ChaosMode/ChaosMode.lua")
ChaosMode = ChaosMode or {}
ChaosMode.loaded = true

-- Saveable settings
ChaosMode.CONFIG = ChaosMode.CONFIG or {
    enabled = true,
    prevent_backtrack_spawns = true,
    knossos_proximity_cull = true,
    controlled_chaos = false,  -- true = keep the level's spawner groups out of hallways
    room_stones = 0,           -- extra spawner stones per room (0-10)
    hallway_stones = 0,        -- extra spawner stones per floor's hallways (0-10)
    room_credits = 0,          -- 0 = the game's own budget, else a flat encounter budget
    hallway_credits = 0,       -- 0 = the game's own budget, else a flat corridor budget
}

-- Odds a stand/frustum check is skipped, so spawns are not dropped in tight spots.
local FILTER_BYPASS_CHANCE = 0.04

ChaosMode.completed_encounters = ChaosMode.completed_encounters or {}
ChaosMode.player_furthest_y = ChaosMode.player_furthest_y or false

-- Sub-boss enemies ChaosMode can drop into room encounters. Each one is a simple on/off toggle for
-- the player. The ids are the save keys in mod_settings.json, so do not rename existing ones.
ChaosMode.boss_list = ChaosMode.boss_list or {
    {id = "lich"},
    {id = "necromancer"},
    {id = "spider_queen"},
    {id = "demon_heavy"},
}

-- "spider_queen" -> "Spider Queen", so the config UI has something readable to show.
for _, boss in ipairs(ChaosMode.boss_list) do
    boss.label = boss.label or (boss.id:gsub("_", " "):gsub("(%a)([%w]*)", function(first, rest) return first:upper() .. rest end))
end

-- The boss ids are also their unit_paths, so this set marks the groups the sliders own.
ChaosMode.boss_units = ChaosMode.boss_units or {}
for _, boss in ipairs(ChaosMode.boss_list) do
    ChaosMode.boss_units[boss.id] = true
end

-- Per-environment sub-boss units, recorded while the require hook trims the native spawner groups.
ChaosMode.environment_subboss_units = ChaosMode.environment_subboss_units or {}

local BOOLEAN_DEFAULTS = {
    enabled = true,
    prevent_backtrack_spawns = true,
    knossos_proximity_cull = true,
    controlled_chaos = false,
}

-- Saved settings outlive the schema; DucksUI calls this after every import and preset apply.
ChaosMode.load_config = function ()
    if type(ChaosMode.CONFIG) ~= "table" then
        ChaosMode.CONFIG = {}
    end

    local config = ChaosMode.CONFIG

    -- Retired: the old weight-based sub-boss selection, difficulty modes and toggles.
    config.boss_weights = nil
    config.target_subboss_spawns = nil
    config.mode = nil
    config.controlled_chaos_spawners = nil
    config.bosses_enabled = nil

    for key, default in pairs(BOOLEAN_DEFAULTS) do
        if type(config[key]) ~= "boolean" then
            config[key] = default
        end
    end

    config.room_stones = math.max(0, math.min(10, math.floor(tonumber(config.room_stones) or 0)))
    config.hallway_stones = math.max(0, math.min(10, math.floor(tonumber(config.hallway_stones) or 0)))
    config.room_credits = math.max(0, math.min(10000, math.floor((tonumber(config.room_credits) or 0) / 100 + 0.5) * 100))
    config.hallway_credits = math.max(0, math.min(10000, math.floor((tonumber(config.hallway_credits) or 0) / 100 + 0.5) * 100))

    if type(config.boss_enabled) ~= "table" then
        config.boss_enabled = {}
    end

    if type(config.boss_count) ~= "table" then
        config.boss_count = {}
    end

    if type(config.boss_hallway_count) ~= "table" then
        config.boss_hallway_count = {}
    end

    local known = {}

    for _, boss in ipairs(ChaosMode.boss_list) do
        known[boss.id] = true

        if type(config.boss_enabled[boss.id]) ~= "boolean" then
            config.boss_enabled[boss.id] = true
        end

        config.boss_count[boss.id] = math.max(0, math.min(10, math.floor(tonumber(config.boss_count[boss.id]) or 1)))
        config.boss_hallway_count[boss.id] = math.max(0, math.min(10, math.floor(tonumber(config.boss_hallway_count[boss.id]) or 0)))
    end

    for id in pairs(config.boss_enabled) do
        if not known[id] then
            config.boss_enabled[id] = nil
        end
    end

    for id in pairs(config.boss_count) do
        if not known[id] then
            config.boss_count[id] = nil
        end
    end

    for id in pairs(config.boss_hallway_count) do
        if not known[id] then
            config.boss_hallway_count[id] = nil
        end
    end
end

ChaosMode.load_config()

local function is_enabled()
    return ChaosMode.CONFIG.enabled ~= false
end

-- Every group the current environment can field, across all of its floor types. Pulling the whole
-- environment (not just the exact floor type) is what lets a crypt full of mummies still roll a
-- necromancer -- the necromancer group only lists the skeleton/crypt_mixed floor types.
local function collect_environment_groups(self)
    local env_name = DungeonManager:get_current_environment_name()
    local environment_group = self._all_groups and self._all_groups[env_name]

    if not environment_group then
        return {}
    end

    local seen = {}
    local groups = {}

    for _, group_list in pairs(environment_group.floor_type_to_groups) do
        for _, group in ipairs(group_list) do
            if not seen[group] then
                seen[group] = true
                groups[#groups + 1] = group
            end
        end
    end

    return groups
end

-- The sub-boss units the current environment can field and the player has enabled. Their groups are
-- pulled out of the native pool in the require hook, so the unit list is recorded there instead.
local function get_environment_subboss_units()
    local env_name = DungeonManager:get_current_environment_name()
    local units = {}

    for _, unit_path in ipairs(ChaosMode.environment_subboss_units[env_name] or {}) do
        if ChaosMode.CONFIG.boss_enabled[unit_path] then
            units[#units + 1] = unit_path
        end
    end

    return units
end

-- The native spawner units this environment already fields. The Spawner slider drops extra copies
-- of these into rooms; because they are the level's own endless spawners, ColosseumStones still
-- recognises them in spawn_at_point and can swap them for its colosseum stones.
local function get_environment_spawner_units(self)
    local units = {}
    local seen = {}

    for _, group in ipairs(collect_environment_groups(self)) do
        local unit_path = group.is_spawner and group.enemy_infos[1] and group.enemy_infos[1].unit_path

        if unit_path and not seen[unit_path] then
            seen[unit_path] = true
            units[#units + 1] = unit_path
        end
    end

    return units
end

-- The node of the room encounter currently being built, captured in create_spawn_points so the
-- Spawner stones can be placed straight into that room.
local encounter_node = nil
local hallway_extras = nil

-- snap_to_grid can hand back 1.#INF / nan, and an infinite position hangs the engine forever, so
-- every candidate is checked first (nan fails x == x, infinity fails the magnitude bound).
local function is_finite_position(position)
    if not position then
        return false
    end

    local x, y = position.x, position.y

    if x ~= x or y ~= y then
        return false
    end

    return math.abs(x) < 100000 and math.abs(y) < 100000
end

-- The engine spawns interpolate_increasing(enemy_info.max, PlayerManager:num_players()) of every
-- unit, so a group written as max = {[1] = 4, [4] = 6} quietly grows with the lobby. ChaosMode's
-- additions are meant to be the same fight for 1-4 players, so anything the mod places carries a
-- max that resolves to the same count for every player count.
local function flat_max(count)
    return { [1] = count, [2] = count, [3] = count, [4] = count }
end

-- Find a spot in the node for one extra spawn point, trying hard before giving up: 200 random
-- points inside the node bounds, snapped to the nav grid and validated against the group's radius.
local function find_spawn_point(node, group)
    if not node or not node.world_bounds then
        return nil
    end

    local bounds = node.world_bounds
    local span_x = bounds.max_x - bounds.min_x
    local span_y = bounds.max_y - bounds.min_y
    local radius = group.is_spawner and 3 or 1.5

    for _ = 1, 200 do
        local candidate = Vector3(bounds.min_x + span_x * math.random(), bounds.min_y + span_y * math.random(), 0)
        local position, found = QueryManager.nav_grid:snap_to_grid(candidate, 10, -50, 50)

        if found and is_finite_position(position) and QueryManager:can_stand_here(position, radius) then
            return {
                position = Vector3Aux.box({}, position),
                group = group,
                -- Corridor points are spawned by ProceduralSpawningManager.update, which only picks
                -- a point with a time_to_spawn (or one just outside the frustum).
                time_to_spawn = 0,
            }
        end
    end

    return nil
end

-- Drop the Spawner Stones slider's stones into the node as their own spawn points.
local function add_stones(self, node, spawn_points, slider)
    local units = get_environment_spawner_units(self)

    if #units == 0 then
        return
    end

    slider = math.max(0, math.min(10, math.floor(tonumber(slider) or 0)))

    if slider == 0 then
        return
    end

    -- The slider is a per-node ceiling, not a fixed count: rolling the number here is what stops
    -- every room and hallway in a floor being a carbon copy of the last one.
    local count = math.random(math.ceil(slider / 2), slider)

    for _ = 1, count do
        local spawn_point = find_spawn_point(node, {
            -- Mirrors the engine's expanded spawner group, so ColosseumStones sees a normal endless
            -- spawner and swaps it for one of its own stones.
            is_spawner = true,
            enemy_infos = {
                {
                    unit_path = units[math.random(#units)],
                    max = flat_max(1),
                },
            },
        })

        if spawn_point then
            spawn_points[#spawn_points + 1] = spawn_point
        end
    end
end

-- The slider is a hard ceiling: the value itself is the most likely count and each step below it
-- is a third as likely. A slider of 0 still means none.
local function roll_weighted_count(peak)
    peak = math.max(0, math.min(10, math.floor(tonumber(peak) or 0)))

    if peak == 0 then
        return 0
    end

    local weights = {}
    local total = 0

    for count = 0, peak do
        weights[count] = (1 / 3) ^ (peak - count)
        total = total + weights[count]
    end

    local roll = math.random() * total

    for count = 0, peak do
        roll = roll - weights[count]

        if roll <= 0 then
            return count
        end
    end

    return peak
end

-- Drop each enabled sub-boss into the node as its own spawn points, weighted around the slider.
local function add_subbosses(self, node, spawn_points, boss_counts)
    for _, unit_path in ipairs(get_environment_subboss_units()) do
        local count = roll_weighted_count(boss_counts[unit_path])

        for _ = 1, count do
            local spawn_point = find_spawn_point(node, {
                enemy_infos = {
                    {
                        unit_path = unit_path,
                        max = flat_max(1),
                    },
                },
            })

            if spawn_point then
                spawn_points[#spawn_points + 1] = spawn_point
            end
        end
    end
end

-- Hallway sliders are per-floor totals: build them once, then drop each extra on a random
-- corridor node. Applying the slider to every node is what produced dozens of spawns a floor.
local function corridor_nodes()
    local nodes = {}

    for _, node in ipairs((DungeonManager and DungeonManager.nodes) or {}) do
        if node.type == "blocks" and node.tag ~= "encounter" then
            nodes[#nodes + 1] = node
        end
    end

    return nodes
end

local function add_hallway_extra(extras, nodes, group)
    local node = nodes[math.random(#nodes)]
    local list = extras[node]

    if not list then
        list = {}
        extras[node] = list
    end

    list[#list + 1] = group
end

local function build_hallway_extras(self)
    hallway_extras = {}

    local nodes = corridor_nodes()

    if #nodes == 0 then
        return
    end

    local stones_slider = math.max(0, math.min(10, math.floor(tonumber(ChaosMode.CONFIG.hallway_stones) or 0)))
    local units = get_environment_spawner_units(self)

    if stones_slider > 0 and #units > 0 then
        for _ = 1, math.random(math.ceil(stones_slider / 2), stones_slider) do
            add_hallway_extra(hallway_extras, nodes, {
                is_spawner = true,
                enemy_infos = {
                    {
                        unit_path = units[math.random(#units)],
                        max = flat_max(1),
                    },
                },
            })
        end
    end

    for _, unit_path in ipairs(get_environment_subboss_units()) do
        for _ = 1, roll_weighted_count(ChaosMode.CONFIG.boss_hallway_count[unit_path]) do
            add_hallway_extra(hallway_extras, nodes, {
                enemy_infos = {
                    {
                        unit_path = unit_path,
                        max = flat_max(1),
                    },
                },
            })
        end
    end
end

_G.endlessshop_config = _G.endlessshop_config or {}
_G.endlessshop_config.dead_broke = _G.endlessshop_config.dead_broke or false

-- =================================================================================================
-- Knossos proximity culling: only allow spawning in nodes connected to player
-- =================================================================================================
local cached_allowed_nodes = nil
local cached_player_nodes = {}

local function rebuild_allowed_spawn_nodes()
    if not DungeonManager or not DungeonManager.targets then
        return nil
    end

    local allowed = {}
    local MAX_HOPS = 1 -- player node -> corridor -> adjacent room

    for unit, info in pairs(DungeonManager.targets) do
        if info and info.node then
            -- BFS from player node up to MAX_HOPS
            local queue = { { node = info.node, depth = 0 } }
            local visited = { [info.node] = true }
            local head = 1

            while head <= #queue do
                local current = queue[head]
                head = head + 1
                allowed[current.node] = true

                if current.depth < MAX_HOPS and current.node.neighbors then
                    for _, neighbor_info in ipairs(current.node.neighbors) do
                        if neighbor_info.node and not visited[neighbor_info.node] then
                            visited[neighbor_info.node] = true
                            queue[#queue + 1] = { node = neighbor_info.node, depth = current.depth + 1 }
                        end
                    end
                end
            end
        end
    end

    if not next(allowed) then
        return nil
    end

    return allowed
end

local function get_allowed_spawn_nodes()
    if not DungeonManager or not DungeonManager.targets then
        return nil
    end

    -- Check if any player changed node since last rebuild
    local changed = false

    for unit, info in pairs(DungeonManager.targets) do
        if info and info.node then
            if cached_player_nodes[unit] ~= info.node then
                changed = true
                break
            end
        end
    end

    if not changed and cached_allowed_nodes then
        -- Also check for removed players
        for unit, _ in pairs(cached_player_nodes) do
            if not DungeonManager.targets[unit] then
                changed = true
                break
            end
        end
    end

    if not changed and cached_allowed_nodes then
        return cached_allowed_nodes
    end

    -- Rebuild player node snapshot
    cached_player_nodes = {}
    for unit, info in pairs(DungeonManager.targets) do
        if info and info.node then
            cached_player_nodes[unit] = info.node
        end
    end

    cached_allowed_nodes = rebuild_allowed_spawn_nodes()
    return cached_allowed_nodes
end

local function is_node_near_players(node)
    if not ChaosMode.CONFIG.knossos_proximity_cull then
        return true
    end
    if not node then
        return true
    end
    -- Only cull when Knossos branching is active.
    -- NOTE: Knossos is an optional mod, so its global may not exist at all.
    -- strict.lua errors on reading an undeclared global, so read it with rawget.
    local knossos = rawget(_G, "Knossos")
    if not knossos or not knossos.CONFIG or not knossos.CONFIG.enabled then
        return true
    end

    local allowed = get_allowed_spawn_nodes()
    if not allowed then
        return true
    end

    return allowed[node] == true
end

local function is_backtrack_spawn_position(position)
    if not ChaosMode.CONFIG.prevent_backtrack_spawns then
        return false
    end
    
    if not PartyManager or not PartyManager.get_team_position then
        return false
    end
    
    local team_pos = PartyManager:get_team_position()
    if not team_pos then
        return false
    end
    
    local current_furthest_y = ChaosMode.player_furthest_y
    if not current_furthest_y or current_furthest_y == false or team_pos.y > current_furthest_y then
        ChaosMode.player_furthest_y = team_pos.y
        current_furthest_y = team_pos.y
    end
    
    local backtrack_threshold = 15
    if current_furthest_y and current_furthest_y ~= false and position.y < (current_furthest_y - backtrack_threshold) then
        return true
    end
    
    local completed_encounters = ChaosMode.completed_encounters or {}
    if DungeonManager and DungeonManager.nodes then
        local spawn_node = DungeonManager:get_node_at(position, false)
        if spawn_node then
            for completed_node, _ in pairs(completed_encounters) do
                if completed_node and completed_node.world_bounds then
                    local completed_center_y = completed_node.world_bounds.cy
                    if position.y < completed_center_y - 5 then
                        return true
                    end
                end
            end
        end
    end
    
    return false
end

Mods.hook:set_object(_G, "require", function(orig, path, ...)
    if path == "lua/settings/encounter_settings" then
        local result = orig(path, ...)

        if not result or not is_enabled() then
            return result
        end

        -- Credits are set in the ProceduralSpawningManager hooks below; altering the cost tables
        -- directly broke their ratios.

        -- unload_module is a no-op in release, so this cached table is re-required every floor and
        -- must not be edited in place; copy the spawner groups and leave the cache as it shipped.
        if result[4] then
            local all_groups = {}
            local subboss_units_by_env = {}

            for env_name, env in pairs(result[4]) do
                local floor_types = {}
                local subboss_units = {}
                local subboss_seen = {}

                for floor_type, groups in pairs(env.floor_type_to_groups) do
                    local cloned_groups = {}

                    for _, group in ipairs(groups) do
                        local first_info = group.enemy_infos and group.enemy_infos[1]
                        local unit_path = first_info and first_info.unit_path
                        local is_subboss = unit_path and ChaosMode.boss_units[unit_path]

                        if is_subboss then
                            -- The sliders own sub-bosses: drop them from the native pool so a room's
                            -- credit budget buys other enemies instead of one expensive boss.
                            if not subboss_seen[unit_path] then
                                subboss_seen[unit_path] = true
                                subboss_units[#subboss_units + 1] = unit_path
                            end
                        elseif group.is_spawner then
                            -- table.clone copies the group's plain tables, so the cache stays pristine.
                            group = table.clone(group)

                            if group.enemy_infos then
                                -- The engine expands a spawner group into
                                -- interpolate_increasing(max, num_players()) copies before spawning
                                -- it, so a 4-player lobby silently gets extra towers out of the
                                -- level's own spawners. Pin the copy to its 1-player amount; the
                                -- Spawner Stones slider is then the only flat source of extra towers.
                                for _, enemy_info in ipairs(group.enemy_infos) do
                                    if enemy_info.max then
                                        local flat = math.interpolate_increasing(enemy_info.max, 1)

                                        for k in pairs(enemy_info.max) do
                                            enemy_info.max[k] = flat
                                        end
                                    end
                                end
                            end

                            if not ChaosMode.CONFIG.controlled_chaos and not group.can_spawn_in_corridors then
                                local allow = true
                                if env_name == "d01_caves" then
                                    if group.enemy_infos then
                                        for _, enemy_info in ipairs(group.enemy_infos) do
                                            if enemy_info.unit_path and string.find(enemy_info.unit_path, "_t1") then
                                                allow = false -- Exclude tier 1 spawners in caves
                                                break
                                            end
                                        end
                                    end
                                end
                                if allow then
                                    group.can_spawn_in_corridors = true -- Actual Chaos
                                end
                            end
                        end

                        if not is_subboss then
                            cloned_groups[#cloned_groups + 1] = group
                        end
                    end

                    floor_types[floor_type] = cloned_groups
                end

                -- The environment table carries nothing but the group lists.
                all_groups[env_name] = { floor_type_to_groups = floor_types }
                subboss_units_by_env[env_name] = subboss_units
            end

            ChaosMode.environment_subboss_units = subboss_units_by_env

            return { result[1], result[2], result[3], all_groups }
        end

        return result
    end
    
    local result = orig(path, ...)
    -- =================================================================================================
    if path == "lua/managers/encounter_manager" then
        Mods.hook:set_object_path("EncounterManager", "stop_encounter", function(orig, self, node, ...)
            if node then
                local completed = ChaosMode.completed_encounters
                if completed then
                    completed[node] = true
                end
            end
            
            return orig(self, node, ...)
        end, MOD_NAME .. ".EncounterManager.stop_encounter", MOD_NAME)
    end
    -- =================================================================================================
    if path == "lua/managers/procedural_spawning_manager" then
        
        Mods.hook:set_object_path("ProceduralSpawningManager", "clear", function(orig, self, ...)
            ChaosMode.completed_encounters = {}
            ChaosMode.player_furthest_y = false
            cached_allowed_nodes = nil
            cached_player_nodes = {}
            hallway_extras = nil
            
            return orig(self, ...)
        end, MOD_NAME .. ".ProceduralSpawningManager.clear", MOD_NAME)

        -- The engine expands every unit by player count when it spawns
        -- (interpolate_increasing(enemy_info.max, PlayerManager:num_players())), so a 2-4 player
        -- lobby silently fields ~1.5-2x the enemies. Re-pin each group to its 1-player amounts so
        -- the fight is the same for 1-4 players; the mod's own stones/sub-bosses are flat already
        -- (see flat_max).
        Mods.hook:set_object_path("ProceduralSpawningManager", "select_groups", function(orig, self, node, credits, is_encounter, ...)
            local groups = orig(self, node, credits, is_encounter, ...)

            if is_enabled() and groups then
                for i, group in ipairs(groups) do
                    -- Copies, not in-place edits: the group tables are shared with the engine's
                    -- settings and with the credit pass that already ran in orig.
                    local pinned = table.clone(group)
                    local enemy_infos = {}

                    for j, enemy_info in ipairs(group.enemy_infos) do
                        local info = table.clone(enemy_info)
                        info.max = flat_max(math.interpolate_increasing(enemy_info.max, 1))
                        enemy_infos[j] = info
                    end

                    pinned.enemy_infos = enemy_infos
                    groups[i] = pinned
                end
            end

            return groups
        end, MOD_NAME .. ".ProceduralSpawningManager.select_groups", MOD_NAME)

        Mods.hook:set_object_path("ProceduralSpawningManager", "create_spawn_points", function(orig, self, node, create_for_encounters, spawn_death, ...)
            if create_for_encounters then
                encounter_node = node
            end

            -- No creation-time cull here: this runs for every node while the players are still at
            -- the entrance, so Knossos proximity and backtrack checks skipped most of the floor's
            -- corridor spawns before orig ever ran. spawn_at_point culls each point when it pops.
            local result = orig(self, node, create_for_encounters, spawn_death, ...)

            -- Corridor spawn points go straight into self._spawn_points; rooms are built by
            -- build_encounter. The hallway sliders are per-floor totals spread over these nodes.
            if is_enabled() and not create_for_encounters and not spawn_death and self._spawn_points then
                if hallway_extras == nil then
                    build_hallway_extras(self)
                end

                for _, group in ipairs(hallway_extras[node] or {}) do
                    local spawn_point = find_spawn_point(node, group)

                    if spawn_point then
                        self._spawn_points[#self._spawn_points + 1] = spawn_point
                    end
                end
            end

            return result
        end, MOD_NAME .. ".ProceduralSpawningManager.create_spawn_points", MOD_NAME)

        -- Spawner stones and the room sub-bosses get their own pass: once the engine has placed the
        -- room's mobs, the sliders add their counts as extra spawn points. build_encounter stores
        -- the very spawn_points table the wave spawns, so anything appended here is picked up by
        -- start_first_encounter_wave.
        Mods.hook:set_object_path("ProceduralSpawningManager", "build_encounter", function(orig, self, spawn_points, credits, ...)
            orig(self, spawn_points, credits, ...)

            if not is_enabled() then
                return
            end

            add_stones(self, encounter_node, spawn_points, ChaosMode.CONFIG.room_stones)
            add_subbosses(self, encounter_node, spawn_points, ChaosMode.CONFIG.boss_count)
        end, MOD_NAME .. ".ProceduralSpawningManager.build_encounter", MOD_NAME)

        Mods.hook:set_object_path("ProceduralSpawningManager", "spawn_at_point", function(orig, self, spawn_point, setup_info, ...)
            if not is_enabled() then
                return orig(self, spawn_point, setup_info, ...)
            end

            if spawn_point and spawn_point.position then
                local position = Vector3Aux.unbox(spawn_point.position)
                
                -- Knossos proximity culling
                if ChaosMode.CONFIG.knossos_proximity_cull then
                    local spawn_node = DungeonManager:get_node_at(position, false)
                    if spawn_node and not is_node_near_players(spawn_node) then
                        return
                    end
                end
                
                -- Backtrack prevention
                if ChaosMode.CONFIG.prevent_backtrack_spawns then
                    if is_backtrack_spawn_position(position) then
                        return
                    end
                end
            end
            
            return orig(self, spawn_point, setup_info, ...)
        end, MOD_NAME .. ".ProceduralSpawningManager.spawn_at_point", MOD_NAME)

        -- 0 in the UI means "keep the game's own budget"; above it the selected amount is a cap.
        Mods.hook:set_object_path("ProceduralSpawningManager", "get_encounter_credits", function(orig, self, ...)
            local credits = orig(self, ...)
            local override = tonumber(ChaosMode.CONFIG.room_credits) or 0

            if not is_enabled() or override <= 0 then
                return credits
            end

            return math.min(credits, override)
        end, MOD_NAME .. ".ProceduralSpawningManager.get_encounter_credits", MOD_NAME)

        Mods.hook:set_object_path("ProceduralSpawningManager", "get_corridor_credits", function(orig, self, ...)
            local credits = orig(self, ...)
            local override = tonumber(ChaosMode.CONFIG.hallway_credits) or 0

            if not is_enabled() or override <= 0 then
                return credits
            end

            return math.min(credits, override)
        end, MOD_NAME .. ".ProceduralSpawningManager.get_corridor_credits", MOD_NAME)

        -- The endless ramp raises the engine's credit multiplier every floor. Hold the three lava
        -- finale floors (16-18) at floor 15's multiplier (3.8x) so they do not flood the hallways.
        local ENDLESS_LAVA_FIRST = 16
        local ENDLESS_LAVA_LAST = 18
        local ENDLESS_LAVA_MULTIPLIER = 1 + (ENDLESS_LAVA_FIRST - 2) * 2 / 10

        Mods.hook:set_object_path("ProceduralSpawningManager", "set_encounter_credits_multiplier", function(orig, self, multiplier, ...)
            if is_enabled() and Game and Game.get_game_type and Game:get_game_type() == _G.GAME_TYPE_ENDLESS then
                local floor_index = EndlessServer and EndlessServer:get_floor_index()

                if floor_index and floor_index >= ENDLESS_LAVA_FIRST and floor_index <= ENDLESS_LAVA_LAST then
                    multiplier = math.min(multiplier, ENDLESS_LAVA_MULTIPLIER)
                end
            end

            return orig(self, multiplier, ...)
        end, MOD_NAME .. ".ProceduralSpawningManager.set_encounter_credits_multiplier", MOD_NAME)

        -- disable stand/frustum checks probabilistically according to above
        Mods.hook:set_object_path("QueryManager", "can_stand_here", function(orig, self, position, radius, ...)
            if is_enabled() and math.random() <= FILTER_BYPASS_CHANCE then
                return true
            end
            return orig(self, position, radius, ...)
        end, MOD_NAME .. ".QueryManager.can_stand_here", MOD_NAME)
        Mods.hook:set_object_path("CameraManager", "is_position_inside_frustum", function(orig, self, position, ...)
            if is_enabled() and math.random() <= FILTER_BYPASS_CHANCE then
                return false, 10
            end
            return orig(self, position, ...)
        end, MOD_NAME .. ".CameraManager.is_position_inside_frustum", MOD_NAME)
    end
    
    return result
end, MOD_NAME .. ".require", MOD_NAME)
