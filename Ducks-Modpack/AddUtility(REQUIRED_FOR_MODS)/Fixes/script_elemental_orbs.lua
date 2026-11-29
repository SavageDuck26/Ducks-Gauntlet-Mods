local MOD_AUTHOR = "SavageDuck26"
local MOD_DESCRIPTION = "The speed and heal elementals reach an avatar that is invincible or behind a shield."

local MOD_NAME, log_message = Mods.init_mod()

local BUFF_ORBS = {
    ["gameobjects/carry/elemental_haste"] = true,
    ["gameobjects/carry/elemental_heal"] = true,
}

local function is_buff_orb(entry)
    return entry.ability_name == "explode" and BUFF_ORBS[entry.settings_path] == true
end

-- An invincible avatar's damageable actor is switched to damageable_disabled
-- (base_damage_receiver_component.lua:255), so the sphere query never returns it and the orb's hit
-- never exists; the wizard barrier rejects it in the behind-wall raycast instead. Apply the buff
-- ourselves to the local avatars the query missed.
local function apply_to_missed_avatars(event)
    local settings = event.settings
    local caster_unit = event.caster_unit
    local haste = settings.status_effects and settings.status_effects.haste
    local heal = settings.heal_amount

    if not settings.radius or (not haste and not heal) or not Unit.alive(caster_unit) then
        return
    end

    local hitlist = event.query_info and event.query_info.hitlist or {}
    local origin = Unit.world_position(caster_unit, 0)

    for _, player_info in PlayerManager:local_avatars_iterator() do
        local avatar_unit = player_info.avatar_unit

        if avatar_unit and Unit.alive(avatar_unit) and not hitlist[avatar_unit]
            and Vector3.length(Unit.world_position(avatar_unit, 0) - origin) <= settings.radius then
            if haste then
                EntityAux.call_master(avatar_unit, "status_receiver", "add_status_effect", { haste = haste })
            end

            if heal then
                EntityAux.queue_command_master(avatar_unit, "avatar_damage_receiver", "heal", heal)
            end
        end
    end
end

-- ability_event_handler.lua:1385 -- the hit gate. Covers the frame where the actor filter has not
-- caught up yet, so that hit still lands instead of being thrown away.
Mods.hook:set_object_path("AbilityEventAux", "is_invincible_against", function(orig, unit, hit)
    if is_buff_orb(hit) then
        return false
    end

    return orig(unit, hit)
end, MOD_NAME .. ".AbilityEventAux.is_invincible_against", MOD_NAME)

-- Runs after the event's hits, so query_info.hitlist is exactly what the vanilla hit path covered.
Mods.hook:set_object_path("AbilityEventHandler", "on_event_exit", function(orig, self, event)
    if is_buff_orb(event) then
        apply_to_missed_avatars(event)
    end

    return orig(self, event)
end, MOD_NAME .. ".AbilityEventHandler.on_event_exit", MOD_NAME)

