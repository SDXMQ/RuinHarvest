# res://scenes/tutorial/tutorial_raid.gd
extends Node2D

## 메인 메뉴 전용 인터랙티브 6단계 실전 입문 튜토리얼 (세이브/실전 월드 완전 격리)

@onready var floor_layer: TileMapLayer = $TileMapLayer
@onready var deco_layer: TileMapLayer = $DecoShadowLayer
@onready var object_layer: TileMapLayer = $ObjectsLayer
@onready var entities_layer: Node2D = $Entities
@onready var pause_menu: Control = $UI/PauseMenu
@onready var resume_btn: Button = $UI/PauseMenu/CenterPanel/VBoxContainer/ResumeBtn
@onready var exit_btn: Button = $UI/PauseMenu/CenterPanel/VBoxContainer/ExitBtn
@onready var interact_prompt: Label = $UI/HUD/InteractPrompt
@onready var hp_bar: ProgressBar = $UI/HUD/VitalsPanel/VBox/HPBar
@onready var stamina_bar: ProgressBar = $UI/HUD/VitalsPanel/VBox/StaminaBar
@onready var hunger_bar: ProgressBar = $UI/HUD/VitalsPanel/VBox/HBox/HungerBar
@onready var thirst_bar: ProgressBar = $UI/HUD/VitalsPanel/VBox/HBox/ThirstBar
@onready var status_label: Label = $UI/HUD/Panel/VBox/StatusLabel
@onready var raid_timer_label: Label = $UI/HUD/RaidTimerPanel/RaidTimerLabel
@onready var building_title_label: Label = $UI/HUD/BuildingTitle
@onready var event_log_vbox: VBoxContainer = $UI/HUD/EventLog

const PlayerScene = preload("res://scenes/entities/player/player.tscn")
const EnemyScene = preload("res://scenes/entities/enemies/enemy.tscn")
const ExtractionZoneScene = preload("res://scenes/world/extraction_zone.tscn")
const DrivableCarScript = preload("res://scenes/world/objects/drivable_car.gd")
const InventoryWindowScene = preload("res://scenes/ui/inventory_window.tscn")
const MapWindowScene = preload("res://scenes/ui/map_window.tscn")
const SettingsWindowScene = preload("res://scenes/ui/settings_window.tscn")

const MAP_W: int = 36
const MAP_H: int = 24
const STEP_COUNT: int = 6
const PLAYER_SPAWN_TILE: Vector2i = Vector2i(4, 12)
const CRATE_TILE: Vector2i = Vector2i(7, 9)
const MANHOLE_TILE: Vector2i = Vector2i(12, 16)
const CAR_SPAWN_TILE: Vector2i = Vector2i(13, 19)
const EXTRACT_TILE: Vector2i = Vector2i(31, 12)

const STEP_TITLES: Array[String] = [
	"1. 기초 기동 (WASD / Shift / Ctrl)",
	"2. 보급 상자 & 안전 컨테이너",
	"3. 사격 전투 & 전술 재장전 (R)",
	"4. 출혈 지혈 & 응급 치료 (5 / 6)",
	"5. 차량 / 맨홀 / 전술 지도 (M)",
	"6. 생환 탈출구 진입 (2.5초)"
]

var raid_time_remaining: float = 99999.0

var player: CharacterBody2D = null
var tutorial_car: CharacterBody2D = null
var extraction_zone: Area2D = null
var training_enemies: Array[Node] = []
var container_inventories: Dictionary = {}
var container_titles: Dictionary = {}
var _initial_crate_count: int = 0

var current_inventory_window: Control = null
var current_map_window: Control = null
var current_settings_window: Control = null

var status_badges_container: VBoxContainer = null
var badge_bleed: PanelContainer = null
var badge_fracture: PanelContainer = null
var badge_biohazard: PanelContainer = null
var channeling_bar: ProgressBar = null
var channeling_label: Label = null
var quickslot_bar: PanelContainer = null
var quickslot_hbox: HBoxContainer = null
var weapon_panel: Panel = null
var weapon_icon: TextureRect = null
var weapon_name_label: Label = null
var ammo_label: Label = null
var weapon_durability_bar: ProgressBar = null
var crosshair_overlay: Control = null
var crosshair_spread: float = 12.0
var hit_arc_overlay: Control = null
var hit_arcs: Array = []

# 튜토리얼 단계 및 완료 체크
var step_index: int = 0
var _tutorial_completed: bool = false
var _moved_done: bool = false
var _stance_done: bool = false
var _crate_opened: bool = false
var _loot_or_secure_done: bool = false
var _enemy_kill_done: bool = false
var _reload_done: bool = false
var _was_reloading: bool = false
var _vehicle_done: bool = false
var _manhole_done: bool = false
var _map_done: bool = false
var _spawn_world_pos: Vector2 = Vector2.ZERO

# 체크리스트 & 완료 UI
var guide_panel: PanelContainer = null
var guide_step_title: Label = null
var guide_desc_label: Label = null
var guide_sub_label: Label = null
var step_rows: Array[Label] = []
var skip_btn: Button = null
var completion_overlay: Control = null

# 실전 세이브/상태 격리 스냅샷
var _snapshot_taken: bool = false
var _context_restored: bool = false
var _saved_world_data: Dictionary = {}
var _saved_save_slot: String = ""
var _saved_state: int = 0
var _saved_raid_duration: float = 30.0
var _saved_sandbox_override: Variant = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if entities_layer:
		entities_layer.process_mode = Node.PROCESS_MODE_PAUSABLE
	if pause_menu:
		pause_menu.process_mode = Node.PROCESS_MODE_ALWAYS
		pause_menu.visible = false
	if get_tree():
		get_tree().paused = false

	_snapshot_and_isolate_context()

	if resume_btn:
		resume_btn.pressed.connect(_on_resume_pressed)
	if exit_btn:
		exit_btn.pressed.connect(_on_exit_pressed)
	RaidSceneHelper.ensure_pause_settings_button(pause_menu, exit_btn, _open_settings_window, 175.0)

	if EventBus.has_signal("event_logged"):
		EventBus.event_logged.connect(_on_event_logged)

	_build_training_compound()
	_setup_hud_elements()
	_setup_guide_panel()
	_spawn_player()
	_spawn_interactables()
	_enter_step(0)

	if SoundManager:
		SoundManager.play("day_start")
	_on_event_logged("[icon:book] 실전 입문 튜토리얼 시작! 실전 세이브에는 영향이 없습니다.")

func _exit_tree() -> void:
	_restore_saved_context()

func _snapshot_and_isolate_context() -> void:
	if not GameManager or _snapshot_taken:
		return
	_snapshot_taken = true
	_context_restored = false
	_saved_world_data = GameManager.current_world_data.duplicate(true) if GameManager.current_world_data is Dictionary else {}
	_saved_save_slot = String(GameManager.current_save_slot)
	_saved_state = int(GameManager.current_state)
	_saved_raid_duration = float(GameManager.raid_duration_minutes)

	GameManager.current_save_slot = ""
	GameManager.current_state = GameManager.GameState.IN_GAME
	GameManager.is_paused = false
	GameManager.raid_duration_minutes = 99999.0
	var equip: Dictionary = GameManager.create_starter_equipment()
	var appear: Dictionary = GameManager.create_default_appearance()
	GameManager.current_world_data = {
		"meta": {"mode": "tutorial", "isolated": true},
		"player": {
			"name": "훈련병",
			"rubles": 0,
			"equipment": equip,
			"inventory": [],
			"appearance": appear
		}
	}

func _restore_saved_context() -> void:
	if not GameManager or not _snapshot_taken or _context_restored:
		return
	_context_restored = true
	GameManager.current_world_data = _saved_world_data.duplicate(true)
	GameManager.current_save_slot = _saved_save_slot
	GameManager.current_state = _saved_state as GameManager.GameState
	GameManager.raid_duration_minutes = _saved_raid_duration
	GameManager.is_paused = false
	if get_tree():
		get_tree().paused = false

func _build_training_compound() -> void:
	var ts: TileSet = TileManager.get_tileset() if TileManager else null
	if ts:
		floor_layer.tile_set = ts
		if deco_layer:
			deco_layer.tile_set = ts
		object_layer.tile_set = ts

	var wall_mask_fn := func(wx: int, wy: int) -> bool:
		if wx == 0 or wx == MAP_W - 1 or wy == 0 or wy == MAP_H - 1:
			return true
		if wx == 16 and (wy <= 6 or wy >= 16):
			return true
		return false

	for y in range(MAP_H):
		for x in range(MAP_W):
			var tp := Vector2i(x, y)
			var ft: Vector2i = TileManager.TILE_CONCRETE
			if y >= 18 and y <= 20 and x >= 5 and x <= 28:
				ft = TileManager.TILE_ROAD
			elif x >= 27 and y <= 15:
				ft = TileManager.TILE_GRASS
			floor_layer.set_cell(tp, 0, ft)

			if wall_mask_fn.call(x, y):
				var mask: int = 0
				if wy_is_wall(wall_mask_fn, x, y - 1): mask |= 1
				if wy_is_wall(wall_mask_fn, x + 1, y): mask |= 2
				if wy_is_wall(wall_mask_fn, x, y + 1): mask |= 4
				if wy_is_wall(wall_mask_fn, x - 1, y): mask |= 8
				object_layer.set_cell(tp, 0, TileManager.get_wall_tile_for_mask(mask))

	# 사격장 전술 엄폐물
	for cy in [8, 13]:
		object_layer.set_cell(Vector2i(19, cy), 0, TileManager.OBJ_CRATE)

func wy_is_wall(fn: Callable, x: int, y: int) -> bool:
	if x < 0 or x >= MAP_W or y < 0 or y >= MAP_H:
		return true
	return bool(fn.call(x, y))

func _setup_hud_elements() -> void:
	var hud: Control = get_node_or_null("UI/HUD") as Control
	if not hud:
		return
	var vbox = get_node_or_null("UI/HUD/Panel/VBox")
	if vbox:
		status_badges_container = vbox.get_node_or_null("StatusBadgesContainer") as VBoxContainer
		if status_badges_container:
			badge_bleed = status_badges_container.get_node_or_null("BleedBadge")
			badge_fracture = status_badges_container.get_node_or_null("FractureBadge")
			badge_biohazard = status_badges_container.get_node_or_null("BiohazardBadge")
			HudTacticalHelper.style_status_badges([badge_bleed, badge_fracture, badge_biohazard])

	channeling_bar = ProgressBar.new()
	channeling_bar.name = "ChannelingBar"
	channeling_bar.visible = false
	channeling_bar.set_anchors_preset(Control.PRESET_CENTER)
	channeling_bar.offset_left = -150.0
	channeling_bar.offset_top = 75.0
	channeling_bar.offset_right = 150.0
	channeling_bar.offset_bottom = 100.0
	channeling_bar.max_value = 1.0
	channeling_bar.show_percentage = false
	channeling_label = Label.new()
	channeling_label.name = "Label"
	channeling_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	channeling_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	channeling_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	channeling_label.add_theme_font_size_override("font_size", 13)
	channeling_label.add_theme_color_override("font_color", Color(1, 0.95, 0.75))
	channeling_bar.add_child(channeling_label)
	hud.add_child(channeling_bar)

	weapon_panel = Panel.new()
	weapon_panel.name = "WeaponPanel"
	weapon_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	weapon_panel.offset_left = 20.0
	weapon_panel.offset_top = -100.0
	weapon_panel.offset_right = 310.0
	weapon_panel.offset_bottom = -20.0
	var wp_hbox := HBoxContainer.new()
	wp_hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	wp_hbox.offset_left = 10.0
	wp_hbox.offset_top = 8.0
	wp_hbox.offset_right = -10.0
	wp_hbox.offset_bottom = -8.0
	wp_hbox.add_theme_constant_override("separation", 12)
	weapon_panel.add_child(wp_hbox)
	weapon_icon = TextureRect.new()
	weapon_icon.custom_minimum_size = Vector2(48, 48)
	weapon_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	weapon_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	wp_hbox.add_child(weapon_icon)
	var wp_vbox := VBoxContainer.new()
	wp_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wp_vbox.add_theme_constant_override("separation", 3)
	wp_hbox.add_child(wp_vbox)
	weapon_name_label = Label.new()
	weapon_name_label.clip_text = true
	weapon_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	weapon_name_label.add_theme_font_size_override("font_size", 14)
	weapon_name_label.add_theme_color_override("font_color", Color(1, 0.9, 0.4))
	wp_vbox.add_child(weapon_name_label)
	ammo_label = Label.new()
	ammo_label.add_theme_font_size_override("font_size", 15)
	ammo_label.add_theme_color_override("font_color", Color(0.4, 1, 0.6))
	wp_vbox.add_child(ammo_label)
	weapon_durability_bar = ProgressBar.new()
	weapon_durability_bar.custom_minimum_size = Vector2(0, 6)
	weapon_durability_bar.show_percentage = false
	wp_vbox.add_child(weapon_durability_bar)
	hud.add_child(weapon_panel)

	quickslot_bar = PanelContainer.new()
	quickslot_bar.name = "QuickslotBar"
	quickslot_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	quickslot_bar.offset_left = -290.0
	quickslot_bar.offset_top = -128.0
	quickslot_bar.offset_right = 290.0
	quickslot_bar.offset_bottom = -72.0
	quickslot_hbox = HBoxContainer.new()
	quickslot_hbox.name = "HBox"
	quickslot_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	quickslot_hbox.add_theme_constant_override("separation", 4)
	quickslot_bar.add_child(quickslot_hbox)
	for s_name in ["Slot1", "Slot2", "Slot3", "Slot4", "Slot5", "Slot6", "Slot7", "Slot8", "SlotN"]:
		var b := Button.new()
		b.name = s_name
		b.custom_minimum_size = Vector2(52, 52)
		b.focus_mode = Control.FOCUS_NONE
		quickslot_hbox.add_child(b)
	hud.add_child(quickslot_bar)

	hit_arc_overlay = Control.new()
	hit_arc_overlay.name = "HitArcOverlay"
	hit_arc_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	hit_arc_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hit_arc_overlay.draw.connect(_on_hit_arc_draw)
	hud.add_child(hit_arc_overlay)

	crosshair_overlay = Control.new()
	crosshair_overlay.name = "CrosshairOverlay"
	crosshair_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	crosshair_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair_overlay.draw.connect(_on_crosshair_draw)
	hud.add_child(crosshair_overlay)

func _setup_guide_panel() -> void:
	var hud: Control = get_node_or_null("UI/HUD") as Control
	if not hud:
		return
	guide_panel = PanelContainer.new()
	guide_panel.name = "TutorialGuidePanel"
	guide_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	guide_panel.offset_left = -346.0
	guide_panel.offset_top = 14.0
	guide_panel.offset_right = -14.0
	guide_panel.offset_bottom = 350.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.10, 0.13, 0.92)
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(0.45, 0.72, 0.56, 0.9)
	sb.set_content_margin_all(12)
	guide_panel.add_theme_stylebox_override("panel", sb)
	hud.add_child(guide_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	guide_panel.add_child(vbox)

	guide_step_title = Label.new()
	guide_step_title.add_theme_font_size_override("font_size", 15)
	guide_step_title.add_theme_color_override("font_color", Color(0.98, 0.88, 0.42))
	vbox.add_child(guide_step_title)

	guide_desc_label = Label.new()
	guide_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide_desc_label.add_theme_font_size_override("font_size", 12)
	guide_desc_label.add_theme_color_override("font_color", Color(0.90, 0.93, 0.96))
	vbox.add_child(guide_desc_label)

	guide_sub_label = Label.new()
	guide_sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide_sub_label.add_theme_font_size_override("font_size", 11)
	guide_sub_label.add_theme_color_override("font_color", Color(0.55, 0.88, 0.95))
	vbox.add_child(guide_sub_label)

	vbox.add_child(HSeparator.new())

	step_rows.clear()
	for i in range(STEP_COUNT):
		var row := Label.new()
		row.add_theme_font_size_override("font_size", 11)
		row.text = "[  ] %s" % STEP_TITLES[i]
		vbox.add_child(row)
		step_rows.append(row)

	vbox.add_child(HSeparator.new())

	skip_btn = Button.new()
	skip_btn.name = "SkipTutorialButton"
	skip_btn.text = "튜토리얼 건너뛰기"
	skip_btn.custom_minimum_size = Vector2(0, 32)
	skip_btn.focus_mode = Control.FOCUS_NONE
	skip_btn.pressed.connect(_on_skip_pressed)
	if UiIconManager:
		UiIconManager.apply_button_icon(skip_btn, "door_exit", "", 15)
	vbox.add_child(skip_btn)

func _spawn_player() -> void:
	player = PlayerScene.instantiate()
	_spawn_world_pos = Vector2(PLAYER_SPAWN_TILE) * 32.0 + Vector2(16.0, 16.0)
	player.position = _spawn_world_pos
	entities_layer.add_child(player)

	RaidSceneHelper.restore_player_from_world_data(player, false)
	RaidSceneHelper.connect_player_raid_signals(self, player)

	# 튜토리얼 기초 물자 보급 (실제 세이브 미반영)
	if player.inventory_grid:
		player.inventory_grid.auto_add_item("5.56mm", 60)
		player.inventory_grid.auto_add_item("붕대", 2)
		player.inventory_grid.auto_add_item("구급상자", 2)
	if player.weapon_handler and not player.weapon_handler.equipped_weapon_data.is_empty():
		var cur_mag: int = int(player.weapon_handler.equipped_weapon_data.get("current_magazine_ammo", 15))
		player.weapon_handler.equipped_weapon_data["current_magazine_ammo"] = mini(cur_mag, 20)

	_setup_quickslot_bar()
	_on_player_stats_changed()

func _spawn_interactables() -> void:
	# Step 1 보급 상자
	object_layer.set_cell(CRATE_TILE, 0, TileManager.OBJ_CRATE)
	container_titles[CRATE_TILE] = "훈련 보급 상자"
	var inv := Inventory.new()
	inv.max_slots = 8
	add_child(inv)
	inv.add_item("암호화된 SSD", 1)
	inv.add_item("붕대", 2)
	inv.add_item("구급상자", 1)
	inv.add_item("5.56mm", 30)
	_initial_crate_count = inv.items.size()
	container_inventories[CRATE_TILE] = inv

	# Step 4 훈련용 맨홀 (지하 1:2 하수구 시스템 설명용)
	if deco_layer:
		deco_layer.set_cell(MANHOLE_TILE, 0, TileManager.DECO_MANHOLE)

	# Step 4 전술 차량
	tutorial_car = DrivableCarScript.new()
	tutorial_car.name = "TutorialCar"
	tutorial_car.position = Vector2(CAR_SPAWN_TILE) * 32.0 + Vector2(16.0, 16.0)
	tutorial_car.skip_default_trunk_loot = true
	tutorial_car.fuel = 100.0
	entities_layer.add_child(tutorial_car)

	# Step 5 생환 탈출구 (custom_extract_only = true 로 실전 end_raid 차단)
	extraction_zone = ExtractionZoneScene.instantiate()
	extraction_zone.name = "TutorialExtractionZone"
	extraction_zone.position = Vector2(EXTRACT_TILE) * 32.0 + Vector2(16.0, 16.0)
	extraction_zone.zone_name = "훈련 생환 탈출구"
	extraction_zone.extraction_type = 0
	extraction_zone.extract_time = 2.5
	extraction_zone.custom_extract_only = true
	extraction_zone.extract_progress.connect(_on_tutorial_extract_progress)
	extraction_zone.custom_extracted.connect(_on_tutorial_extracted)
	add_child(extraction_zone)

func _spawn_training_enemies() -> void:
	for en in training_enemies:
		if is_instance_valid(en):
			en.queue_free()
	training_enemies.clear()

	for et in [Vector2i(22, 9), Vector2i(23, 14)]:
		var en := EnemyScene.instantiate()
		en.position = Vector2(et) * 32.0 + Vector2(16.0, 16.0)
		en.hp = 35.0
		en.max_hp = 35.0
		en.damage = 3.0
		entities_layer.add_child(en)
		training_enemies.append(en)

func _enter_step(idx: int) -> void:
	step_index = clampi(idx, 0, STEP_COUNT)
	if step_index >= STEP_COUNT:
		_complete_tutorial()
		return

	if step_index == 2:
		var alive_cnt: int = 0
		for en in training_enemies:
			if is_instance_valid(en) and float(en.hp) > 0.0:
				alive_cnt += 1
		if alive_cnt == 0:
			_spawn_training_enemies()
		if player and player.weapon_handler and not player.weapon_handler.equipped_weapon_data.is_empty():
			var cur_m: int = int(player.weapon_handler.equipped_weapon_data.get("current_magazine_ammo", 20))
			var cap_m: int = int(player.weapon_handler.equipped_weapon_data.get("computed_stats", {}).get("magazine_size", 30))
			if cur_m >= cap_m:
				player.weapon_handler.equipped_weapon_data["current_magazine_ammo"] = max(1, cap_m - 10)
			_on_player_stats_changed()
	elif step_index == 3 and player:
		player.hp = minf(player.hp, 65.0)
		player.is_bleeding = true
		if player.inventory_grid:
			if not player.inventory_grid.has_item("붕대", 1):
				player.inventory_grid.auto_add_item("붕대", 1)
			if not player.inventory_grid.has_item("구급상자", 1):
				player.inventory_grid.auto_add_item("구급상자", 1)
		_update_quickslot_bar()
		player.stats_changed.emit()

	_refresh_guide_ui()
	if SoundManager and idx > 0:
		SoundManager.play("menu_select")

func _refresh_guide_ui() -> void:
	if not guide_panel:
		return
	for i in range(STEP_COUNT):
		var row: Label = step_rows[i]
		if i < step_index:
			row.text = "[OK] %s" % STEP_TITLES[i]
			row.add_theme_color_override("font_color", Color(0.50, 0.92, 0.58))
		elif i == step_index:
			row.text = "[>>] %s" % STEP_TITLES[i]
			row.add_theme_color_override("font_color", Color(1.0, 0.90, 0.42))
		else:
			row.text = "[  ] %s" % STEP_TITLES[i]
			row.add_theme_color_override("font_color", Color(0.62, 0.66, 0.72))

	if step_index >= STEP_COUNT:
		guide_step_title.text = "훈련 완료!"
		guide_desc_label.text = "모든 생존 기초 훈련을 마쳤습니다."
		guide_sub_label.text = ""
		return

	guide_step_title.text = STEP_TITLES[step_index]
	match step_index:
		0:
			guide_desc_label.text = "WASD로 이동하고 Shift(질주) 또는 Ctrl(은신)을 사용하세요. 마우스로 시야를 돌릴 수 있습니다."
			guide_sub_label.text = "이동: %s | 질주/은신: %s" % [("완료" if _moved_done else "대기"), ("완료" if _stance_done else "대기")]
		1:
			guide_desc_label.text = "근처 훈련 보급 상자(7,9)에서 [E]로 파밍하고, [Tab] 인벤토리의 좌상단 2x2 금색 안전 컨테이너를 확인하세요."
			guide_sub_label.text = "상자 확인: %s | 회수/보관: %s" % [("완료" if _crate_opened else "대기"), ("완료" if _loot_or_secure_done else "대기")]
		2:
			guide_desc_label.text = "우측 사격장의 훈련 표적(스캐브)을 좌클릭으로 처치하고 [R] 키로 재장전하세요."
			guide_sub_label.text = "표적 처치: %s | 재장전[R]: %s" % [("완료" if _enemy_kill_done else "대기"), ("완료" if _reload_done else "대기")]
		3:
			guide_desc_label.text = "경미한 출혈이 발생했습니다! 하단 퀵슬롯 [5] 붕대로 지혈하고 [6] 구급상자로 체력 80 이상을 회복하세요."
			var bleed_ok: bool = player != null and not player.is_bleeding
			var hp_ok: bool = player != null and player.hp >= 80.0
			guide_sub_label.text = "지혈[5]: %s | 체력80+[6]: %s" % [("완료" if bleed_ok else "출혈 중"), ("완료" if hp_ok else "치료 필요")]
		4:
			guide_desc_label.text = "남쪽 도로의 전술 차량[E], 훈련용 맨홀[E], 또는 전술 지도[M] 중 하나 이상을 체험하세요."
			guide_sub_label.text = "차량: %s | 맨홀: %s | 지도[M]: %s" % [
				("완료" if _vehicle_done else "대기"),
				("완료" if _manhole_done else "대기"),
				("완료" if _map_done else "대기")
			]
		5:
			guide_desc_label.text = "동쪽 녹색 생환 탈출구(31,12) 안으로 들어가 2.5초 동안 대기하여 훈련을 마치세요."
			guide_sub_label.text = "탈출 구역 방향으로 이동하세요."

func _process(delta: float) -> void:
	if _tutorial_completed or not is_instance_valid(player):
		return

	# 튜토리얼 안전망: 사망 방지
	if player.hp < 25.0:
		player.hp = 25.0
		player.stats_changed.emit()

	player.ui_input_blocked = _has_open_modal_window()
	crosshair_spread = RaidSceneHelper.update_tactical_frame(
		player, delta, crosshair_overlay, crosshair_spread, hit_arcs, hit_arc_overlay,
		badge_bleed, badge_fracture, badge_biohazard
	)
	_evaluate_step_progress()

func _evaluate_step_progress() -> void:
	match step_index:
		0:
			if player.global_position.distance_to(_spawn_world_pos) >= 64.0:
				_moved_done = true
			if player.is_sprinting or player.is_crouching:
				_stance_done = true
			_refresh_guide_ui()
			if _moved_done and _stance_done:
				_enter_step(1)
		1:
			var crate_inv: Inventory = container_inventories.get(CRATE_TILE) as Inventory
			if crate_inv and crate_inv.items.size() < _initial_crate_count:
				_loot_or_secure_done = true
			if player.inventory_grid:
				for it in player.inventory_grid.items:
					if it is Dictionary and player.inventory_grid.is_item_in_secure_zone(it):
						_loot_or_secure_done = true
						break
			_refresh_guide_ui()
			if _crate_opened and _loot_or_secure_done:
				_enter_step(2)
		2:
			for en in training_enemies:
				if not is_instance_valid(en) or float(en.hp) <= 0.0:
					_enemy_kill_done = true
					break
			var wh = player.weapon_handler if "weapon_handler" in player else null
			if wh:
				var now_rel := bool(wh.get("is_reloading"))
				if _was_reloading and not now_rel:
					_reload_done = true
				_was_reloading = now_rel
			_refresh_guide_ui()
			if _enemy_kill_done and _reload_done:
				_enter_step(3)
		3:
			_refresh_guide_ui()
			if not player.is_bleeding and player.hp >= 80.0:
				_enter_step(4)
		4:
			if player.active_vehicle != null:
				_vehicle_done = true
			_refresh_guide_ui()
			if _vehicle_done or _manhole_done or _map_done:
				_enter_step(5)

func get_step_index() -> int:
	return step_index

func get_step_count() -> int:
	return STEP_COUNT

func is_tutorial_completed() -> bool:
	return _tutorial_completed

func advance_step_for_test() -> void:
	if step_index < STEP_COUNT:
		_enter_step(step_index + 1)

func complete_all_steps_for_test() -> void:
	_complete_tutorial()

func _on_tutorial_extract_progress(cur: float, max_t: float) -> void:
	if step_index == 5 and guide_sub_label:
		guide_sub_label.text = "탈출 카운트다운: %.1f / %.1f초" % [cur, max_t]

func _on_tutorial_extracted() -> void:
	if _tutorial_completed:
		return
	_complete_tutorial()

func _complete_tutorial() -> void:
	if _tutorial_completed:
		return
	_tutorial_completed = true
	step_index = STEP_COUNT
	_refresh_guide_ui()
	if GameSettings:
		GameSettings.tutorial_completed = true
		GameSettings.save_settings()
	if SoundManager:
		SoundManager.play("day_start")
	if is_instance_valid(player):
		player.ui_input_blocked = true
	_show_completion_overlay()

func _show_completion_overlay() -> void:
	var ui := get_node_or_null("UI") as CanvasLayer
	if not ui or is_instance_valid(completion_overlay):
		return
	completion_overlay = Control.new()
	completion_overlay.name = "TutorialCompletionOverlay"
	completion_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	completion_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	ui.add_child(completion_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.color = Color(0.02, 0.03, 0.05, 0.72)
	completion_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.name = "CenterContainer"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	completion_overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(420.0, 240.0)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "기초 실전 훈련 완료!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.45, 0.96, 0.58))
	vbox.add_child(title)

	var desc := Label.new()
	desc.text = "기동, 2x2 안전 컨테이너 파밍, 사격/재장전, 응급 지혈, 차량/맨홀 및 생환 탈출까지 모두 익혔습니다.\n메인 메뉴에서 [새 게임]을 시작해 본격적인 폐허 생존에 도전하세요!"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.add_theme_font_size_override("font_size", 13)
	vbox.add_child(desc)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 12)
	vbox.add_child(hbox)

	var retry_btn := Button.new()
	retry_btn.text = "다시 훈련하기"
	retry_btn.custom_minimum_size = Vector2(140, 38)
	retry_btn.pressed.connect(func():
		_restore_saved_context()
		if TransitionManager:
			TransitionManager.change_scene("res://scenes/tutorial/tutorial_raid.tscn", "fade", 0.3)
		elif get_tree():
			get_tree().change_scene_to_file("res://scenes/tutorial/tutorial_raid.tscn")
	)
	hbox.add_child(retry_btn)

	var menu_btn := Button.new()
	menu_btn.text = "메인 메뉴로 복귀"
	menu_btn.custom_minimum_size = Vector2(150, 38)
	menu_btn.pressed.connect(_exit_to_main_menu)
	hbox.add_child(menu_btn)

func _on_skip_pressed() -> void:
	if SoundManager:
		SoundManager.play("menu_select")
	_exit_to_main_menu()

func _exit_to_main_menu() -> void:
	_restore_saved_context()
	if TransitionManager:
		TransitionManager.change_scene("res://scenes/main_menu/main_menu.tscn", "fade", 0.35)
	elif get_tree():
		get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")

func _has_open_modal_window() -> bool:
	return (
		(pause_menu != null and pause_menu.visible)
		or is_instance_valid(current_inventory_window)
		or is_instance_valid(current_map_window)
		or is_instance_valid(current_settings_window)
		or is_instance_valid(completion_overlay)
	)

func _input(event: InputEvent) -> void:
	if _has_open_modal_window() or not is_instance_valid(player):
		return
	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit:
		return
	if event.is_action_pressed("inventory") or (event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode == KEY_TAB or event.keycode == KEY_TAB)):
		_open_inventory_window()
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if _has_open_modal_window():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE:
			_toggle_pause()
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("pause"):
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("map") or (event is InputEventKey and event.pressed and event.physical_keycode == KEY_M):
		_open_map_window()
		get_viewport().set_input_as_handled()

func _open_inventory_window(target_inv: Inventory = null, title: String = "") -> void:
	if is_instance_valid(current_inventory_window) or not is_instance_valid(player):
		return
	current_inventory_window = InventoryWindowScene.instantiate()
	$UI.add_child(current_inventory_window)
	current_inventory_window.setup(player, player.inventory_grid, player.equipment, target_inv, title)
	player.ui_input_blocked = _has_open_modal_window()
	current_inventory_window.window_closed.connect(func():
		current_inventory_window = null
		if is_instance_valid(player):
			player.ui_input_blocked = _has_open_modal_window()
		_on_player_stats_changed()
	)

func _open_map_window() -> void:
	if is_instance_valid(current_map_window) or not is_instance_valid(player):
		return
	_map_done = true
	current_map_window = MapWindowScene.instantiate()
	$UI.add_child(current_map_window)
	var ex_pts: Array = [{"pos": Vector2(EXTRACT_TILE) * 32.0 + Vector2(16, 16), "type": 0, "name": "훈련 생환 탈출구"}]
	var manholes: Array = [Vector2(MANHOLE_TILE) * 32.0 + Vector2(16, 16)]
	current_map_window.setup(player.global_position, player.rotation, ex_pts, "urban", null, [], [], {}, player, null)
	current_map_window.set_manhole_points(manholes)
	player.ui_input_blocked = _has_open_modal_window()
	current_map_window.window_closed.connect(func():
		current_map_window = null
		if is_instance_valid(player):
			player.ui_input_blocked = _has_open_modal_window()
	)

func _open_settings_window() -> void:
	if is_instance_valid(current_settings_window):
		return
	if SoundManager: SoundManager.play("menu_select")
	current_settings_window = SettingsWindowScene.instantiate()
	$UI.add_child(current_settings_window)
	current_settings_window.window_closed.connect(func():
		current_settings_window = null
	)

func _on_player_stats_changed() -> void:
	HudTacticalHelper.update_player_hud(
		player, hp_bar, stamina_bar, hunger_bar, thirst_bar, status_label,
		badge_bleed, badge_fracture, badge_biohazard, weapon_panel, weapon_icon,
		weapon_name_label, ammo_label, weapon_durability_bar, false
	)

func _setup_quickslot_bar() -> void:
	if not quickslot_hbox or not is_instance_valid(player):
		return
	RaidSceneHelper.bind_quickslot_buttons(self, quickslot_hbox)
	_update_quickslot_bar()

func _on_quickslot_1_pressed() -> void: RaidSceneHelper.switch_quickslot_weapon(player, "primary1", _update_quickslot_bar)
func _on_quickslot_2_pressed() -> void: RaidSceneHelper.switch_quickslot_weapon(player, "primary2", _update_quickslot_bar)
func _on_quickslot_3_pressed() -> void: RaidSceneHelper.switch_quickslot_weapon(player, "sidearm", _update_quickslot_bar)
func _on_quickslot_4_pressed() -> void: RaidSceneHelper.switch_quickslot_weapon(player, "throwable", _update_quickslot_bar)
func _on_quickslot_5_pressed() -> void:
	if player and player.has_method("_use_quickslot_item"): player._use_quickslot_item("bleed")
func _on_quickslot_6_pressed() -> void:
	if player and player.has_method("_use_quickslot_item"): player._use_quickslot_item("heal")
func _on_quickslot_7_pressed() -> void:
	if player and player.has_method("_use_quickslot_item"): player._use_quickslot_item("food")
func _on_quickslot_8_pressed() -> void:
	if player and player.has_method("_use_quickslot_item"): player._use_quickslot_item("water")
func _on_quickslot_N_pressed() -> void:
	if player and player.player_lighting and player.player_lighting.has_method("toggle_nvg"):
		player.player_lighting.toggle_nvg()
		_update_quickslot_bar()

func _update_quickslot_bar() -> void:
	RaidSceneHelper.refresh_quickslot_bar(self, quickslot_hbox, player)

func _on_player_channel_started(duration: float, item_name: String) -> void:
	RaidSceneHelper.on_channel_started(channeling_bar, channeling_label, duration, item_name)

func _on_player_channel_progress(current: float, total: float) -> void:
	RaidSceneHelper.on_channel_progress(player, channeling_bar, channeling_label, quickslot_hbox, current, total)

func _on_player_channel_finished() -> void:
	RaidSceneHelper.on_channel_finished(channeling_bar, quickslot_hbox, _update_quickslot_bar)

func _on_crosshair_draw() -> void:
	if not crosshair_overlay or not is_instance_valid(player) or get_tree().paused or _has_open_modal_window():
		return
	var m_pos := crosshair_overlay.get_local_mouse_position()
	var is_ads: bool = player.player_camera.is_aiming_ads if player.player_camera else false
	var wh = player.weapon_handler if "weapon_handler" in player else null
	var is_jammed: bool = bool(wh.get("is_jammed")) if wh else false
	HudTacticalHelper.draw_pixel_crosshair(crosshair_overlay, m_pos, crosshair_spread, is_ads, is_jammed)

func _on_player_hit_direction(attacker_pos: Vector2) -> void:
	RaidSceneHelper.append_hit_arc(player, attacker_pos, hit_arcs, hit_arc_overlay)

func _on_hit_arc_draw() -> void:
	HudTacticalHelper.draw_hit_arcs(hit_arc_overlay, hit_arcs)

func _on_interact_prompt(can_interact: bool, text: String) -> void:
	RaidSceneHelper.update_interact_prompt(interact_prompt, current_inventory_window == null, can_interact, text)

func _on_object_interacted(_world_pos: Vector2, tile_pos: Vector2i, type: Vector2i) -> void:
	if current_inventory_window != null:
		return
	if type == TileManager.INTERACT_MANHOLE:
		_manhole_done = true
		if SoundManager: SoundManager.play("manhole_open")
		_on_event_logged("[icon:map] 맨홀 확인! 실전에서는 1.2초 대기 후 1:2 지하 하수구로 내려가며 사다리로 지상 원위치 복귀가 가능합니다.")
		_evaluate_step_progress()
		return
	if type == TileManager.OBJ_CRATE and container_inventories.has(tile_pos):
		_crate_opened = true
		var inv: Inventory = container_inventories[tile_pos] as Inventory
		if SoundManager: SoundManager.play("crate_open")
		_open_inventory_window(inv, String(container_titles.get(tile_pos, "훈련 보급 상자")))

func _on_event_logged(msg: String) -> void:
	HudTacticalHelper.spawn_event_toast(self, event_log_vbox, msg)

func _on_player_died_ui() -> void:
	# 튜토리얼에서는 사망 대신 즉시 체력 복구
	if is_instance_valid(player):
		player.hp = player.max_hp
		player.stats_changed.emit()

func _toggle_pause() -> void:
	var next_pause := not get_tree().paused
	get_tree().paused = next_pause
	if pause_menu:
		pause_menu.visible = next_pause
	if GameManager:
		GameManager.is_paused = next_pause

func _on_resume_pressed() -> void:
	if SoundManager: SoundManager.play("menu_select")
	_toggle_pause()

func _on_exit_pressed() -> void:
	if SoundManager: SoundManager.play("menu_select")
	_exit_to_main_menu()

func get_backpack_items() -> Array:
	return RaidSceneHelper.get_backpack_items(player)

func _can_instant_extract() -> bool:
	return false
