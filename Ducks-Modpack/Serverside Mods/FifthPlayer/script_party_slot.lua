-- =================================================================================================
-- Author:  SavageDuck26
-- Purpose: FifthPlayer, part 2b -- virtual party slots 5-8, in Lua only.
--
--   The party arrays stay 4 wide, so every player past them gets a slot from this file. Engine call
--   sites that need one: get_player_index (game_server.lua:196, the drop-in entrance index),
--   add_player (:746, :780), assign_player_type (players_type[slot]) and update_players_count.
--   PartyManager.party_data is the mirror every listener reads (HUD, DifficultyManager, damage
--   scaling), and it is completed from PlayerManager on every board.
-- =================================================================================================

local MOD_NAME, _ = Mods.init_mod()

local SLOTS = 8

local log_lines = 0
local MAX_LOG_LINES = 12

local function log(fmt, ...)
    if log_lines >= MAX_LOG_LINES then
        return
    end

    log_lines = log_lines + 1

    local message = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)

    local mods = rawget(_G, "Mods")

    if type(mods) == "table" and type(mods.log) == "function" then
        mods.log("INFO", message)
    end

    print("[" .. MOD_NAME .. "] " .. message)
end

FifthPlayer = FifthPlayer or {}

-- Host side: player_go_id -> virtual slot, and the hero each virtual slot is using.
FifthPlayer.virtual_slots = FifthPlayer.virtual_slots or {}
FifthPlayer.virtual_types = FifthPlayer.virtual_types or {}

local virtual_slots = FifthPlayer.virtual_slots
local virtual_types = FifthPlayer.virtual_types

local function live_virtual_count()
    local count = 0

    for _ in pairs(virtual_slots) do
        count = count + 1
    end

    return count
end

-- The party object's own arrays are 4 wide, so virtual slots start right after them. That is NOT
-- necessarily SLOTS: with the cap at 6 the first virtual player still gets slot 5, and the second 6.
local ENGINE_SLOTS = 4
local FIRST_VIRTUAL_SLOT = ENGINE_SLOTS + 1

local function free_virtual_slot()
    for slot = FIRST_VIRTUAL_SLOT, SLOTS do
        local taken = false

        for _, used in pairs(virtual_slots) do
            if used == slot then
                taken = true

                break
            end
        end

        if not taken then
            return slot
        end
    end
end

FifthPlayer.free_virtual_slot = free_virtual_slot

-- Can the party hold one more player? The same question the add_player gate below answers, exposed
-- for the other files. Before the party object exists (a host sitting in the lobby) the answer is
-- yes: the peer with no panel is a future drop-in, not a player to refuse.
local INVALID_GO_ID = rawget(_G, "INVALID_GAME_OBJECT_ID") or 65535

function FifthPlayer.has_party_room()
    local manager = rawget(_G, "PartyLeadManager")
    local data = type(manager) == "table" and manager.party_data or nil
    local players = type(data) == "table" and data.players or nil

    if type(players) ~= "table" then
        return true
    end

    for i = 1, #players do
        if players[i] == INVALID_GO_ID then
            return true
        end
    end

    return free_virtual_slot() ~= nil
end

-- Reads the engine's own array directly, so it cannot be confused by our hooks.
local function engine_has_slot(self, player_go_id)
    local players = self and self.party_data and self.party_data.players

    if type(players) ~= "table" then
        return false
    end

    for i = 1, #players do
        if players[i] == player_go_id then
            return true
        end
    end

    return false
end

local function avatar_id_for(avatar_type)
    local avatars = rawget(_G, "AvatarSettings")

    if type(avatars) ~= "table" or type(avatars.avatar_lookup) ~= "table" then
        return nil
    end

    return avatars.avatar_lookup[avatar_type]
end

-- A free replicated slot or a free virtual slot. Before the party object exists (host in the
-- lobby) the answer is yes: the panel-less peer is a future drop-in.
local function is_host()
    return rawget(_G, "is_host_ducks_mods") == true
end

Mods.hook:set_object_path("PartyLeadManager", "get_player_index", function(orig, self, player_go_id, ...)
    if not is_host() then
        return orig(self, player_go_id, ...)
    end

    local index = orig(self, player_go_id, ...)

    if index then
        return index
    end

    return virtual_slots[player_go_id]
end, MOD_NAME .. ".PartyLeadManager.get_player_index", MOD_NAME)

-- get_players has one reader: GameServer.friend_position, the anchor every revive and drop-in spawn
-- resolves against (game_server.lua:451-494). It scans that array alone, so while the host sits in a
-- virtual slot the array cannot name a living friend: after the party walks into a locked room the
-- revive falls through to the stale last_ground_position and spawns behind the door. Hand the scan
-- the virtual players too, in slot order so the same friend wins on the host every time.
Mods.hook:set_object_path("PartyLeadManager", "get_players", function(orig, self, ...)
    local players = orig(self, ...)
    local manager = rawget(_G, "PlayerManager")

    if not is_host() or type(players) ~= "table" or type(manager) ~= "table"
        or type(manager.get_player_info) ~= "function" then
        return players
    end

    local by_slot = {}

    for go_id, slot in pairs(virtual_slots) do
        if manager:get_player_info(go_id) then
            by_slot[slot] = go_id
        end
    end

    if next(by_slot) == nil then
        return players
    end

    local all = {}

    for i = 1, #players do
        all[i] = players[i]
    end

    for slot = FIRST_VIRTUAL_SLOT, SLOTS do
        if by_slot[slot] then
            all[#all + 1] = by_slot[slot]
        end
    end

    return all
end, MOD_NAME .. ".PartyLeadManager.get_players", MOD_NAME)

-- The mod user's own player, if it currently holds one of the engine's four slots.
local function local_player_in_party(self)
    local manager = rawget(_G, "PlayerManager")
    local players = self and self.party_data and self.party_data.players

    if type(players) ~= "table" or type(manager) ~= "table"
        or type(manager.local_players_iterator) ~= "function" then
        return nil
    end

    for _, info in manager:local_players_iterator() do
        for i = 1, #players do
            if players[i] == info.go_id then
                return info
            end
        end
    end

    return nil
end

-- Move the mod user's own player out of the four replicated slots so the other players keep
-- markers 1-4. A player outside that array re-drops each floor (game_server.lua:233-241), and
-- the host can do that without a round trip.
local function evict_local_player(self, info)
    local players = self.party_data.players
    local types = self.party_data.players_type
    local index = nil

    for i = 1, #players do
        if players[i] == info.go_id then
            index = i

            break
        end
    end

    if not index then
        return false
    end

    local slot = free_virtual_slot()

    if not slot then
        return false
    end

    local avatar_id = types[index]

    if type(avatar_id) ~= "number" or avatar_id <= 0 then
        avatar_id = avatar_id_for(info.avatar_type)
    end

    players[index] = INVALID_GAME_OBJECT_ID
    types[index] = 0

    virtual_slots[info.go_id] = slot
    virtual_types[slot] = avatar_id or 0

    local session = self.network_session_handler
        and type(self.network_session_handler.get_network_session) == "function"
        and self.network_session_handler:get_network_session() or nil
    local game_session = rawget(_G, "GameSession")

    if session and self.party_id and type(game_session) == "table" then
        game_session.set_game_object_field(session, self.party_id, "players", players)
        game_session.set_game_object_field(session, self.party_id, "types", types)
    end

    self:update_players_count()

    log("host player %s moved to virtual slot %d so the other players keep the spawn markers",
        tostring(info.go_id), slot)

    return true
end

-- Capped: a retrying drop-in would log a line per frame.
local add_player_skips = 0
local MAX_ADD_PLAYER_SKIPS = 3

Mods.hook:set_object_path("PartyLeadManager", "add_player", function(orig, self, player_go_id, ...)
    if not is_host() then
        return orig(self, player_go_id, ...)
    end

    -- add_player only looks for a free slot (:206-219), so calling through here puts the same go_id in
    -- twice -- a second HUD widget and a second avatar spawn for one player.
    if engine_has_slot(self, player_go_id) or virtual_slots[player_go_id] ~= nil then
        if add_player_skips < MAX_ADD_PLAYER_SKIPS then
            add_player_skips = add_player_skips + 1

            log("player %s is already in the party; not adding it a second time", tostring(player_go_id))
        end

        return nil
    end

    if self:get_player_index(INVALID_GAME_OBJECT_ID) then
        return orig(self, player_go_id, ...)
    end

    -- The party array is full. Give the real slot to the newcomer and take the host out of the array,
    -- so the four players who are not running the mod always keep the markers.
    local local_info = local_player_in_party(self)

    if local_info and local_info.go_id ~= player_go_id and evict_local_player(self, local_info) then
        return orig(self, player_go_id, ...)
    end

    -- No host in the array to trade places with: the newcomer is the virtual player.
    local result = orig(self, player_go_id, ...)
    local slot = free_virtual_slot()

    if slot then
        virtual_slots[player_go_id] = slot

        log("player %s has no party slot; giving them virtual slot %d (%d virtual now)",
            tostring(player_go_id), slot, live_virtual_count())

        -- orig returned before its update_players_count when no real slot was free, so count here.
        if type(self.update_players_count) == "function" then
            self:update_players_count()
        end
    else
        log("player %s has no party slot and no virtual slot is left; they cannot join",
            tostring(player_go_id))
    end

    return result
end, MOD_NAME .. ".PartyLeadManager.add_player", MOD_NAME)

-- The engine's remove_player resolves the index through our get_player_index (virtual 5) and
-- would grow the replicated array, so a virtual slot is released here instead.
Mods.hook:set_object_path("PartyLeadManager", "remove_player", function(orig, self, player_go_id, ...)
    if not is_host() then
        return orig(self, player_go_id, ...)
    end

    local slot = virtual_slots[player_go_id]

    if slot then
        virtual_slots[player_go_id] = nil
        virtual_types[slot] = nil

        log("virtual slot %d released (%d virtual now)", slot, live_virtual_count())

        -- That branch answers the engine's call, so refresh players_count here (:232).
        if type(self.update_players_count) == "function" then
            self:update_players_count()
        end

        return nil
    end

    return orig(self, player_go_id, ...)
end, MOD_NAME .. ".PartyLeadManager.remove_player", MOD_NAME)

Mods.hook:set_object_path("PartyLeadManager", "assign_player_type", function(orig, self, player_go_id, avatar_type, ...)
    if not is_host() then
        return orig(self, player_go_id, avatar_type, ...)
    end

    local slot = virtual_slots[player_go_id]

    if not slot then
        return orig(self, player_go_id, avatar_type, ...)
    end

    -- Keep the hero out of the replicated 4-wide array entirely.
    local avatar_id = avatar_id_for(avatar_type)

    virtual_types[slot] = avatar_id or 0

    -- The host never learns a remote player's hero name through PlayerManager: the engine only stores
    -- it in the party types array, which cannot hold the fifth slot. Put it on the player_info as well,
    -- because the mirror completion below and the HUD both read it from there.
    local manager = rawget(_G, "PlayerManager")

    if type(manager) == "table" and type(manager.get_player_info) == "function" then
        local info = manager:get_player_info(player_go_id)

        if type(info) == "table" and info.avatar_type == nil then
            info.avatar_type = avatar_type
        end
    end

    log("virtual slot %d hero: %s -> id %s", slot, tostring(avatar_type), tostring(avatar_id))

    return nil
end, MOD_NAME .. ".PartyLeadManager.assign_player_type", MOD_NAME)

-- Hero choice moved to script_heroes.lua in 2.4.0.

-- GUI:load_widget_at(path) is require(path) inside the engine (:1246), and a nil path is
-- lua_tostring -> NULL -> lua_getfield(NULL): refuse it and log once.
local widget_path_logged = false

Mods.hook:set_object_path("GUI", "load_widget_at", function(orig, self, path, ...)
    if type(path) ~= "string" or path == "" then
        if not widget_path_logged then
            widget_path_logged = true

            log("GUI:load_widget_at called without a path; refusing instead of crashing inside require()")
        end

        return nil
    end

    return orig(self, path, ...)
end, MOD_NAME .. ".GUI.load_widget_at", MOD_NAME)

Mods.hook:set_object_path("PartyLeadManager", "update_players_count", function(orig, self, ...)
    if not is_host() then
        return orig(self, ...)
    end

    local result = orig(self, ...)

    -- The engine counts the four replicated slots; the virtual ones are ours to add.
    if type(self.party_data) == "table" then
        self.party_data.players_count = (self.party_data.players_count or 0) + live_virtual_count()
    end

    return result
end, MOD_NAME .. ".PartyLeadManager.update_players_count", MOD_NAME)

-- PartyManager.update rebuilds the mirror from the replicated array and fires on_party_changed
-- only when that array changed. Complete the virtual tail here from PlayerManager and recompute
-- the count, re-firing only when the total changes. Runs on clients too: the mirror is local.
local last_logged_total = nil

Mods.hook:set_object_path("PartyManager", "update", function(orig, self, dt, ...)
    local result = orig(self, dt, ...)

    local party_data = self and self.party_data

    if type(party_data) ~= "table" then
        return result
    end

    local players = party_data.players
    local map = party_data.players_map
    local types = party_data.avatar_types

    if type(players) ~= "table" or type(map) ~= "table" or type(types) ~= "table" then
        return result
    end

    -- #players counts the completed mirror; the engine's length is the replicated field, and a count
    -- measured wrong drops back to four next frame.
    local session = self.network_session_handler
        and type(self.network_session_handler.get_network_session) == "function"
        and self.network_session_handler:get_network_session() or nil
    local game_session = rawget(_G, "GameSession")
    local field = session and self.party_id and type(game_session) == "table"
        and game_session.game_object_field(session, self.party_id, "players") or nil
    local replicated = type(field) == "table" and #field or 4

    -- Longer than the slot cap means something upstream is wrong (see GROW_PARTY_ARRAY in
    -- script_party.lua). Leave it alone rather than walking a corrupted array.
    if replicated > SLOTS then
        return result
    end

    -- Everything past the replicated length is ours: rebuild it so a stale entry cannot stay.
    local added = 0
    local slot = replicated + 1
    local manager = rawget(_G, "PlayerManager")

    for i = #players, replicated + 1, -1 do
        local stale = players[i]

        if type(stale) == "number" then
            map[stale] = nil
        end

        players[i] = nil
        types[i] = nil
    end

    -- A disconnect can bypass remove_player and leak the slot for the rest of the session.
    if is_host() then
        local infos = type(manager) == "table" and manager.player_infos or nil

        if type(infos) == "table" then
            for go_id, slot in pairs(virtual_slots) do
                if infos[go_id] == nil then
                    virtual_slots[go_id] = nil
                    virtual_types[slot] = nil

                    log("virtual slot %d released: player %s is gone", slot, tostring(go_id))
                end
            end
        end
    end

    if slot <= SLOTS and type(manager) == "table" and type(manager.player_infos) == "table" then
        -- pairs() order would let two virtual players swap slots between boards, so sort by the
        -- slot this board handed out (go_id on clients, which have no virtual_slots).
        local candidates = {}
        local seen = {}

        for go_id, info in pairs(manager.player_infos) do
            if type(go_id) == "number" and map[go_id] == nil and not seen[go_id]
                and type(info) == "table" and info.player_unit then
                seen[go_id] = true
                candidates[#candidates + 1] = {
                    go_id = go_id,
                    info = info,
                    slot = virtual_slots[go_id],
                }
            end
        end

        table.sort(candidates, function(a, b)
            if a.slot ~= b.slot then
                if a.slot == nil then
                    return false
                end

                if b.slot == nil then
                    return true
                end

                return a.slot < b.slot
            end

            return a.go_id < b.go_id
        end)

        for _, candidate in ipairs(candidates) do
            local go_id = candidate.go_id
            local info = candidate.info

            if slot > SLOTS then
                break
            end

            -- Never mirror a player whose hero is not known yet: GameHud turns the type id into a
            -- name, and load_widget_at(nil) is require(nil) in the engine (player_hud.lua:102).
            local avatar_id = candidate.slot and virtual_types[candidate.slot] or nil

            if type(avatar_id) ~= "number" or avatar_id <= 0 then
                avatar_id = avatar_id_for(info.avatar_type)
            end

            if type(avatar_id) == "number" and avatar_id > 0 then
                players[slot] = go_id
                map[go_id] = slot
                types[slot] = avatar_id

                added = added + 1
                slot = slot + 1
            end
        end
    end

    local total = table.map_size(map)

    if total ~= party_data.players_count then
        party_data.players_count = total

        -- Re-fire so every listener sees five: GameHud builds one HUD per entry, DifficultyManager and
        -- the scaling components read players_count, GameServer rebuilds the avatar bitmask.
        if type(self.event_delegate) == "table" and type(self.event_delegate.trigger) == "function" then
            self.event_delegate:trigger("on_party_changed", players, map, types, total)
        end
    end

    if added > 0 and last_logged_total ~= total then
        last_logged_total = total

        log("mirror completed: %d entries (%d added here), players_count=%d", #players, added, total)
    end

    return result
end, MOD_NAME .. ".PartyManager.update", MOD_NAME)

log("virtual slot support armed (slots %d and up)", SLOTS)
