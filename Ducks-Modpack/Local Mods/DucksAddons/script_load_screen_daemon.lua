
local MOD_AUTHOR = "SavageDuck26"
local MOD_VERSION = "1.0.0"
local MOD_DESCRIPTION = "Adds new tips from an old someone."

local MOD_NAME, log_message = Mods.init_mod()
Mods.hook:set_object(_G, "require", function(orig, path, ...)
    local result = orig(path, ...)

    if path == "lua/states/load_screen_daemon" then
        
        Mods.hook:set_object_path("LoadScreenDaemon", "start", function(orig, self, floor_id)

                if self.visible then
                    return
                end

                FadeManager:fade_in()
                GUI:set_enable_particles(false)
                GUI:destroy_all_particles()

                self.visible = true
                self.fade_in_time = self.time

                if self.widget == nil then
                    self.widget = GUI:load_widget_at("gui/load_screen_ui")
                end

                local layout_info = _G.DUNGEON_LAYOUTS[floor_id]
                local environment

                if table.array_find(GAME_ENVIRONMENTS, layout_info.environment) then
                    environment = layout_info.environment
                else
                    local difficulty = DifficultyManager:difficulty_setting()

                    environment = ProfileManager:get_active_environment(difficulty)
                end

                local img = EnvironmentSettings[environment].load_screen

                self.widget:get("loading_screen_image"):set_bg_img(img)
                GUI:add_widget(self.widget)

                local tip_strings = {
                    "???: Blue Jester needs food badly! Wait, wrong game.",
                    "???: Does anyone even read these?",
                    "???: Morak's been slacking lately if you ask me.",
                    "???: These heroes never tip when buying my items...",
                    "???: Gonna have to sweep the halls again I guess...",
                    "???: What is this game? Some sort of Dark Legacy? Heh...",
                    "???: What are we? Some kind of Legends? Heh...",
                    "???: At least keep it down on this run, you've been giving me migraines.",
                    "???: I swear, if one more person asks me about the secret level...",
                    "???: I heard the Elf lost his bow last run.",
                    "???: I heard the Valkyrie lost her shield last run.",
                    "???: I heard the Wizard lost his tome last run.",
                    "???: I heard the Warrior lost his axe last run.",
                    "???: I heard the Necromancer lost her staff last run.",
                    "???: Guess I'll sell their lost items back to them.",
                    "???: Who am I? I got removed in the big update.",
                    "???: Stop stealing all of the gold, Morak won't pay me if he has none.",
                    "???: I need a potion.",
                    "???: I don't haggle, the price is the price.",
                    "???: I'm aware some of my wares suck, I'm working on it.",
                    "???: Never was a fan of that gargoyle.",
                    "???: Whataya buyin'? Heh heh, just something an old friend used to say.",
                    "Merchant: I should make a comeback.",
                    "???: Some of you heros need to learn some manners. I saw Thor practically inhale a turkey.",
                    "???: Am I from the Crypt? No, I just moved in.",
                    "???: I hear the Caves are nice this time of year.",
                    "???: Yeesh, it's hot down in Hell, and the chanting was a bit much.",
                    "???: I wonder if we'll ever get another game...",
                    "???: Stop leaving your empty potion bottles around!",
                    "???: Resetting the layout every run is getting exhausting.",
                    "???: Where the hell did these new monsters come from? Is Morak experimenting again?",
                    "???: I miss my old hub.",
                    "???: Everytime I sweep the heros come back and mess it all up again...",
                    "???: Do you know how many urns and vases I've had to replace?",
                    "???: The Sword of Tyrfing? I hardly know her!",
                    "???: Where are all of these new rooms coming from??? I thought Morak removed them...",
                    "???: Apparently someone more creative than Morak is snooping around...",
                    "???: At least there's no Minotaurs around, right?",
                    "???: Ugh, these sorcerers and shamans are getting more powerful.",
                    "???: Batter up!",
                    "???: In an ancient time, the evil mage Garm, using the power of the runestones, released a great evil upon the land.",
                    "???: This demon, Skorne, broke free of Garm's control, crushing him and imprisoning his soul in the underworld.",
                    "???: Skorne then released his minions upon the land, and scattered the runestones across the Eight Realms.",
                    "???: To assemble the Runestones, no one has dared try… until now."
                }
                
                local tip_text = self.widget:get("tip_text")
                local tip_text_shadow = self.widget:get("tip_text_shadow")
                local tip_string = tip_strings[math.random(#tip_strings)]

                tip_text:set_text(tip_string)
                tip_text_shadow:set_text(tip_string)
                self.widget:set_alpha(1)
                self.widget:get("contents"):set_alpha(0)
                GUI:finalize_layout()

            end, MOD_NAME .. ".LoadScreenDaemon.start", MOD_NAME)
    end
    return result
end, MOD_NAME .. ".require", MOD_NAME)