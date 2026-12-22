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
var current_delivery := 0
var mission_active := false
var mission_complete := false
var driving := false
var paused := false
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

var ground_material: StandardMaterial3D
var road_material: StandardMaterial3D
var sidewalk_material: StandardMaterial3D
var building_materials: Array[StandardMaterial3D] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_input_actions()
	_load_best_time()
	_build_environment()
	_build_city()
	_build_actors()
	_build_ui()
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

	for index: int in delivery_points.size():
		_create_delivery_marker(index, delivery_points[index])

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
	title.text = "CITY COURIER"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 48)
	title.add_theme_color_override("font_color", Color("fff5dc"))
	title_content.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "A compact urban delivery run"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 18)
	subtitle.add_theme_color_override("font_color", Color("83d8c2"))
	title_content.add_child(subtitle)
	var instructions := Label.new()
	instructions.text = "Deliver two packages across the block.\nWalk to the green van, press E, and follow the glowing drop markers."
	instructions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instructions.add_theme_font_size_override("font_size", 16)
	instructions.add_theme_color_override("font_color", Color("c2d1ce"))
	title_content.add_child(instructions)
	start_button = Button.new()
	start_button.text = "START DELIVERY"
	start_button.custom_minimum_size = Vector2(260.0, 54.0)
	start_button.add_theme_font_size_override("font_size", 18)
	start_button.pressed.connect(_start_mission)
	title_content.add_child(start_button)
	var title_hint := Label.new()
	title_hint.text = "Original compact prototype • Godot 4 • catalog-assisted 3D assets"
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
	label.text = "DROP %d\n%s" % [index + 1, delivery_names[index]]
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
	result_overlay.visible = true
	hud.visible = false
	for marker: Node3D in delivery_markers:
		marker.visible = false

func _start_mission() -> void:
	get_tree().paused = false
	paused = false
	mission_active = true
	mission_complete = false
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
	status_label.text = "Drop %d of %d  •  Reach the glowing marker" % [current_delivery + 1, delivery_points.size()]
	mode_label.text = "MODE  %s" % ("DRIVING  •  E to exit" if driving else "ON FOOT  •  E near van to drive")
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
