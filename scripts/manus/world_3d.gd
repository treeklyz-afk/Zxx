extends Node3D
## ZXX City Courier: compact third-person urban delivery prototype.
## Gameplay roots own movement, collision, camera target and delivery state.

const HUMAN_SCENE := "res://assets/models/catalog/human/stylized_human_basemesh_mtype.glb"
const ROAD_STRAIGHT_SCENE := "res://assets/models/catalog/kenney_urban/Models/GLB format/road-asphalt-straight.glb"
const ROAD_CORNER_SCENE := "res://assets/models/catalog/kenney_urban/Models/GLB format/road-asphalt-corner.glb"
const TRUCK_SCENE := "res://assets/models/catalog/kenney_urban/Models/GLB format/truck-green-cargo.glb"

const CITY_LIMIT := 24.0
const PLAYER_SPEED := 5.4
const SPRINT_SPEED := 8.0
const VEHICLE_SPEED := 13.0
const DELIVERY_RADIUS := 2.8

var player: CharacterBody3D
var player_collision: CollisionShape3D
var player_visual: Node3D
var vehicle: CharacterBody3D
var vehicle_collision: CollisionShape3D
var vehicle_visual: Node3D
var camera: Camera3D
var sun: DirectionalLight3D
var environment: WorldEnvironment

var delivery_markers: Array[Node3D] = []
var delivery_points := [Vector3(-16.0, 0.08, -16.0), Vector3(16.0, 0.08, 16.0)]
var delivery_names := ["North Market", "South Exchange"]
var level_two_points := [Vector3(-16.0, 0.08, -16.0), Vector3(0.0, 0.08, -14.0), Vector3(16.0, 0.08, 16.0)]
var level_two_names := ["North Market", "Skyline Stop", "South Exchange"]
var current_delivery := 0
var mission_level := 1
var level_unlocked := 1
var credits := 500
var gems := 0
var mission_active := false
var mission_complete := false
var driving := false
var paused := false
var night_mode := false
var elapsed := 0.0
var best_time := 0.0
var camera_target := Vector3.ZERO

var canvas: CanvasLayer
var title_overlay: Control
var pause_overlay: Control
var result_overlay: Control
var hud: Control
var objective_label: Label
var status_label: Label
var timer_label: Label
var mode_label: Label
var best_label: Label
var title_button: Button
var start_button: Button
var restart_button: Button
var resume_button: Button
var result_time_label: Label
var marker_label: Label3D
var feature_overlay: Control
var feature_title: Label
var feature_body: Label
var feature_action: Button
var profile_label: Label
var currency_label: Label
var level_label: Label
var touch_controls: Control
var touch_hint: Label

var ground_material: StandardMaterial3D
var road_material: StandardMaterial3D
var sidewalk_material: StandardMaterial3D
var building_materials: Array[StandardMaterial3D] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_input_actions()
	_load_best_time()
	_load_profile()
	_build_environment()
	_build_city()
	_build_actors()
	_build_ui()
	_build_touch_controls()
	_show_title()

func _process(delta: float) -> void:
	if mission_active and not mission_complete and not get_tree().paused:
		elapsed += delta
		_update_hud()
	_update_camera(delta)
	_animate_delivery_marker(delta)

func _physics_process(delta: float) -> void:
	if not mission_active or mission_complete or get_tree().paused:
		return
	if driving:
		_drive_vehicle(delta)
	else:
		_move_player(delta)
	_check_delivery()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if mission_active and not mission_complete:
			_toggle_pause()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("interact") and mission_active and not mission_complete:
		_toggle_vehicle()
		get_viewport().set_input_as_handled()

func _ensure_input_actions() -> void:
	var defaults := {
		"move_left": [KEY_A, KEY_LEFT],
		"move_right": [KEY_D, KEY_RIGHT],
		"move_up": [KEY_W, KEY_UP],
		"move_down": [KEY_S, KEY_DOWN],
		"sprint": [KEY_SHIFT],
		"interact": [KEY_E],
		"pause": [KEY_ESCAPE]
	}
	for action: String in defaults:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for keycode: int in defaults[action]:
			var exists := false
			for existing: InputEvent in InputMap.action_get_events(action):
				if existing is InputEventKey and (existing as InputEventKey).physical_keycode == keycode:
					exists = true
			if not exists:
				var event := InputEventKey.new()
				event.physical_keycode = keycode
				InputMap.action_add_event(action, event)

func _build_environment() -> void:
	environment = WorldEnvironment.new()
	environment.name = "UrbanEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("163453")
	sky_material.sky_horizon_color = Color("f6b883")
	sky_material.ground_bottom_color = Color("17282c")
	sky_material.ground_horizon_color = Color("a5b27e")
	sky_material.sun_angle_max = 18.0
	sky_material.sun_curve = 0.12
	sky.sky_material = sky_material
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.18
	env.fog_enabled = true
	env.fog_light_color = Color("b7c8c8")
	env.fog_light_energy = 0.52
	env.fog_density = 0.006
	env.fog_sky_affect = 0.35
	environment.environment = env
	add_child(environment)

	sun = DirectionalLight3D.new()
	sun.name = "LateAfternoonSun"
	sun.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	sun.light_color = Color("ffe0b0")
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)

	ground_material = _material(Color("405d4b"), 0.0, 0.0)
	road_material = _material(Color("252a2d"), 0.82, 0.02)
	sidewalk_material = _material(Color("9a9b92"), 0.72, 0.0)
	building_materials = [
		_material(Color("c7a889"), 0.72, 0.0),
		_material(Color("8e9fa6"), 0.66, 0.0),
		_material(Color("b77958"), 0.7, 0.0),
		_material(Color("777f8a"), 0.68, 0.0)
	]

func _build_city() -> void:
	_make_static_box("Ground", Vector3(0.0, -0.25, 0.0), Vector3(58.0, 0.5, 58.0), ground_material)
	_make_static_box("HorizontalRoad", Vector3(0.0, 0.02, 0.0), Vector3(48.0, 0.16, 8.0), road_material)
	_make_static_box("VerticalRoad", Vector3(0.0, 0.03, 0.0), Vector3(8.0, 0.16, 48.0), road_material)
	_make_static_box("NorthSidewalk", Vector3(0.0, 0.18, -5.2), Vector3(48.0, 0.28, 1.8), sidewalk_material)
	_make_static_box("SouthSidewalk", Vector3(0.0, 0.18, 5.2), Vector3(48.0, 0.28, 1.8), sidewalk_material)
	_make_static_box("WestSidewalk", Vector3(-5.2, 0.19, 0.0), Vector3(1.8, 0.28, 48.0), sidewalk_material)
	_make_static_box("EastSidewalk", Vector3(5.2, 0.19, 0.0), Vector3(1.8, 0.28, 48.0), sidewalk_material)

	# Two imported road pieces give the streets a catalog-authored surface detail.
	_add_catalog_visual(ROAD_STRAIGHT_SCENE, Vector3(-14.0, 0.13, 0.0), Vector3(1.45, 1.45, 1.45), 0.0)
	_add_catalog_visual(ROAD_STRAIGHT_SCENE, Vector3(14.0, 0.13, 0.0), Vector3(1.45, 1.45, 1.45), 0.0)
	_add_catalog_visual(ROAD_STRAIGHT_SCENE, Vector3(0.0, 0.14, -14.0), Vector3(1.45, 1.45, 1.45), 90.0)
	_add_catalog_visual(ROAD_CORNER_SCENE, Vector3(0.0, 0.14, 0.0), Vector3(1.45, 1.45, 1.45), 0.0)

	_make_building(Vector3(-16.0, 0.0, -16.0), Vector3(8.2, 7.0, 8.2), building_materials[0], "NORTH MARKET")
	_make_building(Vector3(16.0, 0.0, -16.0), Vector3(8.0, 9.0, 8.0), building_materials[1], "CITY CLINIC")
	_make_building(Vector3(-16.0, 0.0, 16.0), Vector3(8.0, 6.0, 8.0), building_materials[2], "BAY CAFE")
	_make_building(Vector3(16.0, 0.0, 16.0), Vector3(8.2, 8.5, 8.2), building_materials[3], "SOUTH EXCHANGE")
	_make_building(Vector3(-14.0, 0.0, -8.0), Vector3(6.0, 5.0, 5.0), building_materials[1], "STUDIO 04")
	_make_building(Vector3(14.0, 0.0, 8.0), Vector3(6.0, 6.5, 5.0), building_materials[0], "WAREHOUSE")

	# Low boundary walls make the playable block read as a designed slice of a larger city.
	_make_static_box("NorthBoundary", Vector3(0.0, 1.0, -27.0), Vector3(54.0, 2.0, 0.5), _material(Color("53676b"), 0.7, 0.0))
	_make_static_box("SouthBoundary", Vector3(0.0, 1.0, 27.0), Vector3(54.0, 2.0, 0.5), _material(Color("53676b"), 0.7, 0.0))
	_make_static_box("WestBoundary", Vector3(-27.0, 1.0, 0.0), Vector3(0.5, 2.0, 54.0), _material(Color("53676b"), 0.7, 0.0))
	_make_static_box("EastBoundary", Vector3(27.0, 1.0, 0.0), Vector3(0.5, 2.0, 54.0), _material(Color("53676b"), 0.7, 0.0))

	for prop_data: Array in [
		[Vector3(-7.0, 0.0, -7.0), "TREE"],
		[Vector3(7.0, 0.0, 7.0), "TREE"],
		[Vector3(-7.0, 0.0, 7.0), "LIGHT"],
		[Vector3(7.0, 0.0, -7.0), "LIGHT"]
		]:
			_make_street_prop(prop_data[0], prop_data[1])

	for index: int in level_two_points.size():
		_create_delivery_marker(index, level_two_points[index])

func _build_actors() -> void:
	player = CharacterBody3D.new()
	player.name = "CourierPlayer"
	player.position = Vector3(-8.5, 0.1, 7.5)
	player_collision = CollisionShape3D.new()
	var player_shape := CapsuleShape3D.new()
	player_shape.radius = 0.42
	player_shape.height = 1.8
	player_collision.shape = player_shape
	player_collision.position.y = 0.92
	player.add_child(player_collision)
	player_visual = _instantiate_visual(HUMAN_SCENE)
	if player_visual != null:
		player_visual.name = "CatalogCourierCharacter"
		player_visual.position.y = 0.0
		player_visual.scale = Vector3.ONE * 1.0
		player.add_child(player_visual)
	else:
		player_visual = _make_capsule_visual(Color("e8a35d"), 0.42, 1.8)
		player.add_child(player_visual)
	add_child(player)

	vehicle = CharacterBody3D.new()
	vehicle.name = "CourierVan"
	vehicle.position = Vector3(-1.8, 0.65, 9.0)
	vehicle_collision = CollisionShape3D.new()
	var vehicle_shape := BoxShape3D.new()
	vehicle_shape.size = Vector3(2.4, 1.35, 4.2)
	vehicle_collision.shape = vehicle_shape
	vehicle_collision.position.y = 0.65
	vehicle.add_child(vehicle_collision)
	vehicle_visual = _instantiate_visual(TRUCK_SCENE)
	if vehicle_visual != null:
		vehicle_visual.name = "CatalogCourierTruck"
		vehicle_visual.scale = Vector3.ONE * 1.35
		vehicle_visual.position.y = 0.25
		vehicle.add_child(vehicle_visual)
	else:
		vehicle_visual = _make_vehicle_placeholder()
		vehicle.add_child(vehicle_visual)
	_add_vehicle_details(vehicle)
	add_child(vehicle)

	camera = Camera3D.new()
	camera.name = "ThirdPersonCamera"
	camera.current = true
	camera.fov = 64.0
	camera.near = 0.05
	camera.far = 140.0
	add_child(camera)
	camera_target = player.global_position
	camera.global_position = camera_target + Vector3(0.0, 7.5, 11.0)
	camera.look_at(camera_target + Vector3(0.0, 1.0, 0.0), Vector3.UP)

func _build_ui() -> void:
	canvas = CanvasLayer.new()
	canvas.name = "CityCourierUI"
	canvas.layer = 20
	add_child(canvas)
	hud = Control.new()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(hud)

	var top_panel := PanelContainer.new()
	top_panel.position = Vector2(24.0, 22.0)
	top_panel.size = Vector2(470.0, 124.0)
	top_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.07, 0.09, 0.88), Color("83d8c2"), 14.0, 1.0))
	top_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(top_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 5)
	top_panel.add_child(column)
	var brand := Label.new()
	brand.text = "ZXX  /  CITY COURIER"
	brand.add_theme_font_size_override("font_size", 15)
	brand.add_theme_color_override("font_color", Color("83d8c2"))
	column.add_child(brand)
	objective_label = Label.new()
	objective_label.add_theme_font_size_override("font_size", 20)
	objective_label.add_theme_color_override("font_color", Color("fff5dc"))
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(objective_label)
	status_label = Label.new()
	status_label.add_theme_font_size_override("font_size", 14)
	status_label.add_theme_color_override("font_color", Color("a9c0c2"))
	column.add_child(status_label)

	var stats_panel := PanelContainer.new()
	stats_panel.position = Vector2(24.0, 158.0)
	stats_panel.size = Vector2(250.0, 66.0)
	stats_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.07, 0.09, 0.76), Color("f2b36f"), 12.0, 1.0))
	stats_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(stats_panel)
	var stats := VBoxContainer.new()
	stats.add_theme_constant_override("separation", 1)
	stats_panel.add_child(stats)
	timer_label = Label.new()
	timer_label.add_theme_font_size_override("font_size", 17)
	timer_label.add_theme_color_override("font_color", Color("fff5dc"))
	stats.add_child(timer_label)
	best_label = Label.new()
	best_label.add_theme_font_size_override("font_size", 13)
	best_label.add_theme_color_override("font_color", Color("a9c0c2"))
	stats.add_child(best_label)

	mode_label = Label.new()
	mode_label.position = Vector2(24.0, 246.0)
	mode_label.size = Vector2(420.0, 32.0)
	mode_label.add_theme_font_size_override("font_size", 14)
	mode_label.add_theme_color_override("font_color", Color("f2b36f"))
	hud.add_child(mode_label)

	var controls := Label.new()
	controls.text = "WASD / Arrows  Move   •   E  Enter/Exit Van   •   Shift  Sprint   •   Esc  Pause"
	controls.position = Vector2(24.0, 680.0)
	controls.size = Vector2(920.0, 28.0)
	controls.add_theme_font_size_override("font_size", 13)
	controls.add_theme_color_override("font_color", Color(1.0, 0.96, 0.86, 0.78))
	hud.add_child(controls)

	title_overlay = _make_overlay()
	canvas.add_child(title_overlay)
	var title_card := _make_card(title_overlay, Vector2(600.0, 390.0), Color("83d8c2"))
	var title_content := VBoxContainer.new()
	title_content.alignment = BoxContainer.ALIGNMENT_CENTER
	title_content.add_theme_constant_override("separation", 12)
	title_card.add_child(title_content)
	var title := Label.new()
	title.text = "ZXX"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 72)
	title.add_theme_color_override("font_color", Color("d9b3ff"))
	title_content.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "PLAY  •  SURVIVE  •  COMPLETE"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 18)
	subtitle.add_theme_color_override("font_color", Color("b866ff"))
	title_content.add_child(subtitle)
	var instructions := Label.new()
	instructions.text = "CITY COURIER  •  LEVEL 1\nDeliver packages across the block. Drive, walk and complete the route."
	instructions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instructions.add_theme_font_size_override("font_size", 16)
	instructions.add_theme_color_override("font_color", Color("c2d1ce"))
	title_content.add_child(instructions)
	start_button = Button.new()
	start_button.text = "START LEVEL 1  ▶"
	start_button.custom_minimum_size = Vector2(260.0, 54.0)
	start_button.add_theme_font_size_override("font_size", 18)
	start_button.pressed.connect(_start_mission)
	title_content.add_child(start_button)
	var title_hint := Label.new()
	title_hint.text = "Touch controls ready  •  Godot 4  •  catalog-assisted 3D assets"
	title_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_hint.add_theme_font_size_override("font_size", 12)
	title_hint.add_theme_color_override("font_color", Color("839b9c"))
	title_content.add_child(title_hint)

	pause_overlay = _make_overlay()
	canvas.add_child(pause_overlay)
	var pause_card := _make_card(pause_overlay, Vector2(460.0, 270.0), Color("f2b36f"))
	var pause_content := VBoxContainer.new()
	pause_content.alignment = BoxContainer.ALIGNMENT_CENTER
	pause_content.add_theme_constant_override("separation", 14)
	pause_card.add_child(pause_content)
	var pause_title := Label.new()
	pause_title.text = "DELIVERY PAUSED"
	pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_title.add_theme_font_size_override("font_size", 30)
	pause_title.add_theme_color_override("font_color", Color("fff5dc"))
	pause_content.add_child(pause_title)
	resume_button = Button.new()
	resume_button.text = "RESUME"
	resume_button.custom_minimum_size = Vector2(220.0, 48.0)
	resume_button.pressed.connect(_toggle_pause)
	pause_content.add_child(resume_button)
	var pause_hint := Label.new()
	pause_hint.text = "Press Esc to resume"
	pause_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_hint.add_theme_color_override("font_color", Color("a9c0c2"))
	pause_content.add_child(pause_hint)
	pause_overlay.visible = false

	result_overlay = _make_overlay()
	canvas.add_child(result_overlay)
	var result_card := _make_card(result_overlay, Vector2(540.0, 340.0), Color("83d8c2"))
	var result_content := VBoxContainer.new()
	result_content.alignment = BoxContainer.ALIGNMENT_CENTER
	result_content.add_theme_constant_override("separation", 12)
	result_card.add_child(result_content)
	var result_title := Label.new()
	result_title.text = "DELIVERY COMPLETE"
	result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_title.add_theme_font_size_override("font_size", 34)
	result_title.add_theme_color_override("font_color", Color("fff5dc"))
	result_content.add_child(result_title)
	result_time_label = Label.new()
	result_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_time_label.add_theme_font_size_override("font_size", 21)
	result_time_label.add_theme_color_override("font_color", Color("83d8c2"))
	result_content.add_child(result_time_label)
	var result_copy := Label.new()
	result_copy.text = "Two stops, one clean run. Ready for another route?"
	result_copy.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_copy.add_theme_color_override("font_color", Color("c2d1ce"))
	result_content.add_child(result_copy)
	restart_button = Button.new()
	restart_button.text = "RUN IT AGAIN"
	restart_button.custom_minimum_size = Vector2(230.0, 50.0)
	restart_button.pressed.connect(_start_mission)
	result_content.add_child(restart_button)
	title_button = Button.new()
	title_button.text = "BACK TO TITLE"
	title_button.custom_minimum_size = Vector2(230.0, 42.0)
	title_button.pressed.connect(_show_title)
	result_content.add_child(title_button)
	result_overlay.visible = false
	hud.visible = false
	_build_frontend_chrome()

func _build_frontend_chrome() -> void:
	var brand := Label.new()
	brand.text = "ZXX"
	brand.position = Vector2(34.0, 26.0)
	brand.size = Vector2(220.0, 56.0)
	brand.add_theme_font_size_override("font_size", 42)
	brand.add_theme_color_override("font_color", Color("c27bff"))
	title_overlay.add_child(brand)

	var profile_panel := PanelContainer.new()
	profile_panel.position = Vector2(1000.0, 26.0)
	profile_panel.size = Vector2(245.0, 116.0)
	profile_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.05, 0.10, 0.90), Color("6f43a8"), 14.0, 2.0))
	title_overlay.add_child(profile_panel)
	var profile_column := VBoxContainer.new()
	profile_column.add_theme_constant_override("separation", 2)
	profile_panel.add_child(profile_column)
	profile_label = Label.new()
	profile_label.text = "ZXX_Player\nLV. 1"
	profile_label.add_theme_font_size_override("font_size", 16)
	profile_label.add_theme_color_override("font_color", Color("fff5dc"))
	profile_column.add_child(profile_label)
	currency_label = Label.new()
	currency_label.add_theme_font_size_override("font_size", 14)
	currency_label.add_theme_color_override("font_color", Color("ffd36e"))
	profile_column.add_child(currency_label)
	level_label = Label.new()
	level_label.add_theme_font_size_override("font_size", 12)
	level_label.add_theme_color_override("font_color", Color("b8c5df"))
	profile_column.add_child(level_label)
	_update_profile_ui()

	var nav_panel := PanelContainer.new()
	nav_panel.position = Vector2(28.0, 168.0)
	nav_panel.size = Vector2(220.0, 360.0)
	nav_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.05, 0.10, 0.90), Color("6f43a8"), 16.0, 2.0))
	title_overlay.add_child(nav_panel)
	var nav := VBoxContainer.new()
	nav.add_theme_constant_override("separation", 8)
	nav_panel.add_child(nav)
	for item: Array in [["HOME", "HOME"], ["MISSIONS", "MISSIONS"], ["INVENTORY", "INVENTORY"], ["SHOP", "SHOP"], ["SETTINGS", "SETTINGS"]]:
		var button := Button.new()
		button.text = item[0]
		button.custom_minimum_size = Vector2(170.0, 46.0)
		button.add_theme_font_size_override("font_size", 15)
		button.pressed.connect(_show_feature_panel.bind(item[1]))
		nav.add_child(button)

	feature_overlay = _make_overlay()
	canvas.add_child(feature_overlay)
	feature_overlay.visible = false
	var feature_card := _make_card(feature_overlay, Vector2(560.0, 360.0), Color("b866ff"))
	var feature_column := VBoxContainer.new()
	feature_column.alignment = BoxContainer.ALIGNMENT_CENTER
	feature_column.add_theme_constant_override("separation", 14)
	feature_card.add_child(feature_column)
	feature_title = Label.new()
	feature_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	feature_title.add_theme_font_size_override("font_size", 30)
	feature_title.add_theme_color_override("font_color", Color("fff5dc"))
	feature_column.add_child(feature_title)
	feature_body = Label.new()
	feature_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	feature_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feature_body.custom_minimum_size = Vector2(420.0, 108.0)
	feature_body.add_theme_font_size_override("font_size", 16)
	feature_body.add_theme_color_override("font_color", Color("c7d0e4"))
	feature_column.add_child(feature_body)
	feature_action = Button.new()
	feature_action.custom_minimum_size = Vector2(260.0, 48.0)
	feature_action.pressed.connect(_feature_action_pressed)
	feature_column.add_child(feature_action)
	var close_button := Button.new()
	close_button.text = "CLOSE"
	close_button.custom_minimum_size = Vector2(180.0, 40.0)
	close_button.pressed.connect(_hide_feature_panel)
	feature_column.add_child(close_button)

func _show_feature_panel(section: String) -> void:
	if feature_overlay == null:
		return
	feature_overlay.visible = true
	feature_action.disabled = false
	feature_action.text = "CLOSE"
	match section:
		"HOME":
			feature_title.text = "ZXX HOME"
			feature_body.text = "City Courier is ready. Start Level 1 to deliver packages, earn credits and unlock the next route."
		"MISSIONS":
			feature_title.text = "MISSIONS"
			if level_unlocked >= 2:
				feature_body.text = "LEVEL 1  -  City Courier\nLEVEL 2  -  Skyline Market Run\n\nLevel 2 unlocked."
				feature_action.text = "START LEVEL 2  ▶"
			else:
				feature_body.text = "LEVEL 1  -  City Courier  DONE\nLEVEL 2  -  Skyline Market Run  LOCKED\n\nComplete Level 1 to unlock the next route."
				feature_action.disabled = true
		"INVENTORY":
				feature_title.text = "INVENTORY"
				feature_body.text = "Courier kit\n- Route scanner\n- Secure delivery bag\n- Green van access\n\nMore equipment can be added in future updates."
		"SHOP":
			feature_title.text = "SHOP"
			feature_body.text = "CREDITS  %d\n\nVan paint and courier upgrades are coming to the next build." % credits
		"SETTINGS":
			feature_title.text = "SETTINGS"
			feature_body.text = "Mobile mode: optimized\nRenderer: Compatibility\nCamera: third-person\nLighting: %s" % ("Night" if night_mode else "Day")
			feature_action.text = "TOGGLE DAY / NIGHT"

func _hide_feature_panel() -> void:
	if feature_overlay != null:
		feature_overlay.visible = false

func _feature_action_pressed() -> void:
	if feature_title.text == "MISSIONS" and level_unlocked >= 2:
		_hide_feature_panel()
		_start_mission(2)
	elif feature_title.text == "SETTINGS":
		_toggle_night_mode()
		_show_feature_panel("SETTINGS")
	else:
		_hide_feature_panel()

func _update_profile_ui() -> void:
	if currency_label != null:
		currency_label.text = "COINS %d     GEMS %d" % [credits, gems]
	if level_label != null:
		level_label.text = "LEVEL %d  •  %s" % [level_unlocked, "NEXT ROUTE READY" if level_unlocked >= 2 else "COMPLETE ROUTE TO UNLOCK"]

func _toggle_night_mode() -> void:
	night_mode = not night_mode
	if sun != null:
		sun.light_energy = 0.42 if night_mode else 1.35
		sun.light_color = Color("6c7fd1") if night_mode else Color("ffe0b0")
	if environment != null and environment.environment != null and environment.environment.sky != null:
		var sky_material := environment.environment.sky.sky_material as ProceduralSkyMaterial
		if sky_material != null:
			sky_material.sky_top_color = Color("070b24") if night_mode else Color("163453")
			sky_material.sky_horizon_color = Color("37235a") if night_mode else Color("f6b883")
			sky_material.ground_bottom_color = Color("050712") if night_mode else Color("17282c")
			sky_material.ground_horizon_color = Color("29344e") if night_mode else Color("a5b27e")
	_update_profile_ui()

func _build_touch_controls() -> void:
	touch_controls = Control.new()
	touch_controls.name = "MobileTouchControls"
	touch_controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	touch_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(touch_controls)
	if not OS.has_feature("mobile") and not DisplayServer.is_touchscreen_available():
		touch_controls.visible = false
		return
	_make_touch_button("UP", "move_up", Vector2(0.10, 0.70))
	_make_touch_button("LEFT", "move_left", Vector2(0.035, 0.80))
	_make_touch_button("DOWN", "move_down", Vector2(0.10, 0.90))
	_make_touch_button("RIGHT", "move_right", Vector2(0.165, 0.80))
	_make_touch_button("RUN", "sprint", Vector2(0.78, 0.84))
	_make_touch_button("ACTION", "interact", Vector2(0.90, 0.84))
	_make_touch_button("PAUSE", "pause", Vector2(0.94, 0.10))

func _make_touch_button(label_text: String, action: String, anchor: Vector2) -> void:
	var button := Button.new()
	button.text = label_text
	button.anchor_left = anchor.x
	button.anchor_top = anchor.y
	button.anchor_right = anchor.x
	button.anchor_bottom = anchor.y
	button.offset_left = -42.0
	button.offset_top = -32.0
	button.offset_right = 42.0
	button.offset_bottom = 32.0
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 13)
	button.add_theme_stylebox_override("normal", _panel_style(Color(0.06, 0.04, 0.15, 0.84), Color("b866ff"), 16.0, 2.0))
	button.add_theme_stylebox_override("pressed", _panel_style(Color(0.30, 0.12, 0.50, 0.95), Color("ffd36e"), 16.0, 2.0))
	button.button_down.connect(_touch_button_down.bind(action))
	button.button_up.connect(_touch_button_up.bind(action))
	touch_controls.add_child(button)

func _touch_button_down(action: String) -> void:
	if not mission_active:
		return
	if action == "interact":
		_toggle_vehicle()
	elif action == "pause":
		_toggle_pause()
	else:
		Input.action_press(action)

func _touch_button_up(action: String) -> void:
	if action != "interact" and action != "pause":
		Input.action_release(action)

func _make_overlay() -> Control:
	var overlay := Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.015, 0.035, 0.045, 0.78)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(shade)
	return overlay

func _make_card(parent: Control, card_size: Vector2, accent: Color) -> PanelContainer:
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.position = -card_size * 0.5
	card.size = card_size
	card.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.085, 0.10, 0.96), accent, 18.0, 2.0))
	parent.add_child(card)
	return card

func _panel_style(fill: Color, border: Color, radius: float, width: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(int(width))
	style.set_corner_radius_all(int(radius))
	style.content_margin_left = 24.0
	style.content_margin_right = 24.0
	style.content_margin_top = 20.0
	style.content_margin_bottom = 20.0
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.38)
	style.shadow_size = 18
	return style

func _material(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material

func _make_static_box(node_name: String, position: Vector3, size: Vector3, material: StandardMaterial3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = position
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh.mesh = box_mesh
	mesh.material_override = material
	body.add_child(mesh)
	var collider := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	collider.shape = box_shape
	body.add_child(collider)
	add_child(body)
	return body

func _make_building(position: Vector3, size: Vector3, material: StandardMaterial3D, sign_text: String) -> void:
	var building := _make_static_box("Building_" + sign_text.replace(" ", "_"), position + Vector3(0.0, size.y * 0.5, 0.0), size, material)
	var window_material := _material(Color("88c9d1"), 0.35, 0.1)
	window_material.emission_enabled = true
	window_material.emission = Color("173a48")
	window_material.emission_energy_multiplier = 0.7
	for row: int in 3:
		var y := 1.5 + float(row) * 1.7
		for side: int in 2:
			var x := -size.x * 0.5 - 0.012 if side == 0 else size.x * 0.5 + 0.012
			var window := MeshInstance3D.new()
			var window_mesh := BoxMesh.new()
			window_mesh.size = Vector3(0.06, 0.62, size.z * 0.55)
			window.mesh = window_mesh
			window.position = position + Vector3(x, y, 0.0)
			window.material_override = window_material
			add_child(window)
		for front: int in 2:
			var z := -size.z * 0.5 - 0.012 if front == 0 else size.z * 0.5 + 0.012
			var window_front := MeshInstance3D.new()
			var front_mesh := BoxMesh.new()
			front_mesh.size = Vector3(size.x * 0.55, 0.62, 0.06)
			window_front.mesh = front_mesh
			window_front.position = position + Vector3(0.0, y, z)
			window_front.material_override = window_material
			add_child(window_front)
	var sign := Label3D.new()
	sign.text = sign_text
	sign.position = position + Vector3(0.0, size.y + 0.35, size.z * 0.5 + 0.05)
	sign.font_size = 28
	sign.modulate = Color("fff0c9")
	sign.outline_size = 8
	sign.outline_modulate = Color(0.05, 0.08, 0.09, 0.95)
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(sign)

func _make_street_prop(position: Vector3, prop_type: String) -> void:
	if prop_type == "TREE":
		var trunk := _make_static_box("TreeTrunk", position + Vector3(0.0, 1.0, 0.0), Vector3(0.35, 2.0, 0.35), _material(Color("5b4132"), 0.9, 0.0))
		var crown := MeshInstance3D.new()
		var crown_mesh := SphereMesh.new()
		crown_mesh.radius = 1.35
		crown_mesh.height = 2.4
		crown.mesh = crown_mesh
		crown.position = position + Vector3(0.0, 2.4, 0.0)
		crown.material_override = _material(Color("5e8b61"), 0.95, 0.0)
		add_child(crown)
	else:
		var pole := _make_static_box("StreetLightPole", position + Vector3(0.0, 1.8, 0.0), Vector3(0.12, 3.6, 0.12), _material(Color("303a3e"), 0.55, 0.7))
		var lamp := MeshInstance3D.new()
		var lamp_mesh := SphereMesh.new()
		lamp_mesh.radius = 0.22
		lamp_mesh.height = 0.44
		lamp.mesh = lamp_mesh
		lamp.position = position + Vector3(0.0, 3.65, 0.0)
		var lamp_material := _material(Color("ffe6a9"), 0.25, 0.0)
		lamp_material.emission_enabled = true
		lamp_material.emission = Color("ffbd68")
		lamp_material.emission_energy_multiplier = 2.0
		lamp.material_override = lamp_material
		add_child(lamp)

func _add_catalog_visual(scene_path: String, position: Vector3, scale_value: Vector3, yaw_degrees: float) -> Node3D:
	var visual := _instantiate_visual(scene_path)
	if visual == null:
		return null
	visual.position = position
	visual.scale = scale_value
	visual.rotation_degrees.y = yaw_degrees
	visual.name = "CatalogVisual_" + scene_path.get_file().get_basename()
	add_child(visual)
	return visual

func _instantiate_visual(scene_path: String) -> Node3D:
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return null
	var instance := packed.instantiate()
	if instance is Node3D:
		return instance as Node3D
	instance.queue_free()
	return null

func _make_capsule_visual(color: Color, radius: float, height: float) -> Node3D:
	var node := Node3D.new()
	var mesh_instance := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh_instance.mesh = mesh
	mesh_instance.material_override = _material(color, 0.7, 0.0)
	node.add_child(mesh_instance)
	return node

func _make_vehicle_placeholder() -> Node3D:
	var node := Node3D.new()
	var body := MeshInstance3D.new()
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(2.25, 1.1, 4.0)
	body.mesh = body_mesh
	body.material_override = _material(Color("3b9d83"), 0.52, 0.25)
	body.position.y = 0.65
	node.add_child(body)
	var roof := MeshInstance3D.new()
	var roof_mesh := BoxMesh.new()
	roof_mesh.size = Vector3(1.75, 0.65, 2.1)
	roof.mesh = roof_mesh
	roof.material_override = _material(Color("9ed2c2"), 0.4, 0.1)
	roof.position = Vector3(0.0, 1.42, -0.15)
	node.add_child(roof)
	return node

func _add_vehicle_details(body: CharacterBody3D) -> void:
	var roof_sign := Label3D.new()
	roof_sign.text = "COURIER"
	roof_sign.position = Vector3(0.0, 1.8, 0.0)
	roof_sign.font_size = 24
	roof_sign.modulate = Color("fff0c9")
	roof_sign.outline_size = 6
	roof_sign.outline_modulate = Color(0.03, 0.08, 0.08, 0.95)
	roof_sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	body.add_child(roof_sign)

func _create_delivery_marker(index: int, point: Vector3) -> void:
	var marker := Node3D.new()
	marker.name = "DeliveryMarker_%d" % (index + 1)
	marker.position = point
	var ring := MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 1.3
	ring_mesh.outer_radius = 1.55
	ring_mesh.rings = 32
	ring_mesh.ring_segments = 12
	ring.mesh = ring_mesh
	ring.rotation_degrees.x = 90.0
	var marker_material := _material(Color("83d8c2"), 0.3, 0.0)
	marker_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	marker_material.albedo_color = Color(0.25, 0.95, 0.75, 0.86)
	marker_material.emission_enabled = true
	marker_material.emission = Color("49d9af")
	marker_material.emission_energy_multiplier = 2.2
	ring.material_override = marker_material
	marker.add_child(ring)
	var beacon := MeshInstance3D.new()
	var beacon_mesh := CylinderMesh.new()
	beacon_mesh.top_radius = 0.10
	beacon_mesh.bottom_radius = 0.32
	beacon_mesh.height = 2.4
	beacon.mesh = beacon_mesh
	beacon.position.y = 1.2
	beacon.material_override = marker_material
	marker.add_child(beacon)
	var label := Label3D.new()
	label.text = "DROP %d\n%s" % [index + 1, level_two_names[index]]
	label.position.y = 3.0
	label.font_size = 32
	label.modulate = Color("d9fff0")
	label.outline_size = 10
	label.outline_modulate = Color(0.02, 0.08, 0.08, 0.95)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.add_child(label)
	marker.visible = index == 0
	add_child(marker)
	delivery_markers.append(marker)

func _move_player(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var direction := Vector3(input.x, 0.0, input.y)
	if direction.length() > 1.0:
		direction = direction.normalized()
	var speed := SPRINT_SPEED if Input.is_action_pressed("sprint") else PLAYER_SPEED
	player.velocity.x = move_toward(player.velocity.x, direction.x * speed, 32.0 * delta)
	player.velocity.z = move_toward(player.velocity.z, direction.z * speed, 32.0 * delta)
	if direction.length() > 0.08:
		player.rotation.y = lerp_angle(player.rotation.y, atan2(direction.x, direction.z), minf(1.0, delta * 11.0))
	if not player.is_on_floor():
		player.velocity.y -= 22.0 * delta
	else:
		player.velocity.y = -0.5
	player.move_and_slide()
	player.position.x = clampf(player.position.x, -CITY_LIMIT, CITY_LIMIT)
	player.position.z = clampf(player.position.z, -CITY_LIMIT, CITY_LIMIT)

func _drive_vehicle(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var direction := Vector3(input.x, 0.0, input.y)
	if direction.length() > 1.0:
		direction = direction.normalized()
	vehicle.velocity.x = move_toward(vehicle.velocity.x, direction.x * VEHICLE_SPEED, 40.0 * delta)
	vehicle.velocity.z = move_toward(vehicle.velocity.z, direction.z * VEHICLE_SPEED, 40.0 * delta)
	if direction.length() > 0.08:
		vehicle.rotation.y = lerp_angle(vehicle.rotation.y, atan2(direction.x, direction.z), minf(1.0, delta * 7.0))
	if not vehicle.is_on_floor():
		vehicle.velocity.y -= 22.0 * delta
	else:
		vehicle.velocity.y = -0.5
	vehicle.move_and_slide()
	vehicle.position.x = clampf(vehicle.position.x, -CITY_LIMIT, CITY_LIMIT)
	vehicle.position.z = clampf(vehicle.position.z, -CITY_LIMIT, CITY_LIMIT)

func _toggle_vehicle() -> void:
	if driving:
		if vehicle.velocity.length() > 1.5:
			status_label.text = "Slow down before leaving the van."
			return
		driving = false
		player.visible = true
		player_collision.disabled = false
		player.global_position = vehicle.global_position + Vector3(2.5, 0.1, 0.0)
		player.velocity = Vector3.ZERO
	else:
		if player.global_position.distance_to(vehicle.global_position) > 3.4:
			status_label.text = "Walk closer to the green courier van."
			return
		driving = true
		player.visible = false
		player_collision.disabled = true
		vehicle.velocity = Vector3.ZERO
	_update_hud()

func _check_delivery() -> void:
	var actor_position := vehicle.global_position if driving else player.global_position
	if actor_position.distance_to(delivery_points[current_delivery]) <= DELIVERY_RADIUS:
		if current_delivery < delivery_points.size() - 1:
			current_delivery += 1
			for index: int in delivery_markers.size():
				delivery_markers[index].visible = index == current_delivery
			status_label.text = "Package delivered. Next drop is live."
			_update_hud()
		else:
			_complete_mission()

func _complete_mission() -> void:
	mission_complete = true
	mission_active = false
	paused = false
	get_tree().paused = false
	if driving:
		_toggle_vehicle()
	result_time_label.text = "Route time  %s" % _format_time(elapsed)
	if best_time <= 0.0 or elapsed < best_time:
		best_time = elapsed
		_save_best_time()
		result_time_label.text += "\nNEW BEST"
	var reward := 1500 if mission_level >= 2 else 500
	credits += reward
	if mission_level >= 2:
		gems += 1
	level_unlocked = maxi(level_unlocked, 2)
	_save_profile()
	_update_profile_ui()
	result_time_label.text += "\nREWARD  %d CREDITS" % reward
	result_overlay.visible = true
	hud.visible = false
	if feature_overlay != null:
		feature_overlay.visible = false
	if touch_controls != null:
		touch_controls.visible = false
	for marker: Node3D in delivery_markers:
		marker.visible = false

func _start_mission(level: int = 1) -> void:
	get_tree().paused = false
	paused = false
	mission_active = true
	mission_complete = false
	mission_level = clampi(level, 1, level_unlocked)
	if mission_level >= 2:
		delivery_points = level_two_points.duplicate()
		delivery_names = level_two_names.duplicate()
	else:
		delivery_points = [Vector3(-16.0, 0.08, -16.0), Vector3(16.0, 0.08, 16.0)]
		delivery_names = ["North Market", "South Exchange"]
	current_delivery = 0
	elapsed = 0.0
	driving = false
	player.visible = true
	player_collision.disabled = false
	player.global_position = Vector3(-8.5, 0.1, 7.5)
	player.velocity = Vector3.ZERO
	vehicle.global_position = Vector3(-1.8, 0.65, 9.0)
	vehicle.velocity = Vector3.ZERO
	vehicle.rotation = Vector3.ZERO
	for index: int in delivery_markers.size():
		delivery_markers[index].visible = index == 0
	title_overlay.visible = false
	pause_overlay.visible = false
	result_overlay.visible = false
	hud.visible = true
	if feature_overlay != null:
		feature_overlay.visible = false
	if touch_controls != null:
		touch_controls.visible = true
	_update_hud()

func _show_title() -> void:
	get_tree().paused = false
	paused = false
	mission_active = false
	mission_complete = false
	title_overlay.visible = true
	pause_overlay.visible = false
	result_overlay.visible = false
	hud.visible = false
	if feature_overlay != null:
		feature_overlay.visible = false
	if touch_controls != null:
		touch_controls.visible = false
	_update_profile_ui()
	for marker: Node3D in delivery_markers:
		marker.visible = false

func _toggle_pause() -> void:
	if not mission_active or mission_complete:
		return
	paused = not paused
	get_tree().paused = paused
	pause_overlay.visible = paused

func _update_hud() -> void:
	if not mission_active:
		return
	var verb := "Drive to" if driving else "Walk to"
	objective_label.text = "%s  %s" % [verb, delivery_names[current_delivery]]
	status_label.text = "LEVEL %d  |  DROP %d OF %d  |  REACH THE MARKER" % [mission_level, current_delivery + 1, delivery_points.size()]
	mode_label.text = "MODE  %s" % ("DRIVING  |  ACTION TO EXIT" if driving else "ON FOOT  |  ACTION NEAR VAN")
	timer_label.text = "ROUTE TIME   %s" % _format_time(elapsed)
	best_label.text = "BEST   %s" % (_format_time(best_time) if best_time > 0.0 else "--:--")

func _update_camera(delta: float) -> void:
	if camera == null:
		return
	var target_node := vehicle if driving else player
	if target_node == null:
		return
	var target := target_node.global_position + Vector3(0.0, 1.0, 0.0)
	camera_target = camera_target.lerp(target, minf(1.0, delta * 8.0))
	var offset := Vector3(0.0, 7.4 if not driving else 8.2, 10.8 if not driving else 12.5)
	var desired := camera_target + offset
	camera.global_position = camera.global_position.lerp(desired, minf(1.0, delta * 5.0))
	camera.look_at(camera_target, Vector3.UP)

func _animate_delivery_marker(delta: float) -> void:
	for index: int in delivery_markers.size():
		var marker := delivery_markers[index]
		if not marker.visible:
			continue
		var pulse := 1.0 + sin(Time.get_ticks_msec() * 0.004) * 0.08
		marker.scale = Vector3.ONE * pulse
		marker.position.y = 0.08 + sin(Time.get_ticks_msec() * 0.003) * 0.06

func _format_time(value: float) -> String:
	var total_seconds := int(value)
	return "%02d:%02d" % [total_seconds / 60, total_seconds % 60]

func _load_best_time() -> void:
	if not FileAccess.file_exists("user://zxx_best_time.save"):
		return
	var file := FileAccess.open("user://zxx_best_time.save", FileAccess.READ)
	if file != null:
		best_time = float(file.get_as_text())

func _save_best_time() -> void:
	var file := FileAccess.open("user://zxx_best_time.save", FileAccess.WRITE)
	if file != null:
		file.store_string(str(best_time))

func _load_profile() -> void:
	if not FileAccess.file_exists("user://zxx_profile.save"):
		return
	var file := FileAccess.open("user://zxx_profile.save", FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		credits = int(parsed.get("credits", credits))
		gems = int(parsed.get("gems", gems))
		level_unlocked = clampi(int(parsed.get("level_unlocked", level_unlocked)), 1, 2)

func _save_profile() -> void:
	var file := FileAccess.open("user://zxx_profile.save", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"credits": credits, "gems": gems, "level_unlocked": level_unlocked}))
