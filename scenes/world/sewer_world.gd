# res://scenes/world/sewer_world.gd
extends Node2D

## 1:2 축소 비율 연속 지하 하수구 네트워크 씬 (실시간 청크 스트리밍, 지상 맨홀 좌표 연동 사다리, 전술 지도 2x 환산)

@onready var floor_layer: TileMapLayer = $TileMapLayer
@onready var water_fx_layer: TileMapLayer = get_node_or_null("WaterFxLayer")
@onready var object_layer: TileMapLayer = $ObjectsLayer
@onready var emergency_lights_node: Node2D = get_node_or_null("EmergencyLights")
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

const SewerGenScript = preload("res://scenes/world/sewer_generator.gd")
const WaterFoliageShader = preload("res://graphics/shaders/water_foliage.gdshader")
const PlayerScene = preload("res://scenes/entities/player/player.tscn")
const EnemyScene = preload("res://scenes/entities/enemies/enemy.tscn")
const InventoryWindowScene = preload("res://scenes/ui/inventory_window.tscn")
const CraftingWindowScene = preload("res://scenes/ui/crafting_window.tscn")
const MapWindowScene = preload("res://scenes/ui/map_window.tscn")
const PostProcessLayerScene = preload("res://graphics/post_process_layer.tscn")
const SettingsWindowScene = preload("res://scenes/ui/settings_window.tscn")

const CHUNK_RADIUS: int = 2

var sewer_gen = null
var loaded_chunks: Dictionary = {} # Vector2i -> Dictionary
var chunk_lights: Dictionary = {} # Vector2i -> Array[PointLight2D]
var ladder_tiles: Dictionary = {} # Vector2i -> Dictionary (ladder info)
var container_inventories: Dictionary = {} # Vector2i -> Inventory
var container_titles: Dictionary = {} # Vector2i -> String

var player: CharacterBody2D = null
var particle_system: Node2D = null
var ladder_overlay: Node2D = null
var _water_mat: ShaderMaterial = null

var current_inventory_window: Control = null
var current_crafting_window: Control = null
var current_map_window: Control = null
var current_modding_window: Control = null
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

var raid_time_remaining: float = 300.0
var _lights_enabled: bool = true
var _last_chunk: Vector2i = Vector2i(999999, 999999)
var _entry_sewer_tile: Vector2i = Vector2i.ZERO
var _entry_surface_tile: Vector2i = Vector2i(1, 1)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if entities_layer:
		entities_layer.process_mode = Node.PROCESS_MODE_PAUSABLE
	if pause_menu:
		pause_menu.process_mode = Node.PROCESS_MODE_ALWAYS
		pause_menu.visible = false

	resume_btn.pressed.connect(_on_resume_pressed)
	exit_btn.pressed.connect(_on_exit_pressed)
	RaidSceneHelper.ensure_pause_settings_button(pause_menu, exit_btn, _open_settings_window, 175.0)

	var pp = PostProcessLayerScene.instantiate()
	add_child(pp)

	var ps_script = load("res://systems/particle_system.gd")
	particle_system = Node2D.new()
	particle_system.name = "ParticleSystem"
	particle_system.process_mode = Node.PROCESS_MODE_PAUSABLE
	particle_system.set_script(ps_script)
	add_child(particle_system)

	if EventBus.has_signal("event_logged"):
		EventBus.event_logged.connect(_on_event_logged)

	_ensure_tactical_hud_widgets()

	var ts := TileManager.get_tileset()
	floor_layer.tile_set = ts
	object_layer.tile_set = ts
	if water_fx_layer:
		water_fx_layer.tile_set = ts
		_water_mat = ShaderMaterial.new()
		_water_mat.shader = WaterFoliageShader
		_water_mat.set_shader_parameter("effect_mode", 0)
		_water_mat.set_shader_parameter("rain_intensity", 0.0)
		water_fx_layer.material = _water_mat

	var world_seed: int = 1
	if GameManager and GameManager.current_world_data is Dictionary:
		world_seed = int(GameManager.current_world_data.get("world_seed", 1))
		if GameManager.current_world_data.has("raid_time_remaining"):
			raid_time_remaining = float(GameManager.current_world_data["raid_time_remaining"])
		var s_info: Variant = GameManager.current_world_data.get("current_sewer", {})
		if s_info is Dictionary:
			if s_info.has("world_seed"):
				world_seed = int(s_info["world_seed"])
			if s_info.get("entry_sewer_tile") is Vector2i:
				_entry_sewer_tile = s_info["entry_sewer_tile"]
			if s_info.get("entry_surface_tile") is Vector2i:
				_entry_surface_tile = s_info["entry_surface_tile"]

	sewer_gen = SewerGenScript.new(world_seed)

	if building_title_label:
		if UiIconManager:
			UiIconManager.set_label_icon(building_title_label, "bunker", "지하 하수구 네트워크 (지상 1:2 연동)", 18, 6, true)
		else:
			building_title_label.text = "지하 하수구 네트워크 (지상 1:2 연동)"

	ladder_overlay = Node2D.new()
	ladder_overlay.name = "LadderOverlay"
	ladder_overlay.z_index = 2
	ladder_overlay.draw.connect(_on_ladder_overlay_draw)
	add_child(ladder_overlay)

	player = PlayerScene.instantiate()
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.position = Vector2(_entry_sewer_tile) * 32.0 + Vector2(16.0, 16.0)
	entities_layer.add_child(player)

	RaidSceneHelper.restore_player_from_world_data(player, false)
	RaidSceneHelper.connect_player_raid_signals(self, player)
	if EventBus.has_signal("player_died") and not EventBus.player_died.is_connected(_on_player_died_ui):
		EventBus.player_died.connect(_on_player_died_ui)
	_setup_quickslot_bar()
	_on_player_stats_changed()

	_update_sewer_chunks(true)

	crosshair_overlay = Control.new()
	crosshair_overlay.name = "DynamicCrosshair"
	crosshair_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	crosshair_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair_overlay.draw.connect(_on_crosshair_draw)
	$UI/HUD.add_child(crosshair_overlay)

	hit_arc_overlay = Control.new()
	hit_arc_overlay.name = "HitArcOverlay"
	hit_arc_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	hit_arc_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hit_arc_overlay.draw.connect(_on_hit_arc_draw)
	$UI/HUD.add_child(hit_arc_overlay)

	if EventBus.has_signal("player_hit_direction"):
		EventBus.player_hit_direction.connect(_on_player_hit_direction)

	_on_event_logged("[icon:bunker] 1:2 지하 하수구 진입: 사다리마다 실제 대응 지상 맨홀과 연결되어 있습니다. ([M] 지도로 위치 확인)")

func _ensure_tactical_hud_widgets() -> void:
	HudTacticalHelper.style_hud_bars(hp_bar, stamina_bar, hunger_bar, thirst_bar)
	HudTacticalHelper.style_vitals_and_status_containers(get_node_or_null("UI/HUD/Panel"), get_node_or_null("UI/HUD/VitalsPanel"))
	var hud = $UI/HUD
	var vbox = get_node_or_null("UI/HUD/Panel/VBox")
	if vbox:
		status_badges_container = vbox.get_node_or_null("StatusBadgesContainer") as VBoxContainer
		if status_badges_container:
			badge_bleed = status_badges_container.get_node_or_null("BleedBadge")
			badge_fracture = status_badges_container.get_node_or_null("FractureBadge")
			badge_biohazard = status_badges_container.get_node_or_null("BiohazardBadge")
			HudTacticalHelper.style_status_badges([badge_bleed, badge_fracture, badge_biohazard])

	channeling_bar = hud.get_node_or_null("ChannelingBar")
	if not channeling_bar:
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
	else:
		channeling_label = channeling_bar.get_node_or_null("Label")

	weapon_panel = hud.get_node_or_null("WeaponPanel")
	if not weapon_panel:
		weapon_panel = Panel.new()
		weapon_panel.name = "WeaponPanel"
		weapon_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		weapon_panel.offset_left = 20.0
		weapon_panel.offset_top = -100.0
		weapon_panel.offset_right = 310.0
		weapon_panel.offset_bottom = -20.0
		var wp_hbox = HBoxContainer.new()
		wp_hbox.name = "HBox"
		wp_hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
		wp_hbox.offset_left = 10.0
		wp_hbox.offset_top = 8.0
		wp_hbox.offset_right = -10.0
		wp_hbox.offset_bottom = -8.0
		wp_hbox.add_theme_constant_override("separation", 12)
		weapon_panel.add_child(wp_hbox)
		weapon_icon = TextureRect.new()
		weapon_icon.name = "WeaponIcon"
		weapon_icon.custom_minimum_size = Vector2(48, 48)
		weapon_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		weapon_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		wp_hbox.add_child(weapon_icon)
		var wp_vbox = VBoxContainer.new()
		wp_vbox.name = "VBox"
		wp_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wp_vbox.add_theme_constant_override("separation", 3)
		wp_hbox.add_child(wp_vbox)
		weapon_name_label = Label.new()
		weapon_name_label.name = "WeaponNameLabel"
		weapon_name_label.clip_text = true
		weapon_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		weapon_name_label.add_theme_font_size_override("font_size", 14)
		weapon_name_label.add_theme_color_override("font_color", Color(1, 0.9, 0.4))
		wp_vbox.add_child(weapon_name_label)
		ammo_label = Label.new()
		ammo_label.name = "AmmoLabel"
		ammo_label.add_theme_font_size_override("font_size", 15)
		ammo_label.add_theme_color_override("font_color", Color(0.4, 1, 0.6))
		wp_vbox.add_child(ammo_label)
		weapon_durability_bar = ProgressBar.new()
		weapon_durability_bar.name = "DurabilityBar"
		weapon_durability_bar.custom_minimum_size = Vector2(0, 6)
		weapon_durability_bar.show_percentage = false
		wp_vbox.add_child(weapon_durability_bar)
		hud.add_child(weapon_panel)

	quickslot_bar = hud.get_node_or_null("QuickslotBar")
	if not quickslot_bar:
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
			var b = Button.new()
			b.name = s_name
			b.custom_minimum_size = Vector2(52, 52)
			b.focus_mode = Control.FOCUS_NONE
			quickslot_hbox.add_child(b)
		hud.add_child(quickslot_bar)
	else:
		quickslot_hbox = quickslot_bar.get_node_or_null("HBox")

func _get_saved_loot_map() -> Dictionary:
	if not GameManager or not (GameManager.current_world_data is Dictionary):
		return {}
	if not GameManager.current_world_data.has("raid_sewer_loot") or not (GameManager.current_world_data["raid_sewer_loot"] is Dictionary):
		GameManager.current_world_data["raid_sewer_loot"] = {}
	return GameManager.current_world_data["raid_sewer_loot"]

func _get_cleared_chunks_map() -> Dictionary:
	if not GameManager or not (GameManager.current_world_data is Dictionary):
		return {}
	if not GameManager.current_world_data.has("raid_sewer_cleared_chunks") or not (GameManager.current_world_data["raid_sewer_cleared_chunks"] is Dictionary):
		GameManager.current_world_data["raid_sewer_cleared_chunks"] = {}
	return GameManager.current_world_data["raid_sewer_cleared_chunks"]

func _update_sewer_chunks(force: bool = false) -> void:
	if not player or not sewer_gen:
		return
	var p_tile := Vector2i(int(floor(player.global_position.x / 32.0)), int(floor(player.global_position.y / 32.0)))
	var cpos := Vector2i(int(floor(float(p_tile.x) / float(SewerGenScript.CHUNK_SIZE))), int(floor(float(p_tile.y) / float(SewerGenScript.CHUNK_SIZE))))
	if not force and cpos == _last_chunk:
		return
	_last_chunk = cpos

	var needed: Dictionary = {}
	for dy in range(-CHUNK_RADIUS, CHUNK_RADIUS + 1):
		for dx in range(-CHUNK_RADIUS, CHUNK_RADIUS + 1):
			needed[Vector2i(cpos.x + dx, cpos.y + dy)] = true

	var to_unload: Array[Vector2i] = []
	for k in loaded_chunks.keys():
		if not needed.has(k):
			to_unload.append(k)
	for uc in to_unload:
		_unload_sewer_chunk(uc)

	for nc in needed.keys():
		if not loaded_chunks.has(nc):
			_load_sewer_chunk(nc)

	if ladder_overlay:
		ladder_overlay.queue_redraw()

func _load_sewer_chunk(chunk_pos: Vector2i) -> void:
	var cdata: Dictionary = sewer_gen.generate_chunk(chunk_pos)
	loaded_chunks[chunk_pos] = cdata
	var start_ux: int = chunk_pos.x * SewerGenScript.CHUNK_SIZE
	var start_uy: int = chunk_pos.y * SewerGenScript.CHUNK_SIZE
	var tiles_arr: Array = cdata["tiles"]
	var objs_arr: Array = cdata["objects"]

	for ly in range(SewerGenScript.CHUNK_SIZE):
		for lx in range(SewerGenScript.CHUNK_SIZE):
			var idx: int = ly * SewerGenScript.CHUNK_SIZE + lx
			var tp := Vector2i(start_ux + lx, start_uy + ly)
			var ft: Vector2i = tiles_arr[idx]
			if ft != Vector2i(-1, -1):
				floor_layer.set_cell(tp, 0, ft)
				if ft == TileManager.TILE_WATER and water_fx_layer:
					water_fx_layer.set_cell(tp, 0, TileManager.TILE_WATER)
			var ot: Vector2i = objs_arr[idx]
			if ot != Vector2i(-1, -1):
				object_layer.set_cell(tp, 0, ot)

	var lights_arr: Array = []
	var grad: GradientTexture2D = PixelAssetManager.get_radial_light_texture() if PixelAssetManager else null
	for l_info in cdata.get("ladders", []):
		var lt: Vector2i = l_info["tile"]
		ladder_tiles[lt] = l_info
		if emergency_lights_node and grad:
			var pl := PointLight2D.new()
			pl.position = Vector2(lt) * 32.0 + Vector2(16.0, 16.0)
			pl.texture = grad
			pl.texture_scale = 3.6
			pl.color = Color(0.32, 0.90, 0.78)
			pl.energy = 1.35 if _lights_enabled else 0.0
			pl.height = 64.0
			pl.shadow_enabled = true
			pl.shadow_filter = Light2D.SHADOW_FILTER_NONE
			emergency_lights_node.add_child(pl)
			lights_arr.append(pl)
	chunk_lights[chunk_pos] = lights_arr

	var saved_loot: Dictionary = _get_saved_loot_map()
	for c_info in cdata.get("containers", []):
		var ct: Vector2i = c_info["tile"]
		var c_key: String = "%d,%d" % [ct.x, ct.y]
		container_titles[ct] = String(c_info.get("title", "밀수품 상자"))
		var inv := Inventory.new()
		inv.max_slots = 8
		add_child(inv)
		if saved_loot.has(c_key) and saved_loot[c_key] is Array:
			inv.load_items(saved_loot[c_key])
		else:
			for it in c_info.get("loot", []):
				var it_id := String(it.get("id", ""))
				var w_custom: Dictionary = WeaponPartsDatabase.create_loot_weapon(it_id, 0.08) if WeaponPartsDatabase.is_modifiable_weapon({"id": it_id}) else {}
				inv.add_item(it_id, int(it.get("amount", 1)), w_custom)
		container_inventories[ct] = inv

	var cleared_map: Dictionary = _get_cleared_chunks_map()
	var chunk_key: String = "%d,%d" % [chunk_pos.x, chunk_pos.y]
	if not cleared_map.has(chunk_key):
		cleared_map[chunk_key] = true
		for e_info in cdata.get("enemies", []):
			var et: Vector2i = e_info["tile"]
			if (Vector2(et) - Vector2(_entry_sewer_tile)).length() < 8.0:
				continue
			var en := EnemyScene.instantiate()
			en.position = Vector2(et) * 32.0 + Vector2(16.0, 16.0)
			en.enemy_type = int(e_info.get("type", 0))
			entities_layer.add_child(en)

func _unload_sewer_chunk(chunk_pos: Vector2i) -> void:
	if not loaded_chunks.has(chunk_pos):
		return
	var saved_loot: Dictionary = _get_saved_loot_map()
	var start_ux: int = chunk_pos.x * SewerGenScript.CHUNK_SIZE
	var start_uy: int = chunk_pos.y * SewerGenScript.CHUNK_SIZE
	for ly in range(SewerGenScript.CHUNK_SIZE):
		for lx in range(SewerGenScript.CHUNK_SIZE):
			var tp := Vector2i(start_ux + lx, start_uy + ly)
			floor_layer.erase_cell(tp)
			if water_fx_layer:
				water_fx_layer.erase_cell(tp)
			object_layer.erase_cell(tp)
			ladder_tiles.erase(tp)
			if container_inventories.has(tp):
				var inv: Inventory = container_inventories[tp] as Inventory
				if is_instance_valid(inv):
					saved_loot["%d,%d" % [tp.x, tp.y]] = inv.items.duplicate(true)
					inv.queue_free()
				container_inventories.erase(tp)
	for pl in chunk_lights.get(chunk_pos, []):
		if is_instance_valid(pl):
			pl.queue_free()
	chunk_lights.erase(chunk_pos)
	loaded_chunks.erase(chunk_pos)

func _on_ladder_overlay_draw() -> void:
	if not ladder_overlay:
		return
	var ui_font: Font = PixelAssetManager.get_pixel_font_regular() if PixelAssetManager else ThemeDB.fallback_font
	for lt in ladder_tiles.keys():
		var info: Dictionary = ladder_tiles[lt]
		var st: Vector2i = info.get("surface_tile", Vector2i.ZERO)
		var base := Vector2(lt) * 32.0
		ladder_overlay.draw_rect(Rect2(base + Vector2(3, 3), Vector2(26, 26)), Color(0.28, 0.92, 0.72, 0.92), false, 1.5)
		for ry in [8.0, 14.0, 20.0, 26.0]:
			ladder_overlay.draw_line(base + Vector2(9, ry), base + Vector2(23, ry), Color(0.95, 0.85, 0.42, 0.95), 2.0)
		ladder_overlay.draw_string(ui_font, base + Vector2(-8, -4), "상승 (%d,%d)" % [st.x, st.y], HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.55, 0.98, 0.85))

func _process(delta: float) -> void:
	if not get_tree().paused:
		_update_sewer_chunks(false)

	if player:
		player.ui_input_blocked = _has_open_modal_window()
		crosshair_spread = RaidSceneHelper.update_tactical_frame(
			player, delta, crosshair_overlay, crosshair_spread, hit_arcs, hit_arc_overlay,
			badge_bleed, badge_fracture, badge_biohazard
		)

	var is_unlimited_time: bool = raid_time_remaining >= 90000.0 * 60.0 or (GameManager and GameManager.raid_duration_minutes >= 90000.0)
	if is_unlimited_time:
		if raid_timer_label:
			raid_timer_label.text = "탈출 시간: 무제한"
	elif not get_tree().paused and raid_time_remaining > 0.0:
		raid_time_remaining -= delta
		var minutes = int(raid_time_remaining / 60.0)
		var seconds = int(raid_time_remaining) % 60
		if raid_timer_label:
			raid_timer_label.text = "탈출 시간: %02d:%02d" % [minutes, seconds]
			if raid_time_remaining < 60.0:
				raid_timer_label.add_theme_color_override("font_color", Color.RED)
		if raid_time_remaining <= 0.0:
			EventBus.event_logged.emit("탈출 시간 초과. 작전 실패.")
			if GameManager:
				if player and not player.equipment.is_empty():
					if not GameManager.current_world_data.has("player"):
						GameManager.current_world_data["player"] = {}
					GameManager.current_world_data["player"]["equipment"] = player.equipment.duplicate(true)
				GameManager.end_raid("mia", get_backpack_items())

func _has_open_modal_window() -> bool:
	return (
		is_instance_valid(current_inventory_window)
		or is_instance_valid(current_crafting_window)
		or is_instance_valid(current_map_window)
		or is_instance_valid(current_modding_window)
		or is_instance_valid(current_settings_window)
	)

func _input(event: InputEvent) -> void:
	if _has_open_modal_window() or (pause_menu and pause_menu.visible):
		return
	var focus_owner := get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit:
		return
	var is_inv_key: bool = event.is_action_pressed("inventory") or (event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode == KEY_TAB or event.keycode == KEY_TAB))
	if is_inv_key:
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
	if event.is_action_pressed("inventory") or (event is InputEventKey and event.physical_keycode == KEY_TAB and event.pressed):
		_open_inventory_window()
		get_viewport().set_input_as_handled()
	if event.is_action_pressed("crafting") or (event is InputEventKey and event.physical_keycode == KEY_C and event.pressed):
		_open_crafting_window()
		get_viewport().set_input_as_handled()
	if event is InputEventKey and event.physical_keycode == KEY_B and event.pressed:
		_open_weapon_modding_window()
		get_viewport().set_input_as_handled()
	if event.is_action_pressed("map") or (event is InputEventKey and event.physical_keycode == KEY_M and event.pressed):
		_open_map_window()
		get_viewport().set_input_as_handled()

func _open_map_window() -> void:
	if is_instance_valid(current_map_window) or not player:
		return
	current_map_window = MapWindowScene.instantiate()
	$UI.add_child(current_map_window)
	var surface_pos: Vector2 = player.global_position * float(sewer_gen.world_gen.SEWER_SCALE)
	var s_tx: int = int(floor(surface_pos.x / 32.0))
	var s_ty: int = int(floor(surface_pos.y / 32.0))
	var biome: String = sewer_gen.world_gen.get_biome(s_tx, s_ty)
	var ex_pts: Array = GameManager.current_world_data.get("raid_extraction_points", []) if (GameManager and GameManager.current_world_data is Dictionary) else []
	var manholes: Array = sewer_gen.world_gen.get_manholes_in_surface_radius(surface_pos, 4096.0)
	current_map_window.setup(surface_pos, player.rotation, ex_pts, biome, null, [], [], {}, player, null)
	current_map_window.set_underground_mode(true, manholes, player, float(sewer_gen.world_gen.SEWER_SCALE))
	player.ui_input_blocked = _has_open_modal_window()
	current_map_window.window_closed.connect(func():
		current_map_window = null
		if is_instance_valid(player):
			player.ui_input_blocked = _has_open_modal_window()
	)

func _open_inventory_window(target_inv: Inventory = null, title: String = "") -> void:
	if is_instance_valid(current_inventory_window):
		return
	current_inventory_window = InventoryWindowScene.instantiate()
	$UI.add_child(current_inventory_window)
	current_inventory_window.setup(player, player.inventory_grid, player.equipment, target_inv, title)
	if is_instance_valid(player):
		player.ui_input_blocked = _has_open_modal_window()
	current_inventory_window.window_closed.connect(func():
		current_inventory_window = null
		if is_instance_valid(player):
			player.ui_input_blocked = _has_open_modal_window()
		_on_player_stats_changed()
	)

func _open_crafting_window() -> void:
	get_tree().paused = true
	current_crafting_window = CraftingWindowScene.instantiate()
	$UI.add_child(current_crafting_window)
	current_crafting_window.setup(player.inventory_grid if player else null)
	current_crafting_window.window_closed.connect(func():
		current_crafting_window = null
		_on_player_stats_changed()
	)

func _open_weapon_modding_window() -> void:
	if current_modding_window != null:
		return
	var modding_script = load("res://scenes/ui/weapon_modding_window.gd")
	if modding_script:
		get_tree().paused = true
		var win = modding_script.new()
		current_modding_window = win
		$UI.add_child(win)
		var cur_w = player.equipped_weapon_data if player else {}
		var slot_key: String = player.active_weapon_slot if (player and "active_weapon_slot" in player) else ""
		win.setup(player.inventory_grid if player else null, null, cur_w, slot_key)
		win.window_closed.connect(func():
			current_modding_window = null
			_on_player_stats_changed()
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
	if not quickslot_hbox or not player:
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
		if SoundManager: SoundManager.play("menu_select")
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
	if not crosshair_overlay or not player or get_tree().paused or _has_open_modal_window():
		return
	var m_pos = crosshair_overlay.get_local_mouse_position()
	var is_ads = player.player_camera.is_aiming_ads if player.player_camera else false
	var w_handler = player.weapon_handler if player and "weapon_handler" in player else null
	var is_jammed = bool(w_handler.get("is_jammed")) if w_handler else false
	HudTacticalHelper.draw_pixel_crosshair(crosshair_overlay, m_pos, crosshair_spread, is_ads, is_jammed)

func _on_player_hit_direction(attacker_pos: Vector2) -> void:
	RaidSceneHelper.append_hit_arc(player, attacker_pos, hit_arcs, hit_arc_overlay)

func _on_hit_arc_draw() -> void:
	HudTacticalHelper.draw_hit_arcs(hit_arc_overlay, hit_arcs)

func _on_interact_prompt(can_interact: bool, text: String) -> void:
	var final_text := text
	if interact_prompt and current_inventory_window == null and player and object_layer:
		var check_pos = player.global_position + Vector2.RIGHT.rotated(player.rotation) * 32.0
		var t_pos = object_layer.local_to_map(check_pos)
		if ladder_tiles.has(t_pos):
			var s_tile: Vector2i = ladder_tiles[t_pos].get("surface_tile", _entry_surface_tile)
			final_text = "[icon:door_exit] [E] 사다리 타고 지상 복귀 (지상 타일 %d, %d)" % [s_tile.x, s_tile.y]
	RaidSceneHelper.update_interact_prompt(interact_prompt, current_inventory_window == null, can_interact, final_text)

func _on_object_interacted(world_pos: Vector2, tile_pos: Vector2i, type: Vector2i) -> void:
	if current_inventory_window != null:
		return
	if ladder_tiles.has(tile_pos):
		var s_tile: Vector2i = ladder_tiles[tile_pos].get("surface_tile", _entry_surface_tile)
		ascend_to_surface(s_tile)
		return
	if type == TileManager.OBJ_LIGHT_SWITCH:
		_lights_enabled = not _lights_enabled
		for cp in chunk_lights.keys():
			for pl in chunk_lights[cp]:
				if is_instance_valid(pl):
					pl.energy = 1.35 if _lights_enabled else 0.0
		if SoundManager: SoundManager.play("menu_select")
		_on_event_logged("[icon:tip] 하수구 비상등 전원: %s" % ("ON" if _lights_enabled else "OFF"))
		return
	if container_inventories.has(tile_pos):
		var inv: Inventory = container_inventories[tile_pos]
		var title := String(container_titles.get(tile_pos, "밀수품 상자"))
		if SoundManager: SoundManager.play("crate_open")
		_open_inventory_window(inv, title)

func ascend_to_surface(surface_tile: Vector2i) -> void:
	if SoundManager:
		SoundManager.play("manhole_open")
	var saved_loot: Dictionary = _get_saved_loot_map()
	for tp in container_inventories.keys():
		var inv: Inventory = container_inventories[tp] as Inventory
		if is_instance_valid(inv):
			saved_loot["%d,%d" % [tp.x, tp.y]] = inv.items.duplicate(true)
	if GameManager and GameManager.current_world_data is Dictionary:
		if not GameManager.current_world_data.has("player") or not (GameManager.current_world_data["player"] is Dictionary):
			GameManager.current_world_data["player"] = {}
		GameManager.current_world_data["player"]["inventory"] = get_backpack_items()
		if player and not player.equipment.is_empty():
			GameManager.current_world_data["player"]["equipment"] = player.equipment.duplicate(true)
		GameManager.current_world_data["raid_time_remaining"] = raid_time_remaining
		if player:
			GameManager.current_world_data["player_stats"] = {
				"hp": player.hp,
				"stamina": player.stamina,
				"hunger": player.hunger,
				"thirst": player.thirst,
				"is_bleeding": player.is_bleeding,
				"is_fractured": player.is_fractured,
				"is_infected": player.is_infected,
				"painkiller_timer": player.painkiller_timer,
				"painkiller_damage_reduction": player.painkiller_damage_reduction,
				"flashlight_enabled": player.flashlight_enabled
			}
		GameManager.current_world_data["return_world_pos"] = Vector2(surface_tile) * 32.0 + Vector2(16.0, 16.0)
		GameManager.current_world_data.erase("current_sewer")
	if TransitionManager:
		TransitionManager.change_scene("res://scenes/world/main_world.tscn", "fade", 0.35)
	elif get_tree():
		get_tree().change_scene_to_file("res://scenes/world/main_world.tscn")

func _on_event_logged(msg: String) -> void:
	HudTacticalHelper.spawn_event_toast(self, event_log_vbox, msg)

func _on_player_died_ui() -> void:
	var hud: Control = get_node_or_null("UI/HUD") as Control
	if hud:
		HudTacticalHelper.show_death_overlay(hud)

func _toggle_pause() -> void:
	var next_pause_state = not get_tree().paused
	get_tree().paused = next_pause_state
	pause_menu.visible = next_pause_state
	if next_pause_state and exit_btn:
		RaidSceneHelper.sync_pause_exit_button(exit_btn)
	if GameManager:
		GameManager.is_paused = next_pause_state

func _on_resume_pressed() -> void:
	if SoundManager: SoundManager.play("menu_select")
	_toggle_pause()

func get_backpack_items() -> Array:
	return RaidSceneHelper.get_backpack_items(player)

func _can_instant_extract() -> bool:
	return GameManager != null and GameManager.is_sandbox_mode()

func _on_exit_pressed() -> void:
	RaidSceneHelper.execute_pause_exit(self, player)
