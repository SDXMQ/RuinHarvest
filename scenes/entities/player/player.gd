extends CharacterBody2D
class_name Player

signal stats_changed
signal interact_prompt(can_interact: bool, prompt_text: String)
signal object_interacted(world_pos: Vector2, tile_pos: Vector2i, type: Vector2i)
signal channel_started(duration: float, item_name: String)
signal channel_progress(current: float, total: float)
signal channel_completed()
signal channel_cancelled()

@export var walk_speed: float = 120.0
@export var sprint_speed: float = 210.0
@export var crouch_speed: float = 60.0
@export var acceleration: float = 1200.0
@export var friction: float = 900.0

var is_crouching: bool = false
var is_sprinting: bool = false
var _overweight_tier: int = 0
var ui_input_blocked: bool = false
var active_vehicle: Node2D = null
var custom_death_handler: Callable = Callable()

var is_channeling: bool = false
var channel_timer: float = 0.0
var channel_duration: float = 0.0
var channel_item_name: String = ""
var channel_on_complete: Callable = Callable()
var channel_cancel_on_move: bool = false

var inventory_grid: InventoryGrid

@onready var survival_stats = $SurvivalStats
@onready var weapon_handler = $WeaponHandler
@onready var interaction_detector = $InteractionDetector
@onready var player_lighting = $PlayerLighting
@onready var player_camera = $PlayerCamera
@onready var player_visuals = $Visuals

func _stats() -> Node:
	return survival_stats if survival_stats else get_node_or_null("SurvivalStats")

func _weapons() -> Node:
	return weapon_handler if weapon_handler else get_node_or_null("WeaponHandler")

func _lighting() -> Node:
	return player_lighting if player_lighting else get_node_or_null("PlayerLighting")

# 외부 호환성을 위한 프록시 프로퍼티들
var hp: float:
	get:
		var s = _stats()
		return s.hp if s else 100.0
	set(v):
		var s = _stats()
		if s: s.hp = v
var stamina: float:
	get:
		var s = _stats()
		return s.stamina if s else 100.0
	set(v):
		var s = _stats()
		if s: s.stamina = v
var hunger: float:
	get:
		var s = _stats()
		return s.hunger if s else 100.0
	set(v):
		var s = _stats()
		if s: s.hunger = v
var thirst: float:
	get:
		var s = _stats()
		return s.thirst if s else 100.0
	set(v):
		var s = _stats()
		if s: s.thirst = v
var is_god_mode: bool:
	get:
		var s = _stats()
		return s.is_god_mode if s else false
	set(v):
		var s = _stats()
		if s: s.is_god_mode = v

var is_bleeding: bool:
	get:
		var s = _stats()
		return s.is_bleeding if s else false
	set(v):
		var s = _stats()
		if s: s.is_bleeding = v
var is_infected: bool:
	get:
		var s = _stats()
		return s.is_infected if s else false
	set(v):
		var s = _stats()
		if s: s.is_infected = v
var is_fractured: bool:
	get:
		var s = _stats()
		return s.is_fractured if s else false
	set(v):
		var s = _stats()
		if s: s.is_fractured = v
var is_exhausted: bool:
	get:
		var s = _stats()
		return s.is_exhausted if s else false
	set(v):
		var s = _stats()
		if s: s.is_exhausted = v
var painkiller_timer: float:
	get:
		var s = _stats()
		return s.painkiller_timer if s else 0.0
	set(v):
		var s = _stats()
		if s: s.painkiller_timer = v
var painkiller_damage_reduction: float:
	get:
		var s = _stats()
		return s.painkiller_damage_reduction if s else 0.0
	set(v):
		var s = _stats()
		if s: s.painkiller_damage_reduction = v

var max_hp: float:
	get:
		var s = _stats()
		return s.max_hp if s else 100.0
	set(v):
		var s = _stats()
		if s: s.max_hp = v
var max_stamina: float:
	get:
		var s = _stats()
		return s.max_stamina if s else 100.0
	set(v):
		var s = _stats()
		if s: s.max_stamina = v
var max_hunger: float:
	get:
		var s = _stats()
		return s.max_hunger if s else 100.0
	set(v):
		var s = _stats()
		if s: s.max_hunger = v
var max_thirst: float:
	get:
		var s = _stats()
		return s.max_thirst if s else 100.0
	set(v):
		var s = _stats()
		if s: s.max_thirst = v
var armor_defense: float:
	get:
		var s = _stats()
		return s.armor_defense if s else 0.0
	set(v):
		var s = _stats()
		if s: s.armor_defense = v

var equipment: Dictionary:
	get:
		var w = _weapons()
		return w.equipment if w else {}
	set(v):
		var w = _weapons()
		if w: w.equipment = v
var equipped_weapon: String:
	get:
		var w = _weapons()
		return w.equipped_weapon if w else "맨손"
	set(v):
		var w = _weapons()
		if w: w.equipped_weapon = v
var equipped_weapon_data: Dictionary:
	get:
		var w = _weapons()
		return w.equipped_weapon_data if w else {}
	set(v):
		var w = _weapons()
		if w: w.equipped_weapon_data = v
var active_weapon_slot: String:
	get:
		var w = _weapons()
		return w.active_weapon_slot if w else "primary1"
	set(v):
		var w = _weapons()
		if w: w.active_weapon_slot = v

var flashlight_enabled: bool:
	get:
		var l = _lighting()
		return l.flashlight_enabled if l else true
	set(v):
		var l = _lighting()
		if l: l.set_flashlight(v)

func _ready() -> void:
	add_to_group("player")
	_is_dying = false
	if player_visuals and player_visuals.has_method("reset_visual_state"):
		player_visuals.reset_visual_state()
	if not has_node("InventoryGrid"):
		inventory_grid = InventoryGrid.new()
		inventory_grid.name = "InventoryGrid"
		inventory_grid.has_secure_container = true
		inventory_grid.resize_grid(6, 5)
		add_child(inventory_grid)
	else:
		inventory_grid = get_node("InventoryGrid")
		inventory_grid.has_secure_container = true


	# 컴포넌트 시그널 릴레이
	if survival_stats:
		survival_stats.stats_changed.connect(func(): stats_changed.emit())
	if interaction_detector:
		interaction_detector.interact_prompt.connect(func(can, text): interact_prompt.emit(can, text))
		interaction_detector.object_interacted.connect(func(pos, tile, type): object_interacted.emit(pos, tile, type))

	EventBus.player_damaged.connect(_on_player_damaged)
	EventBus.player_died.connect(_on_death)

func _process(_delta: float) -> void:
	if hp <= 0 or _is_dying or ui_input_blocked or is_instance_valid(active_vehicle):
		return
	_update_aim()

## 조준 방향 갱신: 게임패드 오른쪽 스틱이 기울어져 있으면 스틱 방향, 마우스가 움직이면 다시 마우스를 따른다.
var aim_with_gamepad: bool = false
var _pad_trigger_down: bool = false
var _last_mouse_screen_pos: Vector2 = Vector2.ZERO

func _update_aim() -> void:
	var stick := InputBindings.get_aim_vector()
	var mouse_screen := get_viewport().get_mouse_position() if get_viewport() else Vector2.ZERO
	if stick != Vector2.ZERO:
		aim_with_gamepad = true
		rotation = stick.angle()
	elif aim_with_gamepad and mouse_screen.distance_to(_last_mouse_screen_pos) > 4.0:
		aim_with_gamepad = false
	_last_mouse_screen_pos = mouse_screen
	if not aim_with_gamepad:
		look_at(get_global_mouse_position())

## 조준 지점(월드 좌표). 게임패드 조준 중에는 바라보는 방향으로 distance만큼 떨어진 지점.
func get_aim_world_position(distance: float = 160.0) -> Vector2:
	if aim_with_gamepad:
		var stick_len: float = clampf(InputBindings.get_aim_vector().length(), 0.35, 1.0)
		return global_position + Vector2.RIGHT.rotated(rotation) * distance * stick_len
	return get_global_mouse_position()

func _physics_process(delta: float) -> void:
	if hp <= 0: return
	if is_instance_valid(active_vehicle):
		velocity = Vector2.ZERO
		is_sprinting = false
		if player_camera:
			player_camera.is_aiming_ads = false
		_handle_channeling(delta)
		return
	if ui_input_blocked:
		is_sprinting = false
		if player_camera:
			player_camera.is_aiming_ads = false
		velocity = velocity.move_toward(Vector2.ZERO, friction * delta)
		move_and_slide()
	else:
		_handle_movement(delta)
	_handle_channeling(delta)

func _unhandled_input(event: InputEvent) -> void:
	if hp <= 0 or ui_input_blocked: return
	if is_instance_valid(active_vehicle):
		if event.is_action_pressed("interact"):
			if active_vehicle.has_method("dismount"):
				active_vehicle.dismount()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("flashlight"):
			if active_vehicle.has_method("toggle_headlights"):
				var hl_on: bool = active_vehicle.toggle_headlights()
				if EventBus and EventBus.has_signal("event_logged"):
					EventBus.event_logged.emit("[icon:power] 차량 전조등: %s" % ("ON" if hl_on else "OFF"))
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("vehicle_horn"):
			if SoundManager:
				SoundManager.play("car_horn")
			if EventBus and EventBus.has_signal("noise_created"):
				EventBus.noise_created.emit(active_vehicle.global_position, 380.0, "vehicle")
			get_viewport().set_input_as_handled()
			return
		return
	
	if event.is_action_pressed("flashlight"):
		player_lighting.toggle_flashlight()
		if SoundManager: SoundManager.play("menu_select")
		
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		var r_code = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if r_code == KEY_R and event.alt_pressed:
			if weapon_handler and weapon_handler.has_method("cycle_ammo_type"):
				weapon_handler.cycle_ammo_type()
			get_viewport().set_input_as_handled()
			return
		
	if event.is_action_pressed("reload"):
		weapon_handler.start_reload()
		
	if event.is_action_released("attack"):
		if weapon_handler:
			weapon_handler.set_trigger_held(false)

	var is_attack_press: bool = event.is_action_pressed("attack")
	# 아날로그 트리거는 누르고 있는 동안 모션 이벤트가 반복되므로 최초 1회만 '누름'으로 처리
	if event is InputEventJoypadMotion:
		if is_attack_press:
			is_attack_press = not _pad_trigger_down
			_pad_trigger_down = true
		elif event.is_action_released("attack"):
			_pad_trigger_down = false
	if is_attack_press:
		if is_channeling:
			cancel_channeling()
		if weapon_handler:
			weapon_handler.set_trigger_held(true)
			weapon_handler.try_attack(Vector2.RIGHT.rotated(rotation), global_position)
		
	if event.is_action_pressed("weapon_prev"):
		if is_channeling:
			cancel_channeling()
		weapon_handler.cycle_weapon(-1)
	elif event.is_action_pressed("weapon_next"):
		if is_channeling:
			cancel_channeling()
		weapon_handler.cycle_weapon(1)

	if not event.is_echo():
		if event.is_action_pressed("weapon_slot_1"):
			if is_channeling: cancel_channeling()
			weapon_handler.switch_weapon_slot("primary1")
		elif event.is_action_pressed("weapon_slot_2"):
			if is_channeling: cancel_channeling()
			weapon_handler.switch_weapon_slot("primary2")
		elif event.is_action_pressed("weapon_slot_3"):
			if is_channeling: cancel_channeling()
			weapon_handler.switch_weapon_slot("sidearm")
		elif event.is_action_pressed("weapon_slot_4"):
			if is_channeling: cancel_channeling()
			weapon_handler.switch_weapon_slot("throwable")
		elif event.is_action_pressed("quick_bleed"): _use_quickslot_item("bleed")
		elif event.is_action_pressed("quick_heal"): _use_quickslot_item("heal")
		elif event.is_action_pressed("quick_food"): _use_quickslot_item("food")
		elif event.is_action_pressed("quick_water"): _use_quickslot_item("water")
		elif event.is_action_pressed("nvg"):
			var l = _lighting()
			if l and l.has_method("toggle_nvg"):
				l.toggle_nvg()
				if SoundManager: SoundManager.play("menu_select")
				if EventBus.has_signal("event_logged"):
					EventBus.event_logged.emit("[icon:nvg] 야간투시경(NVG): %s" % ("ON" if l.nvg_enabled else "OFF"))

func get_effective_max_stamina() -> float:
	var s = _stats()
	return s.get_effective_max_stamina() if (s and s.has_method("get_effective_max_stamina")) else max_stamina

func apply_painkiller_buff(duration: float = 60.0, reduction: float = 0.25) -> void:
	var s = _stats()
	if s and s.has_method("apply_painkiller_buff"):
		s.apply_painkiller_buff(duration, reduction)
	else:
		stats_changed.emit()

func apply_medical_effects(item_id: String) -> bool:
	var d := ItemDatabase.get_item_data(item_id)
	var effects: Dictionary = d.get("effects", {})
	var cured := false
	if effects.has("hp"):
		hp = min(max_hp, hp + float(effects["hp"]))
		cured = true
	if effects.get("cures_bleeding", false) and is_bleeding:
		is_bleeding = false
		cured = true
	if effects.get("cures_fracture", false) and is_fractured:
		is_fractured = false
		cured = true
	if (effects.get("cures_infection", false) or int(effects.get("infection", 0)) < 0 or item_id in ["항생제", "고급 치료킷", "수술 키트"]) and is_infected:
		is_infected = false
		cured = true
	if effects.has("damage_reduction_duration") or item_id == "진통제":
		apply_painkiller_buff(float(effects.get("damage_reduction_duration", 60.0)), float(effects.get("damage_reduction", 0.25)))
		cured = true
	stats_changed.emit()
	return cured

func static_get_channeling_duration(item_id: String, item_data: Dictionary = {}) -> float:
	return get_channeling_duration_for(item_id, item_data)

static func get_channeling_duration_for(item_id: String, item_data: Dictionary = {}) -> float:
	var cat = item_data.get("category", -1)
	var eff = item_data.get("effects", {})
	if item_id.contains("붕대") or item_id.contains("지혈") or item_id == "bandage":
		return 1.5
	elif item_id.contains("구급") or item_id.contains("수술") or item_id.contains("키트") or item_id.contains("부목") or item_id == "medkit":
		return 3.0
	elif cat == ItemDatabase.ItemCategory.FOOD or cat == ItemDatabase.ItemCategory.WATER or eff.has("hunger") or eff.has("thirst") or item_id.contains("통조림") or item_id.contains("식량") or item_id.contains("생수") or item_id.contains("음료") or item_id == "canned_beef":
		return 2.0
	elif cat == ItemDatabase.ItemCategory.MEDICAL:
		return 2.0
	return 2.0

func start_channeling(duration: float, item_name: String, on_complete_callable: Callable, cancel_on_move: bool = false) -> void:
	if is_channeling:
		cancel_channeling()
	is_channeling = true
	channel_duration = max(0.1, duration)
	channel_timer = 0.0
	channel_item_name = item_name
	channel_on_complete = on_complete_callable
	channel_cancel_on_move = cancel_on_move
	channel_started.emit(channel_duration, item_name)
	channel_progress.emit(0.0, channel_duration)

func cancel_channeling() -> void:
	if not is_channeling:
		return
	is_channeling = false
	channel_timer = 0.0
	channel_duration = 0.0
	channel_on_complete = Callable()
	channel_cancel_on_move = false
	var prev_name = channel_item_name
	channel_item_name = ""
	channel_cancelled.emit()
	if EventBus.has_signal("event_logged") and prev_name != "":
		EventBus.event_logged.emit("[icon:error] [%s] 사용이 취소되었습니다." % prev_name)

func complete_channeling() -> void:
	if not is_channeling:
		return
	is_channeling = false
	channel_timer = 0.0
	channel_duration = 0.0
	channel_item_name = ""
	channel_cancel_on_move = false
	var cb = channel_on_complete
	channel_on_complete = Callable()
	if cb.is_valid():
		cb.call()
	channel_completed.emit()

func _handle_channeling(delta: float) -> void:
	if not is_channeling:
		return
	channel_timer += delta
	channel_progress.emit(channel_timer, channel_duration)
	if channel_timer >= channel_duration:
		complete_channeling()

func use_consumable_item(item: Dictionary, item_data: Dictionary = {}, log_prefix: String = "") -> bool:
	if item.is_empty():
		return false
	var item_id := String(item.get("id", ""))
	var d: Dictionary = item_data if not item_data.is_empty() else (ItemDatabase.get_item_data(item_id) if ItemDatabase else {})
	var item_name := String(d.get("name", item_id))
	var duration := get_channeling_duration_for(item_id, d)
	var target_uid := String(item.get("uid", ""))
	var effects: Dictionary = d.get("effects", {}).duplicate(true)

	start_channeling(duration, item_name, func():
		if not is_instance_valid(self):
			return
		if inventory_grid:
			var cur_item: Dictionary = {}
			if target_uid != "":
				var uid_res := inventory_grid.find_item_recursive_by_predicate(func(it: Dictionary) -> bool:
					return String(it.get("uid", "")) == target_uid
				)
				if bool(uid_res.get("found", false)):
					cur_item = uid_res.get("item", {})
			if cur_item.is_empty():
				var id_res := inventory_grid.find_item_recursive_by_predicate(func(it: Dictionary) -> bool:
					return InventoryGrid.is_same_item_id(String(it.get("id", "")), item_id)
				)
				if bool(id_res.get("found", false)):
					cur_item = id_res.get("item", {})
			if cur_item.is_empty():
				if EventBus and EventBus.has_signal("event_logged"):
					EventBus.event_logged.emit("[icon:warn] 사용할 아이템이 인벤토리에 없어 취소되었습니다.")
				if SoundManager:
					SoundManager.play("hit_melee")
				return
			var amt := int(cur_item.get("amount", 1))
			if amt > 1:
				cur_item["amount"] = amt - 1
				inventory_grid.grid_changed.emit()
			else:
				var rm_uid := String(cur_item.get("uid", ""))
				if rm_uid != "":
					inventory_grid.remove_item_by_uid_recursive(rm_uid)
				else:
					inventory_grid.remove_item(item_id, 1)

		if effects.has("hp"):
			hp = min(max_hp, hp + float(effects["hp"]))
		if effects.has("hunger"):
			hunger = min(max_hunger, hunger + float(effects["hunger"]))
		if effects.has("thirst"):
			thirst = min(max_thirst, thirst + float(effects["thirst"]))
		if effects.has("stamina"):
			stamina = min(max_stamina, stamina + float(effects["stamina"]))
		if effects.get("cures_bleeding", false):
			is_bleeding = false
		if effects.get("cures_fracture", false):
			is_fractured = false
		if effects.get("cures_infection", false) or float(effects.get("infection", 0)) < 0.0:
			is_infected = false
		var pk_suffix := ""
		if effects.has("damage_reduction_duration") or item_id == "진통제":
			var dur: float = float(effects.get("damage_reduction_duration", 60.0))
			var red: float = float(effects.get("damage_reduction", 0.25))
			apply_painkiller_buff(dur, red)
			pk_suffix = " (%d초간 피해 -%d%%)" % [int(round(dur)), int(round(red * 100.0))]

		stats_changed.emit()
		if SoundManager:
			SoundManager.play("menu_select")
		if EventBus and EventBus.has_signal("event_logged"):
			EventBus.event_logged.emit("[icon:pill] %s%s 사용 완료!%s" % [log_prefix, item_name, pk_suffix])
	)
	if SoundManager:
		SoundManager.play("menu_select")
	if EventBus and EventBus.has_signal("event_logged"):
		EventBus.event_logged.emit("[icon:hourglass] %s 사용 시작 (%.1f초)..." % [item_name, duration])
	return true

static func _matches_quickslot_kind(id: String, d: Dictionary, slot_kind: String) -> bool:
	var cat: int = int(d.get("category", -1))
	var eff: Dictionary = d.get("effects", {}) if d.get("effects") is Dictionary else {}
	match slot_kind:
		"bleed":
			return cat == ItemDatabase.ItemCategory.MEDICAL and (bool(eff.get("cures_bleeding", false)) or id.contains("붕대") or id.contains("지혈"))
		"heal":
			return cat == ItemDatabase.ItemCategory.MEDICAL and (float(eff.get("hp", 0)) > 0.0 or bool(eff.get("cures_fracture", false)) or bool(eff.get("cures_infection", false)) or id.contains("구급") or id.contains("키트") or id.contains("부목"))
		"food":
			return cat == ItemDatabase.ItemCategory.FOOD or (cat != ItemDatabase.ItemCategory.WATER and float(eff.get("hunger", 0)) > 0.0)
		"water":
			return cat == ItemDatabase.ItemCategory.WATER or (cat != ItemDatabase.ItemCategory.FOOD and float(eff.get("thirst", 0)) > 0.0)
		_:
			return false

static func find_quickslot_item(inv_grid: InventoryGrid, slot_kind: String, cur_hunger: float = 100.0, cur_thirst: float = 100.0) -> Dictionary:
	if inv_grid == null:
		return {"item": {}, "data": {}, "total_count": 0}
	if slot_kind == "ration":
		var food_res := find_quickslot_item(inv_grid, "food", cur_hunger, cur_thirst)
		var water_res := find_quickslot_item(inv_grid, "water", cur_hunger, cur_thirst)
		var has_food := not (food_res.get("item", {}) as Dictionary).is_empty()
		var has_water := not (water_res.get("item", {}) as Dictionary).is_empty()
		if cur_hunger <= cur_thirst:
			return food_res if has_food else water_res
		return water_res if has_water else food_res
	var first_item: Dictionary = {}
	var first_data: Dictionary = {}
	var total_count: int = 0
	for item in inv_grid.get_all_items_flat(true):
		var id := String(item.get("id", ""))
		if id == "":
			continue
		var d: Dictionary = ItemDatabase.get_item_data(id) if ItemDatabase else {}
		if _matches_quickslot_kind(id, d, slot_kind):
			if first_item.is_empty():
				first_item = item
				first_data = d
			total_count += maxi(1, int(item.get("amount", 1)))
	return {"item": first_item, "data": first_data, "total_count": total_count}

func _use_quickslot_item(slot_kind: String) -> void:
	if not inventory_grid:
		return
	var res := find_quickslot_item(inventory_grid, slot_kind, hunger, thirst)
	var target_item: Dictionary = res.get("item", {})
	var target_data: Dictionary = res.get("data", {})
	if target_item.is_empty():
		if EventBus.has_signal("event_logged"):
			var label_map = {
				"bleed": "지혈제/붕대 [5]",
				"heal": "구급상자/부목 [6]",
				"food": "식량 [7]",
				"water": "생수/음료 [8]",
				"ration": "식량/생수 [7]"
			}
			EventBus.event_logged.emit("[icon:warn] 가방에 사용할 수 있는 %s 아이템이 없습니다." % label_map.get(slot_kind, "소비"))
		return

	use_consumable_item(target_item, target_data, "[퀵슬롯] ")

func _play_surface_footstep() -> void:
	if not SoundManager:
		return
	if is_crouching:
		SoundManager.play("footstep_crouch", 0.55)
		return
	if is_sprinting:
		SoundManager.play("footstep_sprint", 1.12)
		if EventBus.has_signal("noise_created"):
			EventBus.noise_created.emit(global_position, 140.0, "footstep")
		return
	var sfx = "footstep_grass"
	var chunk_mgr = get_node_or_null("/root/MainWorld/ChunkManager")
	var g_layer: TileMapLayer = chunk_mgr.ground_layer if (chunk_mgr and chunk_mgr.ground_layer) else null
	if g_layer == null and get_tree() and get_tree().current_scene:
		g_layer = get_tree().current_scene.get_node_or_null("TileMapLayer") as TileMapLayer
	if g_layer:
		var t_pos = g_layer.local_to_map(global_position)
		var atlas = g_layer.get_cell_atlas_coords(t_pos)
		if TileManager.is_road_asphalt(atlas) or TileManager.is_sidewalk_tile(atlas):
			sfx = "footstep_concrete"
		elif atlas == TileManager.TILE_FLOOR_WOOD:
			sfx = "footstep_wood"
		elif atlas == TileManager.TILE_FLOOR_TILE:
			sfx = "footstep_concrete"
		elif atlas == Vector2i(7, 2):
			sfx = "footstep_water"
	SoundManager.play(sfx)

func show_floating_text(text: String, color: Color = Color(1.0, 0.9, 0.4), duration: float = 0.8) -> void:
	var vis = player_visuals if player_visuals else get_node_or_null("Visuals")
	if vis and vis.has_method("show_floating_text"):
		vis.show_floating_text(text, color, duration)

func get_total_weight() -> float:
	var total = inventory_grid.get_total_weight() if inventory_grid else 0.0
	for slot in ["primary1", "primary2", "sidearm", "throwable", "helmet", "vest", "backpack"]:
		var eq: Dictionary = equipment.get(slot, {})
		if not eq.is_empty():
			total += InventoryGrid.get_item_total_weight(eq)
	return total

static func compute_movement_direction(raw_input: Vector2, facing_rotation: float, mode: int = 0) -> Vector2:
	if raw_input.length_squared() <= 0.0001:
		return Vector2.ZERO
	if mode == 1:
		var forward := Vector2.RIGHT.rotated(facing_rotation)
		var right := Vector2.DOWN.rotated(facing_rotation)
		return (forward * (-raw_input.y) + right * raw_input.x).normalized()
	return raw_input.normalized()

func _handle_movement(delta: float) -> void:
	var input_vector = Vector2.ZERO
	input_vector.x = Input.get_axis("move_left", "move_right")
	input_vector.y = Input.get_axis("move_up", "move_down")
	var move_mode: int = GameSettings.movement_mode if GameSettings else 0
	input_vector = compute_movement_direction(input_vector, rotation, move_mode)
	if is_channeling and channel_cancel_on_move and input_vector.length_squared() > 0.01:
		cancel_channeling()
	
	is_crouching = Input.is_action_pressed("crouch")
	is_sprinting = Input.is_action_pressed("sprint")
	if is_channeling:
		is_sprinting = false
	
	# 무게 과적(Overweight) 단계별 페널티 (35kg 주의: 스태미나 소모 1.3배 / 50kg 초과: 질주 불가 및 이속 -35%)
	var total_weight = get_total_weight()
	var cur_overweight_tier = 2 if total_weight > 50.0 else (1 if total_weight >= 35.0 else 0)
	if cur_overweight_tier > _overweight_tier:
		show_floating_text("[OVERWEIGHT]", Color(1.0, 0.3, 0.3) if cur_overweight_tier == 2 else Color(1.0, 0.8, 0.25))
	_overweight_tier = cur_overweight_tier
	
	if cur_overweight_tier >= 2:
		is_sprinting = false
	
	var target_speed = walk_speed
	var speed_mult = 1.0
	var stamina_drain_mult = 1.3 if cur_overweight_tier >= 1 else 1.0
	
	if cur_overweight_tier >= 2:
		speed_mult *= 0.65
	if is_channeling:
		speed_mult *= 0.45
	if is_fractured: speed_mult *= 0.6
	if equipment.has("backpack") and not equipment["backpack"].is_empty():
		speed_mult -= 0.1
		
	var w_data = weapon_handler.equipped_weapon_data if weapon_handler else {}
	if not w_data.is_empty() and w_data.has("computed_stats"):
		var w_weight = w_data["computed_stats"].get("weight", 3.0)
		speed_mult -= min(0.3, w_weight * 0.05)
	speed_mult = max(0.25, speed_mult)
		
	if is_crouching:
		target_speed = crouch_speed * speed_mult
		if survival_stats: survival_stats.regen_stamina(delta, 1.5)
	elif is_sprinting and not is_exhausted and input_vector.length() > 0:
		target_speed = sprint_speed * speed_mult
		if survival_stats: survival_stats.consume_stamina(15.0 * stamina_drain_mult * delta)
	else:
		target_speed = walk_speed * speed_mult
		if input_vector.length() == 0:
			if survival_stats: survival_stats.regen_stamina(delta, 2.0)
		else:
			if survival_stats: survival_stats.regen_stamina(delta, 0.5)
			
	if input_vector != Vector2.ZERO:
		velocity = velocity.move_toward(input_vector * target_speed, acceleration * delta)
		var step_prob: float = 0.09 if is_sprinting else (0.028 if is_crouching else 0.048)
		if randf() < step_prob:
			_play_surface_footstep()
	else:
		velocity = velocity.move_toward(Vector2.ZERO, friction * delta)
		
	if player_camera:
		player_camera.is_aiming_ads = Input.is_action_pressed("aim") and not is_sprinting
		if player_camera.is_aiming_ads:
			velocity *= 0.5
		
	move_and_slide()

func set_flashlight(enabled: bool) -> void:
	var l = _lighting()
	if l:
		l.set_flashlight(enabled)

func refresh_equipped_weapon(prefer_first_available: bool = true) -> void:
	var w = _weapons()
	if w:
		if prefer_first_available:
			var cur_dict = equipment.get(active_weapon_slot, {})
			if cur_dict.is_empty():
				for slot in WeaponHandler.WEAPON_SLOT_ORDER:
					var d = equipment.get(slot, {})
					if not d.is_empty():
						active_weapon_slot = slot
						break
		w.switch_weapon_slot(active_weapon_slot)

func switch_weapon_slot(slot_name: String) -> void:
	if is_channeling:
		cancel_channeling()
	var w = _weapons()
	if w:
		w.switch_weapon_slot(slot_name)

func cycle_weapon(direction: int) -> void:
	if is_channeling:
		cancel_channeling()
	var w = _weapons()
	if w:
		w.cycle_weapon(direction)

func get_available_ammo_count() -> int:
	var w = _weapons()
	return w.get_available_ammo_count() if w else 0

func _get_available_ammo_count() -> int:
	return get_available_ammo_count()

func get_compatible_ammo_types() -> Array:
	var w = _weapons()
	return w.get_compatible_ammo_types() if w else ["9mm"]

func _get_compatible_ammo_types() -> Array:
	return get_compatible_ammo_types()

func get_slot_display_name(slot_name: String) -> String:
	var w = _weapons()
	return w.get_slot_display_name(slot_name) if w else slot_name

func _get_slot_display_name(slot_name: String) -> String:
	return get_slot_display_name(slot_name)

func apply_backpack_grid_size() -> void:
	if not inventory_grid: return
	var bp = equipment.get("backpack", {})
	var new_w = 6
	var new_h = 3
	if not bp.is_empty():
		var id = bp.get("id", "")
		var d = ItemDatabase.get_item_data(id)
		var b_grid = d.get("backpack_grid", Vector2i(6, 5))
		new_w = b_grid.x
		new_h = b_grid.y
	var dropped_items: Array = []
	if inventory_grid.has_method("resize_grid"):
		dropped_items = inventory_grid.resize_grid(new_w, new_h)
	elif inventory_grid.has_method("resize"):
		inventory_grid.resize(new_w, new_h)
	if not dropped_items.is_empty() and is_inside_tree() and get_tree() and get_tree().current_scene:
		for it in dropped_items:
			if not (it is Dictionary) or it.is_empty():
				continue
			GroundItem.spawn_at_scene(self, global_position, String(it.get("id", "")), maxi(1, int(it.get("amount", 1))), InventoryGrid.sanitize_custom_data(it), 20.0)
		if EventBus and EventBus.has_signal("event_logged"):
			EventBus.event_logged.emit("[icon:box] 가방 축소로 넘친 아이템 %d종을 바닥에 내려놓았습니다." % dropped_items.size())

func apply_damage(amount: float, source: String = "unknown") -> void:
	_on_player_damaged(amount, source)

func take_damage(amount: float, source: String = "unknown") -> void:
	_on_player_damaged(amount, source)

var _is_dying: bool = false

func _on_player_damaged(amount: float, source: String) -> void:
	if _is_dying or hp <= 0.0:
		return
	if is_channeling:
		cancel_channeling()
	if survival_stats:
		survival_stats.take_damage(amount, source)
	if source != "status_effect":
		if SoundManager:
			SoundManager.play("hit_melee")
		if hp > 0.0 and player_visuals and player_visuals.has_method("trigger_hit_flash"):
			player_visuals.trigger_hit_flash()

func _on_death() -> void:
	if _is_dying:
		return
	_is_dying = true
	if is_instance_valid(active_vehicle) and active_vehicle.has_method("dismount"):
		active_vehicle.dismount()
	if is_channeling:
		cancel_channeling()
	velocity = Vector2.ZERO
	if player_visuals and player_visuals.has_method("show_death_visual"):
		player_visuals.show_death_visual()
	var ps = get_tree().current_scene.get_node_or_null("ParticleSystem") if (get_tree() and get_tree().current_scene) else null
	if ps:
		ps.emit("blood", global_position.x, global_position.y, 12)
	show_floating_text("KIA - 사망", Color(1.0, 0.22, 0.22), 1.6)
	if SoundManager:
		SoundManager.play("player_death")
	EventBus.event_logged.emit("[icon:death] 플레이어가 사망했습니다. (작전 실패)")
	var cur_items: Array = inventory_grid.items.duplicate(true) if inventory_grid else []
	var timer = get_tree().create_timer(1.5, true, false, true)
	timer.timeout.connect(func():
		get_tree().paused = false
		if GameManager:
			GameManager.is_paused = false
			if custom_death_handler.is_valid():
				custom_death_handler.call()
			else:
				GameManager.end_raid("kia", cur_items)
	)
