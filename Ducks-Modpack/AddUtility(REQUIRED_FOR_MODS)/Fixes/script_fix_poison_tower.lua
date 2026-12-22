
local MOD_AUTHOR = "SavageDuck26"
local MOD_DESCRIPTION = "Fixes crashes with poison tower by stopping nil Vector unbox"

local MOD_NAME, log_message = Mods.init_mod()
Mods.hook:set_object(_G, "require", function(orig, path, ...)
    local result = orig(path, ...)
    
    -- Vanilla unboxes target_position_box unguarded in its no-target branch, so a client that was
    -- sent no target (vanilla host, or a cast the host itself had no target for) unboxes nil.
    if path == "lua/ability/animated_physic_queries/projectile_lob_physic_query" then
        Mods.hook:set_object_path("ProjectileLobPhysicQuery", "initiate_frame", function(orig, self, event, dt, world_pose)
            local settings = event.settings

            if not event.target_position_box 
            and not settings.construct_target_position 
            and (settings.random_angle or not Unit.alive(event.target_unit)) then
                local origin = self:calculate_origin(event, world_pose)
                local direction = Quaternion.forward(Matrix4x4.rotation(world_pose))

                event.target_position_box = Vector3Aux.box({}, origin + direction * 10)
            end

            return orig(self, event, dt, world_pose)
        end, MOD_NAME .. ".ProjectileLobPhysicQuery.initiate_frame", MOD_NAME)
    end

    return result
end, MOD_NAME .. ".require", MOD_NAME)

-- Poison tower lob has neither a box nor a live target unit, 
-- so the bare rpc leaves a vanilla client with nothing to aim at, 
-- and ProjectileLobPhysicQuery.initiate_frame unboxes nil.
Mods.hook:set_object_path("AbilityComponent", "execute_ability", function(orig, self, unit, context, ability_data)
    local ability = orig(self, unit, context, ability_data)
    local static_ability = ability and ability.static_ability

    if not static_ability 
    or ability.target_unit 
    or ability.target_position_box 
    or not EntityAux.owned(unit) then
        return ability
    end

    for _, event in ipairs(static_ability.events or {}) do
        if event.type == "projectile_lob" and not event.construct_target_position then
            local caster = ability.caster_unit

            -- The engine's own fallback for a dead target (ability_event_handler.lua:904-908).
            ability.target_position_box = Vector3Aux.box({}, Unit.world_position(caster, 0) + UnitAux.unit_forward(caster) * 5)

            break
        end
    end

    return ability
end, MOD_NAME .. ".AbilityComponent.execute_ability", MOD_NAME)
