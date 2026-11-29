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
	"1. 주변 걸어보기",
	"2. 보급 상자 열기",
	"3. 사격과 재장전",
	"4. 응급 지혈·치료",
	"5. 차량·맨홀·지도",
	"6. 생환 탈출하기"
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

# 체크리스트 & 대형 코치 배너 & 월드 방향 가이드 UI
var guide_panel: PanelContainer = null
var guide_step_title: Label = null
var guide_desc_label: Label = null
var guide_sub_label: Label = null
var coach_banner: PanelContainer = null
var coach_badge_label: Label = null
var coach_title_label: Label = null
var coach_body_label: Label = null
var coach_keys_label: Label = null
var coach_progress_label: Label = null
var world_guide_overlay: Node2D = null
var _guide_pulse_time: float = 0.0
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

	# A. 상단 중앙 대형 코치 배너 (처음 하는 플레이어용 큼지막한 안내)
	coach_banner = PanelContainer.new()
	coach_banner.name = "TutorialCoachBanner"
	coach_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	coach_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	coach_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	coach_banner.grow_vertical = Control.GROW_DIRECTION_END
	coach_banner.offset_left = -320.0
	coach_banner.offset_top = 12.0
	coach_banner.offset_right = 320.0
	coach_banner.offset_bottom = 196.0
	var coach_sb := StyleBoxFlat.new()
	coach_sb.bg_color = Color(0.06, 0.09, 0.13, 0.94)
	coach_sb.set_border_width_all(2)
	coach_sb.border_color = Color(0.95, 0.80, 0.35, 0.92)
	coach_sb.set_corner_radius_all(8)
	coach_sb.content_margin_left = 18.0
	coach_sb.content_margin_top = 12.0
	coach_sb.content_margin_right = 18.0
	coach_sb.content_margin_bottom = 12.0
	coach_banner.add_theme_stylebox_override("panel", coach_sb)
	hud.add_child(coach_banner)

	var coach_vbox := VBoxContainer.new()
	coach_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	coach_vbox.add_theme_constant_override("separation", 7)
	coach_banner.add_child(coach_vbox)

	var hdr_row := HBoxContainer.new()
	hdr_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr_row.add_theme_constant_override("separation", 10)
	coach_vbox.add_child(hdr_row)

	coach_title_label = Label.new()
	coach_title_label.name = "CoachTitleLabel"
	coach_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	coach_title_label.add_theme_font_size_override("font_size", 21)
	coach_title_label.add_theme_color_override("font_color", Color(1.0, 0.91, 0.45))
	hdr_row.add_child(coach_title_label)

	coach_badge_label = Label.new()
	coach_badge_label.name = "CoachBadgeLabel"
	coach_badge_label.text = "안전 훈련장 (세이브 미반영)"
	coach_badge_label.add_theme_font_size_override("font_size", 13)
	coach_badge_label.add_theme_color_override("font_color", Color(0.55, 0.95, 0.72))
	hdr_row.add_child(coach_badge_label)

	coach_body_label = Label.new()
	coach_body_label.name = "CoachBodyLabel"
	coach_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	coach_body_label.add_theme_font_size_override("font_size", 16)
	coach_body_label.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	coach_vbox.add_child(coach_body_label)

	var keys_pill := PanelContainer.new()
	keys_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var keys_sb := StyleBoxFlat.new()
	keys_sb.bg_color = Color(0.11, 0.18, 0.24, 0.96)
	keys_sb.set_border_width_all(1)
	keys_sb.border_color = Color(0.38, 0.85, 0.92, 0.85)
	keys_sb.set_corner_radius_all(5)
	keys_sb.content_margin_left = 12.0
	keys_sb.content_margin_top = 6.0
	keys_sb.content_margin_right = 12.0
	keys_sb.content_margin_bottom = 6.0
	keys_pill.add_theme_stylebox_override("panel", keys_sb)
	coach_vbox.add_child(keys_pill)

	coach_keys_label = Label.new()
	coach_keys_label.name = "CoachKeysLabel"
	coach_keys_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	coach_keys_label.add_theme_font_size_override("font_size", 16)
	coach_keys_label.add_theme_color_override("font_color", Color(0.48, 0.98, 0.86))
	keys_pill.add_child(coach_keys_label)

	coach_progress_label = Label.new()
	coach_progress_label.name = "CoachProgressLabel"
	coach_progress_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	coach_progress_label.add_theme_font_size_override("font_size", 15)
	coach_progress_label.add_theme_color_override("font_color", Color(0.95, 0.92, 0.72))
	coach_vbox.add_child(coach_progress_label)

	# B. 우상단 전체 진행 순서 카드
	guide_panel = PanelContainer.new()
	guide_panel.name = "TutorialGuidePanel"
	guide_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	guide_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	guide_panel.grow_vertical = Control.GROW_DIRECTION_END
	guide_panel.offset_left = -268.0
	guide_panel.offset_top = 12.0
	guide_panel.offset_right = -14.0
	guide_panel.offset_bottom = 296.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.10, 0.13, 0.92)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.45, 0.72, 0.56, 0.9)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(12)
	guide_panel.add_theme_stylebox_override("panel", sb)
	hud.add_child(guide_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	guide_panel.add_child(vbox)

	guide_step_title = Label.new()
	guide_step_title.text = "훈련 순서 (6단계)"
	guide_step_title.add_theme_font_size_override("font_size", 16)
	guide_step_title.add_theme_color_override("font_color", Color(0.98, 0.88, 0.42))
	vbox.add_child(guide_step_title)

	guide_desc_label = coach_body_label
	guide_sub_label = coach_progress_label

	vbox.add_child(HSeparator.new())

	step_rows.clear()
	for i in range(STEP_COUNT):
		var row := Label.new()
		row.add_theme_font_size_override("font_size", 14)
		row.text = "[대기] %s" % STEP_TITLES[i]
		vbox.add_child(row)
		step_rows.append(row)

	vbox.add_child(HSeparator.new())

	skip_btn = Button.new()
	skip_btn.name = "SkipTutorialButton"
	skip_btn.text = "튜토리얼 나가기"
	skip_btn.custom_minimum_size = Vector2(0, 38)
	skip_btn.add_theme_font_size_override("font_size", 15)
	skip_btn.focus_mode = Control.FOCUS_NONE
	skip_btn.pressed.connect(_on_skip_pressed)
	if UiIconManager:
		UiIconManager.apply_button_icon(skip_btn, "door_exit", "", 16)
	vbox.add_child(skip_btn)

	# C. 인월드 방향 화살표 및 위치 안내 표지
	if not is_instance_valid(world_guide_overlay):
		world_guide_overlay = Node2D.new()
		world_guide_overlay.name = "TutorialWorldGuide"
		world_guide_overlay.z_index = 15
		world_guide_overlay.draw.connect(_on_world_guide_draw)
		add_child(world_guide_overlay)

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
	if idx > 0 and idx < STEP_COUNT:
		var celeb_msgs: Array[String] = [
			"",
			"[icon:ok] 잘했어요! 이제 위쪽 보급 상자 앞으로 가 볼까요?",
			"[icon:ok] 훌륭해요! 이번에는 오른쪽 사격 표적을 맞혀 보세요.",
			"[icon:ok] 멋져요! 아래 반짝이는 [5] 붕대와 [6] 구급상자로 치료해 보세요.",
			"[icon:ok] 거의 다 왔어요! 아래쪽 차량·맨홀이나 [M] 지도를 확인해 보세요.",
			"[icon:ok] 마지막 단계예요! 오른쪽 녹색 탈출구 원 안으로 들어가세요."
		]
		if idx < celeb_msgs.size() and celeb_msgs[idx] != "":
			_on_event_logged(celeb_msgs[idx])
	if SoundManager and idx > 0:
		SoundManager.play("menu_select")

func _refresh_guide_ui() -> void:
	if not guide_panel:
		return
	for i in range(STEP_COUNT):
		var row: Label = step_rows[i]
		if i < step_index:
			row.text = "[완료] %s" % STEP_TITLES[i]
			row.add_theme_color_override("font_color", Color(0.50, 0.95, 0.62))
		elif i == step_index:
			row.text = "[지금] %s" % STEP_TITLES[i]
			row.add_theme_color_override("font_color", Color(1.0, 0.92, 0.42))
		else:
			row.text = "[대기] %s" % STEP_TITLES[i]
			row.add_theme_color_override("font_color", Color(0.65, 0.70, 0.76))

	if step_index >= STEP_COUNT:
		if coach_title_label:
			coach_title_label.text = "축하해요! 모든 기초 훈련을 마쳤어요!"
		coach_body_label.text = "생존에 필요한 이동, 파밍, 사격, 치료, 탈출까지 모두 익혔어요."
		if coach_keys_label:
			coach_keys_label.text = "아래 완료 창에서 [메인 메뉴로 복귀]를 눌러 실전을 시작하세요!"
		coach_progress_label.text = "모든 단계 완료!"
		return

	if coach_title_label:
		coach_title_label.text = "%d / %d단계  -  %s" % [step_index + 1, STEP_COUNT, STEP_TITLES[step_index]]
	match step_index:
		0:
			coach_body_label.text = "처음 오셨네요! 먼저 [W][A][S][D] 키로 조금 걸어보고, [Shift]로 빠르게 뛰거나 [Ctrl]로 조용히 숙여 보세요.\n마우스를 움직이면 보고 싶은 방향을 자유롭게 바라볼 수 있어요."
			if coach_keys_label:
				coach_keys_label.text = "조작 키:  [W][A][S][D] 이동   |   [Shift] 달리기 또는 [Ctrl] 숙이기   |   [마우스] 시선"
			coach_progress_label.text = "걷기: %s   |   달리기/숙이기: %s" % [("[완료]" if _moved_done else "[진행 중]"), ("[완료]" if _stance_done else "[대기]")]
		1:
			coach_body_label.text = "화살표가 가리키는 오른쪽 위 [훈련 보급 상자] 앞으로 다가가 [E] 키로 열어 보세요!\n안의 아이템을 클릭해 내 가방으로 챙기거나 [Tab]의 좌상단 금색 안전 컨테이너를 확인해 보세요."
			if coach_keys_label:
				coach_keys_label.text = "조작 키:  화살표 따라 상자 앞 이동  ->  [E] 상자 열기  ->  아이템 옮기기 ([Tab] 가방)"
			coach_progress_label.text = "상자 열기[E]: %s   |   아이템 챙기기: %s" % [("[완료]" if _crate_opened else "[진행 중]"), ("[완료]" if _loot_or_secure_done else "[대기]")]
		2:
			coach_body_label.text = "오른쪽 사격 구역에 훈련 표적(적)이 나타났어요! 마우스로 표적을 겨냥해 [좌클릭]으로 쓰러뜨려 보세요.\n사격 후에는 [R] 키를 눌러 새 탄창으로 재장전하면 다음 단계로 넘어갑니다."
			if coach_keys_label:
				coach_keys_label.text = "조작 키:  [마우스] 겨냥 + [좌클릭] 사격   |   [R] 재장전"
			coach_progress_label.text = "표적 쓰러뜨리기: %s   |   [R] 재장전 마침: %s" % [("[완료]" if _enemy_kill_done else "[진행 중]"), ("[완료]" if _reload_done else "[대기]")]
		3:
			coach_body_label.text = "훈련 중 가벼운 출혈이 생겼어요! 화면 아래 반짝이는 [5] 붕대로 먼저 피를 멈춘 뒤,\n[6] 구급상자를 눌러 체력을 80 이상으로 회복해 보세요."
			if coach_keys_label:
				coach_keys_label.text = "조작 키:  [5] 붕대로 출혈 멈추기   ->   [6] 구급상자로 체력 회복"
			var bleed_ok: bool = player != null and not player.is_bleeding
			var cur_hp: float = player.hp if player != null else 0.0
			var hp_ok: bool = cur_hp >= 80.0
			coach_progress_label.text = "출혈 멈추기[5]: %s   |   체력 80 이상[6]: %s (현재 %.0f)" % [("[완료]" if bleed_ok else "[출혈 중!]"), ("[완료]" if hp_ok else "[치료 필요]"), cur_hp]
		4:
			coach_body_label.text = "남쪽 도로의 전술 차량[E], 맨홀 입구[E], 또는 전술 지도[M] 중 하나만 체험해 보세요!\n차량은 [E]로 타고 [WASD]로 운전하며, 맨홀과 [M] 지도는 실전 지하 하수구 탐험에 쓰여요."
			if coach_keys_label:
				coach_keys_label.text = "조작 키 (하나만 해도 완료):  차량 앞에서 [E]   |   맨홀 위에서 [E]   |   지도 [M]"
			coach_progress_label.text = "차량 탑승[E]: %s  |  맨홀 확인[E]: %s  |  전술 지도[M]: %s" % [
				("[완료]" if _vehicle_done else "[선택]"),
				("[완료]" if _manhole_done else "[선택]"),
				("[완료]" if _map_done else "[선택]")
			]
		5:
			coach_body_label.text = "이제 마지막 단계예요! 화살표가 가리키는 오른쪽 녹색 원 [생환 탈출구] 안으로 걸어 들어가세요.\n원 안에서 2.5초만 기다리면 무사히 탈출하며 튜토리얼이 끝납니다!"
			if coach_keys_label:
				coach_keys_label.text = "조작 키:  화살표 따라 오른쪽 녹색 원 진입  ->  2.5초 기다리기"
			coach_progress_label.text = "오른쪽 녹색 원 안으로 이동하세요."

func get_active_target_world_pos() -> Vector2:
	match step_index:
		0:
			return _spawn_world_pos
		1:
			return Vector2(CRATE_TILE) * 32.0 + Vector2(16.0, 16.0)
		2:
			for en in training_enemies:
				if is_instance_valid(en) and float(en.hp) > 0.0:
					return en.global_position
			return Vector2(22, 11) * 32.0 + Vector2(16.0, 16.0)
		3:
			return player.global_position if is_instance_valid(player) else _spawn_world_pos
		4:
			if is_instance_valid(tutorial_car):
				return tutorial_car.global_position
			return Vector2(MANHOLE_TILE) * 32.0 + Vector2(16.0, 16.0)
		5:
			return Vector2(EXTRACT_TILE) * 32.0 + Vector2(16.0, 16.0)
	return Vector2.ZERO

func _draw_world_pill_label(font: Font, pos: Vector2, text: String, border_col: Color, text_col: Color, font_size: int = 13) -> void:
	var sz: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var pad := Vector2(8.0, 4.0)
	var rect := Rect2(pos - Vector2((sz.x + pad.x * 2.0) * 0.5, sz.y + pad.y), sz + pad * 2.0)
	world_guide_overlay.draw_rect(rect, Color(0.05, 0.07, 0.10, 0.88), true)
	world_guide_overlay.draw_rect(rect, border_col, false, 1.5)
	world_guide_overlay.draw_string(font, Vector2(rect.position.x + pad.x, rect.position.y + sz.y + 1.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_col)

func _on_world_guide_draw() -> void:
	if not world_guide_overlay or not is_instance_valid(player):
		return
	var ui_font: Font = PixelAssetManager.get_pixel_font_regular() if PixelAssetManager else ThemeDB.fallback_font
	var crate_pos := Vector2(CRATE_TILE) * 32.0 + Vector2(16.0, 16.0)
	var mh_pos := Vector2(MANHOLE_TILE) * 32.0 + Vector2(16.0, 16.0)
	var car_pos := tutorial_car.global_position if is_instance_valid(tutorial_car) else (Vector2(CAR_SPAWN_TILE) * 32.0 + Vector2(16.0, 16.0))
	var ex_pos := Vector2(EXTRACT_TILE) * 32.0 + Vector2(16.0, 16.0)

	# 주요 시설 안내 푯말
	_draw_world_pill_label(ui_font, crate_pos + Vector2(0.0, -24.0), "보급 상자 [E]", Color(0.45, 0.72, 0.85, 0.8), Color(0.85, 0.95, 1.0), 12)
	_draw_world_pill_label(ui_font, car_pos + Vector2(0.0, -34.0), "훈련 차량 [E]", Color(0.85, 0.72, 0.35, 0.8), Color(1.0, 0.92, 0.65), 12)
	_draw_world_pill_label(ui_font, mh_pos + Vector2(0.0, -22.0), "맨홀 입구 [E]", Color(0.42, 0.85, 0.75, 0.8), Color(0.68, 0.96, 0.88), 12)
	_draw_world_pill_label(ui_font, ex_pos + Vector2(0.0, -72.0), "생환 탈출구", Color(0.35, 0.92, 0.50, 0.85), Color(0.65, 1.0, 0.75), 13)

	if _tutorial_completed or step_index >= STEP_COUNT or step_index in [0, 3]:
		return

	var target_pos: Vector2 = get_active_target_world_pos()
	if target_pos == Vector2.ZERO:
		return

	var pulse: float = 0.5 + 0.5 * sin(_guide_pulse_time * 5.0)
	var bob: float = sin(_guide_pulse_time * 5.0) * 6.0
	var ring_col := Color(1.0, 0.90, 0.30, 0.55 + 0.45 * pulse)
	var arrow_col := Color(0.35, 0.98, 0.78, 0.96)
	var target_r: float = 68.0 if step_index == 5 else 28.0
	world_guide_overlay.draw_arc(target_pos, target_r + pulse * 6.0, 0.0, TAU, 32, ring_col, 2.5)

	var tip := target_pos + Vector2(0.0, -target_r - 12.0 + bob)
	var down_tri := PackedVector2Array([tip, tip + Vector2(-9.0, -14.0), tip + Vector2(9.0, -14.0)])
	world_guide_overlay.draw_colored_polygon(down_tri, ring_col)

	var action_hint := ""
	match step_index:
		1: action_hint = "여기! [E] 키로 열기"
		2: action_hint = "표적! 조준 후 좌클릭"
		4: action_hint = "여기서 [E] 눌러 체험!"
		5: action_hint = "여기로 들어가기!"
	if action_hint != "":
		_draw_world_pill_label(ui_font, tip + Vector2(0.0, -18.0), action_hint, ring_col, Color(1.0, 0.96, 0.65), 14)

	var to_target: Vector2 = target_pos - player.global_position
	var dist_px: float = to_target.length()
	if dist_px > 84.0:
		var dir := to_target / dist_px
		var perp := Vector2(-dir.y, dir.x)
		var base_p := player.global_position + dir * 52.0
		var tri := PackedVector2Array([
			base_p + dir * 15.0,
			base_p - dir * 5.0 + perp * 9.0,
			base_p - dir * 5.0 - perp * 9.0
		])
		world_guide_overlay.draw_colored_polygon(tri, arrow_col)
		_draw_world_pill_label(ui_font, base_p + Vector2(0.0, -16.0), "%.0fm" % (dist_px / 32.0), arrow_col, Color(0.95, 1.0, 0.95), 12)

func _process(delta: float) -> void:
	if _tutorial_completed or not is_instance_valid(player):
		return

	_guide_pulse_time += delta
	if is_instance_valid(world_guide_overlay):
		world_guide_overlay.queue_redraw()

	# 4단계 응급 치료 시 [5] 붕대 / [6] 구급상자 퀵슬롯 강조
	if quickslot_hbox:
		var slot5 := quickslot_hbox.get_node_or_null("Slot5") as Control
		var slot6 := quickslot_hbox.get_node_or_null("Slot6") as Control
		var glow: float = 0.5 + 0.5 * sin(_guide_pulse_time * 6.0)
		if step_index == 3:
			if slot5:
				slot5.modulate = Color(1.25, 1.15, 0.55 + 0.35 * glow, 1.0) if player.is_bleeding else Color.WHITE
			if slot6:
				slot6.modulate = Color(0.65 + 0.35 * glow, 1.25, 0.75, 1.0) if player.hp < 80.0 else Color.WHITE
		else:
			if slot5: slot5.modulate = Color.WHITE
			if slot6: slot6.modulate = Color.WHITE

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
	panel.custom_minimum_size = Vector2(520.0, 290.0)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "축하합니다! 기초 생존 훈련 완료!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.45, 0.96, 0.58))
	vbox.add_child(title)

	var desc := Label.new()
	desc.text = "이동, 보급 상자와 2x2 안전 컨테이너, 사격/재장전, 응급 지혈·치료,\n차량·맨홀·지도 확인, 그리고 생환 탈출까지 모두 멋지게 해내셨어요!\n이제 [메인 메뉴로 복귀]해 본격적인 생존 레이드를 시작해 보세요."
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.add_theme_font_size_override("font_size", 16)
	vbox.add_child(desc)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 14)
	vbox.add_child(hbox)

	var retry_btn := Button.new()
	retry_btn.text = "다시 훈련하기"
	retry_btn.custom_minimum_size = Vector2(160, 44)
	retry_btn.add_theme_font_size_override("font_size", 16)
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
	menu_btn.custom_minimum_size = Vector2(180, 44)
	menu_btn.add_theme_font_size_override("font_size", 16)
	menu_btn.theme_type_variation = &"PrimaryButton"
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
