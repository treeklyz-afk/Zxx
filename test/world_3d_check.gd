extends SceneTree
## City Courier runtime smoke test: scene boot, actors, mission state and movement.

var _failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var packed := load(str(ProjectSettings.get_setting("application/run/main_scene"))) as PackedScene
	_check(packed != null, "active City Courier scene must load")
	if packed == null:
		_finish()
		return
	var world: Node = packed.instantiate()
	root.add_child(world)
	await process_frame
	await process_frame
	_check(world is Node3D, "active world must be Node3D")
	var camera := world.get_node_or_null("ThirdPersonCamera") as Camera3D
	var player := world.get_node_or_null("CourierPlayer") as CharacterBody3D
	var van := world.get_node_or_null("CourierVan") as CharacterBody3D
	_check(camera != null, "third-person camera must exist")
	_check(player != null, "courier player must exist")
	_check(van != null, "delivery van must exist")
	_check(world.get_node_or_null("DeliveryMarker_1") != null, "first delivery marker must exist")
	_check(world.get_node_or_null("DeliveryMarker_2") != null, "second delivery marker must exist")

	if world.has_method("_start_mission") and player != null:
		world.call("_start_mission")
		await process_frame
		_check(world.get("mission_active") == true, "mission must start")
		var start: Vector3 = player.global_position
		Input.action_press("move_right")
		for _frame: int in range(12):
			await physics_frame
		Input.action_release("move_right")
		_check(player.global_position.distance_to(start) > 0.1, "movement input must move the courier")
	else:
		_failures.append("mission start hook must exist")

	world.queue_free()
	await process_frame
	_finish()

func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)

func _finish() -> void:
	if _failures.is_empty():
		print("[city-courier] PASS: scene, camera, courier, van, markers, mission and movement")
		quit(0)
		return
	for failure: String in _failures:
		push_error("[city-courier] " + failure)
	quit(1)
