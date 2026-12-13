local URL = "https://raw.githubusercontent.com/sweetbutrotting/clarov/refs/heads/main/Main.lua"
local okFetch, source = pcall(game.HttpGet, game, URL)
assert(okFetch and type(source) == "string" and #source > 0, "Failed to fetch ClarovUI.lua")

local chunk, loadErr = loadstring(source)
assert(chunk, "Syntax error in ClarovUI.lua: " .. tostring(loadErr))
local Library = chunk()

local loader = Library:ShowLoader()
loader:Step(0.12, "Building window")
local win = Library:CreateWindow({ Title = "clarov's ui", Folder = "ClarovUI" })
local aimTab = win:AddTab("Aimbot", "aim")
local visTab = win:AddTab("Visuals", "eye")
local miscTab = win:AddTab("Misc", "zap")
local cfgTab = win:AddTab("Configs", "folder")
local setTab = win:AddTab("Settings", "gear")

-- ---- Aimbot -------------------------------------------------------------------------------
do
	local c = aimTab:AddCard("Aimbot", "Left")
	c:AddToggle("aim", { Text = "Enabled", Default = true, PanicValue = false,
		Bind = { Flag = "aim_key", Default = "MouseButton2", Width = 34 } })
	c:AddCheck("aim_silent", { Text = "Silent aim", Depends = "aim" })
	c:AddCheck("aim_visible", { Text = "Visible only", Default = true, Depends = "aim" })
	c:AddCheck("aim_ignore_team", { Text = "Ignore teammates", Default = true, Depends = "aim" })
	c:AddCheck("aim_ignore_knocked", { Text = "Ignore knocked", Depends = "aim" })
	c:AddDropdown("aim_hitbox", { Text = "Hitbox", Items = { "Head", "Neck", "Chest", "Pelvis" }, Depends = "aim" })
	c:AddDropdown("aim_priority", { Text = "Priority", Items = { "Crosshair", "Distance", "Health" }, Depends = "aim" })

	local f = aimTab:AddCard("Field of view", "Left")
	f:AddSlider("aim_radius", { Text = "Radius", Min = 0, Max = 180, Default = 90, Format = "%.0f\u{00B0}" })
	f:AddToggle("fov_circle", { Text = "Draw circle", Default = true, PanicValue = false,
		Color = { Flag = "fov_color", Default = { Color = Color3.fromRGB(255, 255, 255), Alpha = 140 / 255 } } })

	local t = aimTab:AddCard("Triggerbot", "Left")
	t:AddToggle("trigger", { Text = "Enabled", PanicValue = false, Bind = { Flag = "trigger_key", Default = "LeftAlt", Width = 44 } })
	t:AddCheck("trigger_scoped", { Text = "Only when scoped", Default = true, Depends = "trigger" })
	t:AddCheck("trigger_burst", { Text = "Burst fire", Depends = "trigger" })

	local s = aimTab:AddCard("Smoothing", "Right")
	s:AddSlider("aim_smooth", { Text = "Smoothness", Min = 0, Max = 100, Default = 35, Format = "%.0f%%", Depends = "aim" })
	s:AddDropdown("aim_curve", { Text = "Curve", Items = { "Ease out", "Linear", "Ease in", "Ease in-out" }, Depends = "aim" })
	s:AddRange("aim_chance", { Text = "Hit chance", Min = 0, Max = 100, Default = { 40, 85 }, Format = "%.0f%%", Depends = "aim" })
	s:AddSlider("aim_distance", { Text = "Max distance", Min = 10, Max = 500, Default = 250, Format = "%.0f m", Depends = "aim" })

	local p = aimTab:AddCard("Prediction", "Right")
	p:AddToggle("aim_predict", { Text = "Predict movement", Default = true, PanicValue = false, Depends = "aim",
		Gear = { Title = "Prediction", Width = 190, Height = 96, Build = function(panel)
			panel:AddSlider("aim_predict_lead", { Text = "Lead time", Min = 0, Max = 250, Default = 100, Format = "%.0f ms", Depends = "aim_predict" })
		end } })

	local tm = aimTab:AddCard("Timing", "Right")
	tm:AddRange("trigger_delay", { Text = "Reaction delay", Min = 0, Max = 250, Default = { 30, 90 }, Format = "%.0f ms", Depends = "trigger" })
	tm:AddSlider("trigger_chance", { Text = "Hit chance", Min = 0, Max = 100, Default = 70, Format = "%.0f%%", Depends = "trigger" })
end
loader:Step(0.30, "Visuals")

-- ---- Visuals ------------------------------------------------------------------------------
do
	local e = visTab:AddCard("ESP", "Left")
	e:AddToggle("esp", { Text = "Enabled", Default = true, PanicValue = false })
	e:AddCheck("esp_box", { Text = "Box", Default = true, Depends = "esp", Color = { Flag = "esp_box_color", Default = { Color = Color3.fromRGB(243, 245, 249), Alpha = 1 } } })
	e:AddDropdown("esp_box_style", { Text = "Box style", Items = { "Corners", "Full", "Outlined" }, Depends = { "esp", "esp_box" } })
	e:AddCheck("esp_name", { Text = "Name", Default = true, Depends = "esp", Color = { Flag = "esp_name_color", Default = { Color = Color3.fromRGB(255, 255, 255), Alpha = 1 } } })
	e:AddCheck("esp_health", { Text = "Health bar", Default = true, Depends = "esp" })
	e:AddCheck("esp_distance", { Text = "Distance", Depends = "esp" })
	e:AddCheck("esp_skeleton", { Text = "Skeleton", Depends = "esp", Color = { Flag = "esp_skeleton_color", Default = { Color = Color3.fromRGB(255, 255, 255), Alpha = 225 / 255 } } })
	e:AddCheck("esp_snaplines", { Text = "Snaplines", Depends = "esp" })
	e:AddCheck("esp_teammates", { Text = "Teammates", Depends = "esp" })
	e:AddMulti("esp_flags", { Text = "Flags", Items = { "Weapon", "Reloading", "Scoped", "Armor", "Flashed" }, Default = 3, Depends = "esp" })
	e:AddSlider("esp_max_distance", { Text = "Max distance", Min = 50, Max = 1000, Default = 400, Format = "%.0f m", Depends = "esp" })

	local r = visTab:AddCard("Removals", "Left")
	r:AddCheck("rm_fog", { Text = "Fog", Default = true, PanicValue = false })
	r:AddCheck("rm_flash", { Text = "Flashbang", Default = true, PanicValue = false })
	r:AddCheck("rm_smoke", { Text = "Smoke", PanicValue = false })

	local ch = visTab:AddCard("Chams", "Right")
	ch:AddToggle("chams", { Text = "Enabled", Default = true, PanicValue = false })
	ch:AddDropdown("chams_material", { Text = "Material", Items = { "Flat", "Lit", "Metallic", "Wireframe" }, Depends = "chams" })
	ch:AddColorRow("chams_visible", { Text = "Visible", Depends = "chams", Default = { Color = Color3.fromRGB(243, 245, 249), Alpha = 1 } })
	ch:AddColorRow("chams_occluded", { Text = "Occluded", Depends = "chams", Default = { Color = Color3.fromRGB(173, 183, 219), Alpha = 155 / 255 } })

	local g = visTab:AddCard("Glow", "Right")
	g:AddToggle("glow", { Text = "Enabled", PanicValue = false })
	g:AddSlider("glow_intensity", { Text = "Intensity", Min = 0, Max = 1, Default = 0.6, Format = "%.2f", Depends = "glow" })

	local l = visTab:AddCard("Lighting", "Right")
	l:AddSlider("night", { Text = "Night mode", Min = 0, Max = 100, Default = 0, Format = "%.0f%%", PanicValue = 0 })
	l:AddToggle("fullbright", { Text = "Fullbright", PanicValue = false })
	l:AddToggle("sky", { Text = "Custom sky", PanicValue = false,
		Color = { Flag = "sky_color", Default = { Color = Color3.fromRGB(147, 125, 231), Alpha = 1 } } })

	local it = visTab:AddCard("Items", "Right")
	it:AddToggle("items", { Text = "Item ESP", Default = true, PanicValue = false })
	it:AddMulti("item_types", { Text = "Show", Items = { "Weapons", "Grenades", "Ammo", "Armor", "Objectives" }, Default = 3, Depends = "items" })
	it:AddSlider("item_distance", { Text = "Max distance", Min = 10, Max = 150, Default = 60, Format = "%.0f m", Depends = "items" })
end
loader:Step(0.46, "Misc")

-- ---- Misc ---------------------------------------------------------------------------------
do
	local m = miscTab:AddCard("Movement", "Left")
	m:AddToggle("bunny", { Text = "Bunny hop", Default = true, PanicValue = false, Bind = { Flag = "bunny_key", Default = "Space", Width = 44 } })
	m:AddToggle("strafe", { Text = "Auto strafe", PanicValue = false })
	m:AddDropdown("strafe_mode", { Text = "Strafe mode", Items = { "Legit", "Directional", "Adaptive" }, Depends = "strafe" })

	local v = miscTab:AddCard("View", "Left")
	v:AddSlider("view_fov", { Text = "Field of view", Min = 60, Max = 130, Default = 90, Format = "%.0f\u{00B0}" })
	v:AddToggle("spectators", { Text = "Spectator list", Default = true, PanicValue = false })

	local fb = miscTab:AddCard("Feedback", "Right")
	fb:AddToggle("hit_sound", { Text = "Hit sound", Default = true, PanicValue = false })
	fb:AddDropdown("hit_sound_type", { Text = "Sound", Items = { "Click", "Bell", "Pop", "Chime" }, Depends = "hit_sound" })
	fb:AddSlider("hit_volume", { Text = "Volume", Min = 0, Max = 100, Default = 60, Format = "%.0f%%", Depends = "hit_sound" })
	fb:AddToggle("hit_marker", { Text = "Hit marker", Default = true, PanicValue = false })

	local pn = miscTab:AddCard("Panic", "Right")
	pn:AddBindRow("ui_panic_key", { Text = "Panic key", Default = "End", Width = 52 })
	pn:AddLabel("Closes the menu and turns every feature off.", { Height = 18 })
end
loader:Step(0.60, "Configs")

-- ---- Configs ------------------------------------------------------------------------------
do
	local cfgCard = cfgTab:AddCard("Configs", "Left")
	cfgCard:AddConfigList()

	local mg = cfgTab:AddCard("Manage", "Right")
	local nameInput = mg:AddInput({ Placeholder = "Config name" })
	Library.NameBox = nameInput
	mg:AddButtons({ { Text = "Save", Icon = "save", Style = "Primary", Callback = function()
		Library:SaveConfig(nameInput.Text)
	end } })
	local loadDelete = mg:AddButtons({
		{ Text = "Load", Icon = "load", Callback = function()
			if Library.SelectedConfig then Library:LoadConfig(Library.SelectedConfig) end
		end },
		{ Text = "Delete", Icon = "trash", Callback = function()
			if Library.SelectedConfig then Library:DeleteConfig(Library.SelectedConfig) end
		end },
	})
	local refreshAuto
	refreshAuto = mg:AddButtons({
		{ Text = "Refresh", Icon = "refresh", Callback = function() Library:RefreshConfigs() end },
		{ Text = "Autoload", Callback = function()
			local sel = Library.SelectedConfig
			if not sel then return end
			if Library:GetAutoload() == sel then
				Library:SetAutoload(nil)
				Library:Notify("Autoload off", sel)
			else
				Library:SetAutoload(sel)
				Library:Notify("Autoload on", sel)
			end
			Library._onSelect()
		end },
	})
	Library._onSelect = function()
		local has = Library.SelectedConfig ~= nil
		loadDelete[1]:SetDisabled(not has)
		loadDelete[2]:SetDisabled(not has)
		refreshAuto[2]:SetDisabled(not has)
		refreshAuto[2]:SetText((has and Library:GetAutoload() == Library.SelectedConfig) and "Autoload: on" or "Autoload")
	end
	Library._onSelect()
end
loader:Step(0.74, "Settings")

-- ---- Settings -----------------------------------------------------------------------------
do
	local ui = setTab:AddCard("Interface", "Left")
	ui:AddBindRow("ui_menu_key", { Text = "Menu key", Default = "Insert", Width = 52 })
	ui:AddDropdown("ui_scale", { Text = "UI scale", Items = { "80%", "90%", "100%", "110%", "125%", "150%" }, Default = 3 })
	ui:AddToggle("ui_animations", { Text = "Animations", Default = true })
	ui:AddToggle("ui_watermark", { Text = "Frame rate and clock", Default = true })
	ui:AddToggle("ui_keybinds", { Text = "Keybind list", Default = true })
	ui:AddToggle("ui_notifications", { Text = "Notifications", Default = true })

	local bg = setTab:AddCard("Background", "Left")
	bg:AddDropdown("ui_effect", { Text = "Effect", Items = { "Off", "Snow", "Rain" }, Default = 2 })
	bg:AddSlider("ui_effect_amount", { Text = "Amount", Min = 10, Max = 100, Default = 60, Format = "%.0f%%" })
	bg:AddSlider("ui_dim", { Text = "Darkness", Min = 0, Max = 80, Default = 45, Format = "%.0f%%" })
	bg:AddToggle("ui_blur", { Text = "Blur game", Default = true })

	local ac = setTab:AddCard("Accent", "Right")
	ac:AddColorRow("ui_accent", { Text = "Accent color", Default = { Color = Color3.fromRGB(243, 245, 249), Alpha = 1 } })
	ac:AddAccentPresets("ui_accent")

	local ab = setTab:AddCard("About", "Right")
	ab:AddButtons({ { Text = "Unload", Icon = "power", Style = "Danger", Callback = function() Library:Unload() end } })
end
loader:Step(0.88, "Finishing")

Library:AddKeybindRow("Aimbot", "aim_key", "aim")
Library:AddKeybindRow("Bunny hop", "bunny_key", "bunny")
Library:AddKeybindRow("Triggerbot", "trigger_key", "trigger")

loader:Step(0.97, "Finishing", 0.1)
loader:Finish()
Library.Loaded = true
Library:_updateHud()
Library:SetMenuVisible(true)
Library:Ready()
