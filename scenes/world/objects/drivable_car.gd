extends CharacterBody2D
class_name DrivableCar

## 주행 가능한 전술 SUV 차량 (WASD 주행, 전조등, 트렁크 보관, 연료/내구도, 로드킬)

var interactable_type: Vector2i = TileManager.INTERACT_DRIVABLE_CAR
var rotation_angle: float = 0.0

var fuel: float = 75.0
var max_fuel: float = 100.0
var hp: float = 200.0
var max_hp: float = 200.0
var current_speed: float = 0.0
var max_forward_speed: float = 340.0
var max_reverse_speed: float = 120.0
var acceleration: float = 260.0
var turn_rate: float = 2.6

var headlights_on: bool = false
var is_braking: bool = false
var driver: Node2D = null
var trunk_inventory: Inventory = null
var spawn_key: Variant = null
var skip_default_trunk_loot: bool = false

var _car_spr: Sprite2D = null
var _visuals: Node2D = null
var _headlight_left: PointLight2D = null
var _headlight_right: PointLight2D = null
var _engine_sfx_timer: float = 0.0
var _noise_timer: float = 0.0
var _crash_cd: float = 0.0
var _hit_cooldowns: Dictionary = {} # instance_id -> remaining_sec

static var _shared_headlight_tex: GradientTexture2D = null

static func _get_headlight_tex() -> GradientTexture2D:
	if _shared_headlight_tex == null:
		var grad := GradientTexture2D.new()
		grad.width = 128
		grad.height = 128
		grad.fill = GradientTexture2D.FILL_RADIAL
		grad.fill_from = Vector2(0.5, 0.5)
		grad.fill_to = Vector2(0.5, 0.0)
		var g := Gradient.new()
		g.colors = PackedColorArray([Color(1.0, 0.96, 0.85, 1.0), Color(0.85, 0.8, 0.65, 0.45), Color(0, 0, 0, 0)])
		g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		grad.gradient = g
		_shared_headlight_tex = grad
	return _shared_headlight_tex

static func compute_roadkill_damage(spd: float) -> float:
	var mag: float = absf(spd)
	if mag < 120.0:
		return 0.0
	return clampf((mag - 80.0) * 0.55, 25.0, 140.0)

func _ready() -> void:
	collision_layer = 1
	collision_mask = 1
	add_to_group("drivable_cars")
	rotation = rotation_angle
	_setup_collision()
	_setup_visuals()
	_setup_headlights()
	_setup_trunk_inventory()

func _setup_collision() -> void:
	if has_node("CollisionShape2D"):
		return
	var cs := CollisionShape2D.new()
	cs.name = "CollisionShape2D"
	var rect := RectangleShape2D.new()
	rect.size = Vector2(82.0, 38.0)
	cs.shape = rect
	add_child(cs)

func _setup_visuals() -> void:
	_visuals = get_node_or_null("Visuals") as Node2D
	if _visuals == null:
		_visuals = Node2D.new()
		_visuals.name = "Visuals"
		add_child(_visuals)
	_car_spr = Sprite2D.new()
	_car_spr.name = "CarPixelSprite"
	_car_spr.centered = true
	_car_spr.region_enabled = true
	# world_props 인덱스 4 (slot 5) - 군용/전술 SUV
	_car_spr.region_rect = Rect2(192.0, 0.0, 48.0, 96.0)
	_car_spr.rotation = PI * 0.5
	_car_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_car_spr.z_index = 1
	if PixelAssetManager:
		var props_tex := PixelAssetManager.get_canvas_texture("props/world_props")
		if props_tex:
			_car_spr.texture = props_tex
		_car_spr.material = PixelAssetManager.create_pixel_entity_material(0.20)
	_visuals.add_child(_car_spr)
	_visuals.draw.connect(_on_visuals_draw)
	_visuals.queue_redraw()

func _setup_headlights() -> void:
	var tex := _get_headlight_tex()
	for side_idx in range(2):
		var pl := PointLight2D.new()
		pl.name = "HeadlightL" if side_idx == 0 else "HeadlightR"
		pl.texture = tex
		pl.position = Vector2(115.0, -14.0 if side_idx == 0 else 14.0)
		pl.texture_scale = 2.9
		pl.color = Color(1.0, 0.94, 0.78)
		pl.energy = 1.45
		pl.height = 42.0
		pl.enabled = headlights_on
		add_child(pl)
		if side_idx == 0:
			_headlight_left = pl
		else:
			_headlight_right = pl

func _setup_trunk_inventory() -> void:
	if trunk_inventory != null:
		return
	trunk_inventory = Inventory.new()
	trunk_inventory.name = "TrunkInventory"
	trunk_inventory.max_slots = 8
	trunk_inventory.clear()
	add_child(trunk_inventory)
	if skip_default_trunk_loot:
		return
	# 기본 비상 트렁크 보급품 배치
	if randf() < 0.65:
		trunk_inventory.add_item("연료통", 1)
	if randf() < 0.55:
		trunk_inventory.add_item("고철", randi_range(1, 3))
	if randf() < 0.45:
		trunk_inventory.add_item("구급상자", 1)

func to_state_dict() -> Dictionary:
	var trunk_copy: Array = []
	if trunk_inventory != null and trunk_inventory.items is Array:
		for slot in trunk_inventory.items:
			trunk_copy.append(slot.duplicate(true) if slot is Dictionary else null)
	return {
		"pos": global_position,
		"rotation": rotation,
		"fuel": fuel,
		"max_fuel": max_fuel,
		"hp": hp,
		"max_hp": max_hp,
		"headlights_on": headlights_on,
		"spawn_key": spawn_key,
		"trunk_items": trunk_copy
	}

func apply_state_dict(d: Dictionary) -> void:
	if d.has("pos") and d["pos"] is Vector2:
		position = d["pos"]
	if d.has("rotation"):
		rotation_angle = float(d["rotation"])
		rotation = rotation_angle
	if d.has("max_fuel"):
		max_fuel = maxf(1.0, float(d["max_fuel"]))
	if d.has("fuel"):
		fuel = clampf(float(d["fuel"]), 0.0, max_fuel)
	if d.has("max_hp"):
		max_hp = maxf(1.0, float(d["max_hp"]))
	if d.has("hp"):
		hp = clampf(float(d["hp"]), 0.0, max_hp)
	if d.has("spawn_key"):
		spawn_key = d["spawn_key"]
	headlights_on = bool(d.get("headlights_on", false))
	if _headlight_left:
		_headlight_left.enabled = headlights_on
	if _headlight_right:
		_headlight_right.enabled = headlights_on
	if trunk_inventory != null and d.get("trunk_items") is Array:
		trunk_inventory.load_items(d["trunk_items"])
	if _visuals:
		_visuals.queue_redraw()

func _on_visuals_draw() -> void:
	if _visuals == null:
		return
	var shadow_off := Vector2(5.0, 6.0).rotated(-rotation)
	_visuals.draw_rect(Rect2(shadow_off - Vector2(44.0, 20.0), Vector2(88.0, 40.0)), Color(0.02, 0.03, 0.05, 0.45))
	# 전조등 점등 시 헤드라이트 팁 표시
	if headlights_on:
		_visuals.draw_circle(Vector2(43.0, -11.0), 3.0, Color(1.0, 0.95, 0.7, 0.9))
		_visuals.draw_circle(Vector2(43.0, 11.0), 3.0, Color(1.0, 0.95, 0.7, 0.9))
	# 제동/후진 시 후미등 점등
	if is_braking or current_speed < -5.0:
		_visuals.draw_circle(Vector2(-42.0, -11.0), 2.8, Color(1.0, 0.2, 0.15, 0.92))
		_visuals.draw_circle(Vector2(-42.0, 11.0), 2.8, Color(1.0, 0.2, 0.15, 0.92))

func get_prompt_text() -> String:
	var f_pct: int = int(round(clampf(fuel / maxf(1.0, max_fuel), 0.0, 1.0) * 100.0))
	var h_pct: int = int(round(clampf(hp / maxf(1.0, max_hp), 0.0, 1.0) * 100.0))
	return "[E] 차량 탑승  [T] 트렁크  [R] 연료/수리 (연료 %d%% | 내구 %d%%)" % [f_pct, h_pct]

func _set_driver_seated_state(p: Node2D, seated: bool) -> void:
	if p == null or not is_instance_valid(p):
		return
	var p_vis := p.get_node_or_null("Visuals") as CanvasItem
	if p_vis:
		p_vis.visible = not seated
	var p_col := p.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if p_col:
		p_col.disabled = seated
	var p_light := p.get_node_or_null("PlayerLighting")
	if p_light and p_light.get("flashlight") != null and p_light.flashlight is CanvasItem:
		p_light.flashlight.visible = not seated
	if "active_vehicle" in p:
		p.active_vehicle = self if seated else null

func try_board(p: Node2D) -> bool:
	if driver != null or p == null or not is_instance_valid(p):
		return false
	if hp <= 0.0:
		if EventBus and EventBus.has_signal("event_logged"):
			EventBus.event_logged.emit("[icon:warn] 차량 차체가 파손되어 시동이 걸리지 않습니다. ([R] 차량 수리 필요)")
		return false
	driver = p
	_set_driver_seated_state(p, true)
	var idet := p.get_node_or_null("InteractionDetector")
	if idet != null and "interact_cooldown" in idet:
		idet.interact_cooldown = maxf(float(idet.interact_cooldown), 0.35)
	p.global_position = global_position
	p.rotation = rotation
	_engine_sfx_timer = 0.0
	if SoundManager:
		SoundManager.play("car_engine_start")
	if EventBus and EventBus.has_signal("noise_created"):
		EventBus.noise_created.emit(global_position, 280.0, "vehicle")
	if EventBus and EventBus.has_signal("event_logged"):
		EventBus.event_logged.emit("[icon:star] 전술 차량에 탑승했습니다. (WASD 주행 / [E] 하차 / [F] 전조등 / [T] 트렁크 / [R] 보수)")
	return true

func _find_safe_dismount_position(p: Node2D) -> Vector2:
	var candidates: Array[Vector2] = [
		Vector2(0.0, 38.0),
		Vector2(0.0, -38.0),
		Vector2(-56.0, 0.0),
		Vector2(56.0, 0.0),
		Vector2(-46.0, 36.0),
		Vector2(-46.0, -36.0),
		Vector2(46.0, 36.0),
		Vector2(46.0, -36.0)
	]
	if not is_inside_tree() or get_world_2d() == null or get_world_2d().direct_space_state == null:
		return global_position + candidates[0].rotated(rotation)
	var space_state := get_world_2d().direct_space_state
	var excl: Array = [self]
	if p != null and is_instance_valid(p):
		excl.append(p)
	var circle := CircleShape2D.new()
	circle.radius = 14.0
	for off in candidates:
		var cand: Vector2 = global_position + off.rotated(rotation)
		var ray_q := PhysicsRayQueryParameters2D.create(global_position, cand, 1, excl)
		ray_q.collide_with_areas = false
		if not space_state.intersect_ray(ray_q).is_empty():
			continue
		var shape_q := PhysicsShapeQueryParameters2D.new()
		shape_q.shape = circle
		shape_q.transform = Transform2D(0.0, cand)
		shape_q.collision_mask = 1
		shape_q.exclude = excl
		shape_q.collide_with_areas = false
		if space_state.intersect_shape(shape_q, 1).is_empty():
			return cand
	return global_position

func dismount() -> void:
	if driver == null or not is_instance_valid(driver):
		driver = null
		return
	var p: Node2D = driver
	driver = null
	var exit_pos := _find_safe_dismount_position(p)
	p.global_position = exit_pos
	_set_driver_seated_state(p, false)
	var idet := p.get_node_or_null("InteractionDetector")
	if idet != null and "interact_cooldown" in idet:
		idet.interact_cooldown = 0.45
	current_speed *= 0.25
	is_braking = false
	if _visuals:
		_visuals.queue_redraw()
	if SoundManager:
		SoundManager.play("door_close")
	if EventBus and EventBus.has_signal("event_logged"):
		EventBus.event_logged.emit("[icon:door_exit] 차량에서 하차했습니다.")

func take_damage(amount: float, _dir: Vector2 = Vector2.ZERO) -> void:
	if amount <= 0.0:
		return
	hp = maxf(0.0, hp - amount)
	if SoundManager:
		SoundManager.play("car_crash" if hp <= 0.0 else "armor_ricochet", 0.85)
	if is_inside_tree() and get_tree() and get_tree().current_scene:
		var ps := get_tree().current_scene.get_node_or_null("ParticleSystem")
		if ps and ps.has_method("emit"):
			ps.emit("spark", global_position.x, global_position.y, 6)
	if driver != null and is_instance_valid(driver):
		if EventBus and EventBus.has_signal("camera_shake_requested"):
			EventBus.camera_shake_requested.emit(4.5 if hp <= 0.0 else 2.2, 0.16 if hp <= 0.0 else 0.10)
		if hp <= 0.0:
			if EventBus and EventBus.has_signal("event_logged"):
				EventBus.event_logged.emit("[icon:warn] 차량 차체가 파손되어 긴급 하차했습니다!")
			dismount()

func toggle_headlights() -> bool:
	headlights_on = not headlights_on
	if _headlight_left:
		_headlight_left.enabled = headlights_on
	if _headlight_right:
		_headlight_right.enabled = headlights_on
	if _visuals:
		_visuals.queue_redraw()
	if SoundManager:
		SoundManager.play("menu_select")
	return headlights_on

func refuel(amount: float) -> float:
	if amount <= 0.0:
		return 0.0
	var before: float = fuel
	fuel = clampf(fuel + amount, 0.0, max_fuel)
	return fuel - before

func repair_hull(amount: float) -> float:
	if amount <= 0.0:
		return 0.0
	var before: float = hp
	hp = clampf(hp + amount, 0.0, max_hp)
	return hp - before

func _physics_process(delta: float) -> void:
	if _crash_cd > 0.0:
		_crash_cd = maxf(0.0, _crash_cd - delta)
	if not _hit_cooldowns.is_empty():
		var expired: Array = []
		for eid in _hit_cooldowns.keys():
			var rem: float = float(_hit_cooldowns[eid]) - delta
			if rem <= 0.0:
				expired.append(eid)
			else:
				_hit_cooldowns[eid] = rem
		for eid in expired:
			_hit_cooldowns.erase(eid)

	var can_drive: bool = (
		driver != null
		and is_instance_valid(driver)
		and not bool(driver.get("ui_input_blocked"))
		and (driver.get("hp") == null or float(driver.get("hp")) > 0.0)
	)
	if driver != null and is_instance_valid(driver) and driver.get("hp") != null and float(driver.get("hp")) <= 0.0:
		dismount()
		return

	is_braking = false
	if can_drive:
		var throttle: float = float(int(Input.is_physical_key_pressed(KEY_W)) - int(Input.is_physical_key_pressed(KEY_S)))
		var steer: float = float(int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A)))
		if fuel > 0.0 and hp > 0.0:
			if throttle > 0.0:
				if current_speed < -10.0:
					is_braking = true
					current_speed = move_toward(current_speed, 0.0, acceleration * 2.1 * delta)
				else:
					current_speed = move_toward(current_speed, max_forward_speed, acceleration * delta)
			elif throttle < 0.0:
				if current_speed > 10.0:
					is_braking = true
					current_speed = move_toward(current_speed, 0.0, acceleration * 2.2 * delta)
				else:
					current_speed = move_toward(current_speed, -max_reverse_speed, acceleration * 0.75 * delta)
			else:
				current_speed = move_toward(current_speed, 0.0, 180.0 * delta)

			if absf(current_speed) > 8.0 and absf(steer) > 0.01:
				var abs_spd: float = absf(current_speed)
				var speed_factor: float = clampf(abs_spd / 95.0, 0.25, 1.0)
				var high_speed_damp: float = lerpf(1.0, 0.82, clampf((abs_spd - 220.0) / 120.0, 0.0, 1.0))
				var rev_sign: float = -1.0 if current_speed < 0.0 else 1.0
				rotation += steer * turn_rate * speed_factor * high_speed_damp * rev_sign * delta

			var fuel_drain: float = (0.85 if absf(throttle) > 0.01 else 0.06) * delta
			fuel = maxf(0.0, fuel - fuel_drain)
		else:
			current_speed = move_toward(current_speed, 0.0, 240.0 * delta)

		_engine_sfx_timer -= delta
		if _engine_sfx_timer <= 0.0 and fuel > 0.0 and hp > 0.0:
			_engine_sfx_timer = 0.42 if absf(current_speed) > 40.0 else 0.90
			if SoundManager:
				SoundManager.play("car_engine_loop")
		_noise_timer -= delta
		if _noise_timer <= 0.0 and absf(current_speed) > 35.0:
			_noise_timer = 0.55
			if EventBus and EventBus.has_signal("noise_created"):
				EventBus.noise_created.emit(global_position, 420.0, "vehicle")
	else:
		current_speed = move_toward(current_speed, 0.0, 260.0 * delta)

	var forward_vec := Vector2.RIGHT.rotated(rotation)
	velocity = forward_vec * current_speed
	var pre_speed: float = absf(current_speed)
	move_and_slide()

	if get_slide_collision_count() > 0:
		if pre_speed >= 140.0 and _crash_cd <= 0.0:
			_crash_cd = 0.5
			hp = maxf(0.0, hp - 4.0)
			if SoundManager:
				SoundManager.play("car_crash")
			if EventBus and EventBus.has_signal("camera_shake_requested"):
				EventBus.camera_shake_requested.emit(3.5, 0.16)
		var proj: float = velocity.dot(forward_vec)
		current_speed = proj

	if can_drive and driver != null and is_instance_valid(driver):
		driver.global_position = global_position
		driver.rotation = rotation
		_process_roadkill(forward_vec)

	if _visuals:
		_visuals.queue_redraw()

func _process_roadkill(forward_vec: Vector2) -> void:
	var dmg: float = compute_roadkill_damage(current_speed)
	if dmg <= 0.0 or not is_inside_tree() or get_tree() == null:
		return
	var ps: Node = get_tree().current_scene.get_node_or_null("ParticleSystem") if get_tree().current_scene else null
	for node in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(node) or not (node is Node2D):
			continue
		if node.get("hp") != null and float(node.get("hp")) <= 0.0:
			continue
		var eid: int = node.get_instance_id()
		if _hit_cooldowns.has(eid):
			continue
		if global_position.distance_to(node.global_position) <= 46.0:
			_hit_cooldowns[eid] = 0.6
			if node.has_method("take_damage"):
				node.take_damage(dmg, forward_vec * 1.8)
			hp = maxf(0.0, hp - 6.0)
			current_speed *= 0.85
			if SoundManager:
				SoundManager.play("car_crash")
			if ps and ps.has_method("emit"):
				ps.emit("blood", node.global_position.x, node.global_position.y, 8)
				ps.emit("spark", global_position.x, global_position.y, 4)
