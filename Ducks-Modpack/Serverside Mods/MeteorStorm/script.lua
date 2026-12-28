
local MOD_AUTHOR = "SavageDuck26"
local MOD_VERSION = "2.8.0"
local MOD_DESCRIPTION = "Adds lava levels meteors"


local MOD_NAME, log_message = Mods.init_mod(nil, "mods/MeteorStorm/MeteorStorm.lua")
MeteorStorm = MeteorStorm or {}

MeteorStorm.loaded = true

-- Slider bounds; set_option snaps to step so the UI and the saved JSON agree
MeteorStorm.LIMITS = {
	cooldown = { min = 0.1, max = 8, step = 0.1 },
	start_delay = { min = 0, max = 4, step = 0.1 },
	ramp_time = { min = 5, max = 60, step = 5 },
	blast_radius = { min = 1, max = 6, step = 0.05 },
}

local DEFAULTS = {
	enabled = true,
	friendly_fire = true,
	follow_player = false,
	cooldown = 2,
	start_delay = 1,
	ramp_time = 30,
	blast_radius = 2.75,
}

-- Seconds a firebomb spends falling; the firebomb settings replace it with the real value
MeteorStorm.strike_time = 2

MeteorStorm.CONFIG = MeteorStorm.CONFIG or {}

-- Saves from before 2.8.0 stored a difficulty name instead of the sliders
local LEGACY_DIFFICULTIES = {
	Easy = { cooldown = 2, start_delay = 4, ramp_time = 60, blast_radius = 2.5 },
	Medium = { cooldown = 1, start_delay = 2, ramp_time = 30, blast_radius = 2.75 },
	Hard = { cooldown = 0.5, start_delay = 1, ramp_time = 15, blast_radius = 3 },
	Impossible = { cooldown = 0.25, start_delay = 0.4, ramp_time = 7.5, blast_radius = 3.25 },
	Hell = { cooldown = 0.1, start_delay = 0.2, ramp_time = 3.5, blast_radius = 3.5 },
}

function MeteorStorm.set_option(key, value)
	local limits = MeteorStorm.LIMITS[key]

	if value < limits.min then
		value = limits.min
	elseif value > limits.max then
		value = limits.max
	end

	MeteorStorm.CONFIG[key] = tonumber(string.format("%.2f", math.floor(value / limits.step + 0.5) * limits.step))
end

function MeteorStorm.normalize_config()
	local config = MeteorStorm.CONFIG
	local legacy = LEGACY_DIFFICULTIES[config.difficulty]

	config.difficulty = nil

	if legacy then
		for key, value in pairs(legacy) do
			config[key] = value
		end
	end

	for key in pairs(MeteorStorm.LIMITS) do
		MeteorStorm.set_option(key, tonumber(config[key]) or DEFAULTS[key])
	end

	if config.enabled == nil then
		config.enabled = DEFAULTS.enabled
	end

	if config.friendly_fire == nil then
		config.friendly_fire = DEFAULTS.friendly_fire
	end

	if config.follow_player == nil then
		config.follow_player = DEFAULTS.follow_player
	end
end

MeteorStorm.normalize_config()


local function get_current_config()
	local config = MeteorStorm.CONFIG

	return {
		cooldown_min = config.cooldown,
		time_until_max = config.ramp_time,
		cooldown_range_min = { [1] = config.start_delay, [4] = config.start_delay },
		cooldown_range_max = { [1] = config.start_delay, [4] = config.start_delay },
		RAD_SETTING = config.blast_radius,
	}
end

-- AIDirector copies spawn_firebombs out of this table when a floor starts, never again, so the
-- sliders only reach it if this runs on every floor and not just when the module is first required
local function apply_floor_settings()
	local config = get_current_config()

	local lava_endless_firebomb_settings = {
		spawn_interval_min = {
			[1] = 10,
			[4] = 10,
		},
		spawn_interval_max = {
			[1] = 15,
			[4] = 15,
		},
		count_min = {
			[1] = 4,
			[4] = 8,
		},
		count_max = {
			[1] = 15,
			[4] = 30,
		},
		monsters = {},
		spawn_firebombs = {
			cooldown_min = config.cooldown_min,
			time_until_max = config.time_until_max,
			cooldown_range_min = config.cooldown_range_min,
			cooldown_range_max = config.cooldown_range_max,
		},
	}
	AIFloorSettings.lava_endless_01_temple = lava_endless_firebomb_settings
	AIFloorSettings.lava_endless_02_demon = lava_endless_firebomb_settings
	AIFloorSettings.lava_endless_03_temple_mixed = lava_endless_firebomb_settings
	AIFloorSettings.lava_endless_04_demon_mixed = lava_endless_firebomb_settings
end

Mods.hook:set_object(_G, "require", function(orig, path, ...)
    local result = orig(path, ...)
	
	local is_enabled = MeteorStorm.CONFIG.enabled
	if not is_enabled then
		return result
	end
	
	if path == "lua/settings/ai_settings" and AIFloorSettings and result then
		apply_floor_settings()
	end

	if path == "gameobjects/procedural_floors/firebomb" and result then
		local config = get_current_config()

		local start_ability = result.abilities.firebomb_start
		if start_ability and start_ability.duration then
			-- ability_aux rewrites this duration to seconds once a firebomb unit is set up, so accept either
			local duration = start_ability.duration
			MeteorStorm.strike_time = duration > 10 and duration / (_G.ANIMFRAMES_PER_SECOND or 30) or duration
		end

		local event = result.abilities.firebomb_explode.events and result.abilities.firebomb_explode.events[1]
		if event then
			event.friendly_fire = MeteorStorm.CONFIG.friendly_fire
			event.radius = config.RAD_SETTING
		end
	end
	return result
end, MOD_NAME .. ".require", MOD_NAME)

local FIREBOMB_PATH = "gameobjects/procedural_floors/firebomb"

local function random_player()
	local chosen, count = nil, 0

	for _, player_info in PlayerManager:avatars_iterator() do
		local avatar_unit = player_info.avatar_unit

		if DamageReceiverComponent.is_alive(avatar_unit) then
			count = count + 1

			if math.random(count) == 1 then
				chosen = avatar_unit
			end
		end
	end

	return chosen
end

local function drop_meteor()
	local avatar_unit = random_player()
	local position = avatar_unit and QueryManager:snap_to_navgrid(UnitAux.unit_center(avatar_unit), 0.5, 8)
	local entity_spawner = FlowCallbacks.state_game.entity_spawner
	local meteor = position and entity_spawner:spawn_entity(FIREBOMB_PATH, position, Unit.world_rotation(avatar_unit, 0))

	if not meteor then
		return
	end

	NetworkUnitSynchronizer:add(meteor)

	-- immediate, so it does not re-enter the anchor hook below
	EntityAux.command_master_immediately(meteor, "ability", "execute_ability", TempTableFactory:get_map("ability_name", "firebomb_start"))

	Game.scheduler:delay_action(MeteorStorm.strike_time + 1, function()
		if Unit.alive(meteor) then
			entity_spawner:despawn_entity(meteor)
		end
	end)
end

Mods.hook:set_object_path("EntityAux", "queue_command_master", function(orig, unit, component_name, command_name, data)
	if MeteorStorm.CONFIG.enabled and MeteorStorm.CONFIG.follow_player
		and component_name == "ability" and command_name == "execute_ability"
		and data and data.ability_name == "firebomb_start" then
		return
	end

	return orig(unit, component_name, command_name, data)
end, MOD_NAME .. ".EntityAux.queue_command_master", MOD_NAME)

Mods.hook:set_object_path("AIDirector", "init", function(orig, self, ...)
	apply_floor_settings()

	return orig(self, ...)
end, MOD_NAME .. ".AIDirector.init", MOD_NAME)

Mods.hook:set_object_path("AIDirector", "update", function(orig, self, dt)
	local result = orig(self, dt)
	local config = MeteorStorm.CONFIG

	if config.enabled and config.follow_player and self._firebomb_infos then
		local now = _G.GAME_TIME

		if now >= (self.meteorstorm_next or 0) then
			local elapsed = now - (self._floor_start_time or now)
			local progress = math.saturate((config.ramp_time - elapsed) / config.ramp_time)

			self.meteorstorm_next = now + config.cooldown + progress * config.start_delay
			drop_meteor()
		end
	end

	return result
end, MOD_NAME .. ".AIDirector.update", MOD_NAME)

