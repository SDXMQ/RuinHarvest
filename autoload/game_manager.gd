# res://autoload/game_manager.gd
extends Node

## 게임 전역 상태, 씬 전환 및 플로우 제어

enum GameState {
	MAIN_MENU,
	WORLD_CREATION,
	HIDEOUT,
	RAID_LOADING,
	IN_GAME,
	INVENTORY,
	PAUSED,
	GAME_OVER,
	EXTRACTION
}

var current_state: GameState = GameState.MAIN_MENU

# 현재 로드된 세이브 데이터(또는 진행 중인 월드)
var current_save_slot: String = ""
var current_world_data: Dictionary = {}

var is_paused: bool = false
var raid_start_time: float = 0.0
var raid_duration_minutes: float = 30.0 # 레이드 기본 제한 시간(분)
var time_elapsed_in_raid: float = 0.0

var raid_kills_count: int = 0
var raid_landmark_completed: bool = false
var raid_power_restored: bool = false
const LANDMARK_EXTRACTION_BONUS: int = 15000

const MAP_FOG_CELL_SIZE: float = 128.0
const MAP_REVEAL_RADIUS: float = 420.0
var raid_explored_cells: Dictionary = {} # Vector2i -> true
var raid_map_chunk_cache: Dictionary = {} # Vector2i -> ImageTexture

const APPEARANCE_SKIN_TONES: Array[Color] = [
	Color(0.95, 0.80, 0.68), # 밝은 톤
	Color(0.86, 0.69, 0.55), # 보통 톤
	Color(0.72, 0.54, 0.40), # 황갈색 톤
	Color(0.48, 0.34, 0.25)  # 짙은 구릿빛
]
const APPEARANCE_HAIR_STYLES: Array[String] = [
	"짧은 머리", "장발", "포니테일", "단발", "버즈컷"
]
const APPEARANCE_HAIR_COLORS: Array[Color] = [
	Color(0.14, 0.12, 0.11), # 흑발
	Color(0.36, 0.23, 0.14), # 갈색
	Color(0.76, 0.60, 0.30), # 금발
	Color(0.58, 0.20, 0.14), # 적갈색
	Color(0.68, 0.72, 0.78), # 은발
	Color(0.20, 0.38, 0.52)  # 청남색
]
const APPEARANCE_OUTFIT_COLORS: Array[Color] = [
	Color(0.24, 0.29, 0.33), # 전술 슬레이트
	Color(0.24, 0.33, 0.22), # 국방 올리브
	Color(0.42, 0.32, 0.24), # 카키 브라운
	Color(0.18, 0.20, 0.25), # 다크 차콜
	Color(0.38, 0.22, 0.24)  # 다크 버건디
]

static func create_default_appearance() -> Dictionary:
	return {
		"gender": "male",
		"skin_idx": 1,
		"hair_style": 0,
		"hair_color": 0,
		"outfit_color": 0
	}

static func sanitize_appearance(raw: Variant) -> Dictionary:
	var def := create_default_appearance()
	if not (raw is Dictionary):
		return def
	var d: Dictionary = raw
	var gender_s: String = String(d.get("gender", "male"))
	if gender_s != "female":
		gender_s = "male"
	return {
		"gender": gender_s,
		"skin_idx": clampi(int(d.get("skin_idx", 1)), 0, APPEARANCE_SKIN_TONES.size() - 1),
		"hair_style": clampi(int(d.get("hair_style", 0)), 0, APPEARANCE_HAIR_STYLES.size() - 1),
		"hair_color": clampi(int(d.get("hair_color", 0)), 0, APPEARANCE_HAIR_COLORS.size() - 1),
		"outfit_color": clampi(int(d.get("outfit_color", 0)), 0, APPEARANCE_OUTFIT_COLORS.size() - 1)
	}

func get_player_appearance() -> Dictionary:
	if current_world_data is Dictionary:
		var p_raw: Variant = current_world_data.get("player", {})
		if p_raw is Dictionary:
			var p_dict: Dictionary = p_raw
			if p_dict.has("appearance"):
				return sanitize_appearance(p_dict.get("appearance"))
	return create_default_appearance()

func set_player_appearance(app: Dictionary) -> void:
	var clean := sanitize_appearance(app)
	if not (current_world_data is Dictionary):
		current_world_data = {}
	if not current_world_data.has("player") or not (current_world_data["player"] is Dictionary):
		current_world_data["player"] = {}
	current_world_data["player"]["appearance"] = clean
	if get_tree():
		for p in get_tree().get_nodes_in_group("player"):
			if is_instance_valid(p) and p.has_node("Visuals"):
				var vis = p.get_node("Visuals")
				if vis.has_method("apply_appearance"):
					vis.apply_appearance(clean)

func reset_raid_map_fog() -> void:
	raid_explored_cells.clear()
	raid_map_chunk_cache.clear()

func world_to_fog_cell(world_pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(world_pos.x / MAP_FOG_CELL_SIZE)), int(floor(world_pos.y / MAP_FOG_CELL_SIZE)))

func reveal_map_fog_at(world_pos: Vector2, radius: float = MAP_REVEAL_RADIUS) -> int:
	var min_cx := int(floor((world_pos.x - radius) / MAP_FOG_CELL_SIZE))
	var max_cx := int(floor((world_pos.x + radius) / MAP_FOG_CELL_SIZE))
	var min_cy := int(floor((world_pos.y - radius) / MAP_FOG_CELL_SIZE))
	var max_cy := int(floor((world_pos.y + radius) / MAP_FOG_CELL_SIZE))
	var added := 0
	for cy in range(min_cy, max_cy + 1):
		for cx in range(min_cx, max_cx + 1):
			var center := Vector2((float(cx) + 0.5) * MAP_FOG_CELL_SIZE, (float(cy) + 0.5) * MAP_FOG_CELL_SIZE)
			if world_pos.distance_to(center) <= radius:
				var cell := Vector2i(cx, cy)
				if not raid_explored_cells.has(cell):
					raid_explored_cells[cell] = true
					added += 1
	return added

func is_world_pos_explored(world_pos: Vector2) -> bool:
	return raid_explored_cells.has(world_to_fog_cell(world_pos))

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # 일시정지 중에도 동작
	if EventBus.has_signal("enemy_killed"):
		EventBus.enemy_killed.connect(_on_enemy_killed)

func _on_enemy_killed(enemy_type: String, faction: String, _pos: Vector2) -> void:
	raid_kills_count += 1
	if not current_world_data.has("player"):
		current_world_data["player"] = {}
	current_world_data["player"]["kills_total"] = int(current_world_data["player"].get("kills_total", 0)) + 1
	if faction in ["scav", "raider"]:
		current_world_data["player"]["human_kills"] = int(current_world_data["player"].get("human_kills", 0)) + 1
	if enemy_type == "boss":
		current_world_data["player"]["boss_kills"] = int(current_world_data["player"].get("boss_kills", 0)) + 1
	var active_wep_id := ""
	var p_node = get_tree().get_first_node_in_group("player") if get_tree() else null
	if p_node and "equipped_weapon_data" in p_node and p_node.equipped_weapon_data is Dictionary and not p_node.equipped_weapon_data.is_empty():
		active_wep_id = String(p_node.equipped_weapon_data.get("id", p_node.equipped_weapon_data.get("receiver", "")))
	elif current_world_data["player"].get("equipment") is Dictionary:
		var eq: Dictionary = current_world_data["player"]["equipment"]
		var p1: Dictionary = eq.get("primary1", {})
		if not p1.is_empty():
			active_wep_id = String(p1.get("id", ""))
	if active_wep_id != "":
		HideoutProgression.record_weapon_kill(current_world_data, active_wep_id, 1)

func create_empty_equipment() -> Dictionary:
	return {
		"helmet": {},
		"vest": {},
		"backpack": {},
		"bottom": {},
		"primary1": {},
		"primary2": {},
		"sidearm": {},
		"throwable": {}
	}

func create_starter_equipment() -> Dictionary:
	var starter_m4: Dictionary = WeaponPartsDatabase.compute_weapon_from_dict({
		"id": "M4_리시버",
		"type": "assembled_weapon",
		"name": String(WeaponPartsDatabase.RECEIVERS["M4_리시버"].get("name", "M4A1 카빈 리시버")),
		"receiver": "M4_리시버",
		"loaded_ammo": "5.56mm",
		"parts": {"barrel": "짧은_총열", "optic": "기본_아이언사이트", "magazine": "표준_탄창"},
		"durability": 100.0
	})
	starter_m4["current_magazine_ammo"] = int(starter_m4.get("computed_stats", {}).get("magazine_size", 15))
	var starter_m9: Dictionary = WeaponPartsDatabase.create_default_weapon("M9_리시버")
	return {
		"helmet": {"id": "1레벨_헬멧", "name": "1레벨 오토바이 헬멧"},
		"vest": {"id": "1레벨_방탄복", "name": "1레벨 경찰 조끼"},
		"backpack": {"id": "1레벨_가방", "name": "1레벨 소형 배낭"},
		"bottom": {"id": "운동화", "name": "운동화"},
		"primary1": starter_m4,
		"primary2": {},
		"sidearm": starter_m9,
		"throwable": {"id": "수류탄", "amount": 2}
	}

func is_sandbox_mode() -> bool:
	if not (current_world_data is Dictionary):
		return false
	var ws_raw = current_world_data.get("world_settings", {})
	var ws: Dictionary = ws_raw if ws_raw is Dictionary else {}
	return String(ws.get("mode", "")) == "sandbox" or bool(ws.get("sandbox_mode", false)) or String(current_world_data.get("difficulty", "")) == "sandbox"

func get_player_rubles() -> int:
	if not (current_world_data is Dictionary):
		return 0
	var p_data = current_world_data.get("player", {})
	if p_data is Dictionary and p_data.has("rubles"):
		return int(p_data.get("rubles", 0))
	return int(current_world_data.get("rubles", 0))

func is_bunker_extraction_unlocked(objectives: Array = []) -> bool:
	if raid_landmark_completed or raid_power_restored:
		return true
	if current_world_data is Dictionary:
		if bool(current_world_data.get("raid_power_restored", false)):
			return true
		var p_data = current_world_data.get("player", {})
		if p_data is Dictionary and int(p_data.get("field_objectives_completed", 0)) >= 1:
			return true
	for obj in objectives:
		if is_instance_valid(obj) and bool(obj.get("is_completed")):
			return true
	return false

func _process(delta: float) -> void:
	if current_state == GameState.IN_GAME and not is_paused and not (get_tree() and get_tree().paused):
		time_elapsed_in_raid += delta
		var cur_scene: Node = get_tree().current_scene if get_tree() else null
		# 씬(MainWorld / BuildingInterior) 자체가 raid_time_remaining을 관리하지 않는 경우에만 백업 MIA 타이머 동작
		if not (cur_scene and "raid_time_remaining" in cur_scene) and raid_duration_minutes < 90000.0:
			if time_elapsed_in_raid >= raid_duration_minutes * 60.0:
				var cur_items: Array = []
				var p_node = get_tree().get_first_node_in_group("player") if get_tree() else null
				if p_node and "inventory_grid" in p_node and p_node.inventory_grid:
					cur_items = p_node.inventory_grid.items.duplicate(true)
				end_raid("mia", cur_items)

# ============================================================
# 씬 전환 및 플로우 제어
# ============================================================
func change_state(new_state: GameState) -> void:
	current_state = new_state
	
	match current_state:
		GameState.MAIN_MENU:
			get_tree().paused = false
			TransitionManager.change_scene("res://scenes/main_menu/main_menu.tscn", "fade", 0.8)
		GameState.HIDEOUT:
			get_tree().paused = false
			TransitionManager.change_scene("res://scenes/hideout/hideout.tscn", "fade", 0.8)
		GameState.RAID_LOADING:
			# 로딩 씬 표시 후 실제 인게임 씬 전환
			pass
		GameState.IN_GAME:
			get_tree().paused = false
		GameState.PAUSED:
			get_tree().paused = true
		GameState.GAME_OVER:
			get_tree().paused = true
			# 사망 UI 표시

func toggle_pause() -> void:
	if current_state == GameState.IN_GAME:
		change_state(GameState.PAUSED)
	elif current_state == GameState.PAUSED:
		change_state(GameState.IN_GAME)

# ============================================================
# 세이브/로드 연계
# ============================================================
func start_new_game(world_settings: Dictionary = {}) -> void:
	current_save_slot = "save_" + str(Time.get_unix_time_from_system())
	raid_duration_minutes = float(world_settings.get("raid_duration_minutes", 30.0))
	var initial_seed: int = int(world_settings.get("seed", 0))
	if initial_seed == 0:
		initial_seed = randi()
	
	# 기본 초기 데이터 세팅
	current_world_data = {
		"world_name": world_settings.get("world_name", "New World"),
		"world_seed": initial_seed,
		"difficulty": world_settings.get("difficulty", "normal"),
		"current_day": 1,
		"playtime": 0.0,
		"player": {
			"hp": GameSettings.PLAYER_MAX_HP,
			"hunger": 100.0,
			"thirst": 100.0,
			"stress": 0.0,
			"stamina": 100.0,
			"rubles": int(world_settings.get("starting_money", 5000)),
			"inventory": [
				{"id": "5.56mm", "amount": 30, "x": 0, "y": 0},
				{"id": "9mm", "amount": 30, "x": 1, "y": 0},
				{"id": "붕대", "amount": 2, "x": 0, "y": 1},
				{"id": "생수", "amount": 1, "x": 2, "y": 0}
			],
			"equipment": create_starter_equipment(),
			"equipment_initialized": true,
			"appearance": sanitize_appearance(world_settings.get("appearance", {}))
		},
		"hideout": {
			"stash": [],
			"upgrades": {}
		},
		"world_settings": world_settings
	}
	
	if FleaMarket:
		FleaMarket.supply_pressure.clear()
		FleaMarket.player_listings.clear()
		FleaMarket.current_day = 1
		FleaMarket.update_market_prices(1)
		FleaMarket.refresh_listings(1)
		FleaMarket.refresh_daily_bounties(1)
		current_world_data["flea_market"] = FleaMarket.to_save_dict()
	SaveManager.save_game(current_world_data, current_save_slot)
	change_state(GameState.HIDEOUT)

func load_game(slot_name: String) -> void:
	var data = SaveManager.load_game(slot_name)
	if not data.is_empty():
		current_save_slot = slot_name
		current_world_data = data
		var ws_raw = data.get("world_settings", {})
		var ws_load: Dictionary = ws_raw if ws_raw is Dictionary else {}
		raid_duration_minutes = float(ws_load.get("raid_duration_minutes", 30.0))
		if FleaMarket:
			FleaMarket.load_from_save_dict(data.get("flea_market", {}))
		change_state(GameState.HIDEOUT)

# ============================================================
# 레이드 사이클 제어
# ============================================================
func start_raid() -> void:
	time_elapsed_in_raid = 0.0
	raid_kills_count = 0
	raid_landmark_completed = false
	raid_power_restored = false
	reset_raid_map_fog()
	if current_world_data is Dictionary:
		current_world_data["raid_power_restored"] = false
		current_world_data.erase("raid_drivable_cars")
		current_world_data.erase("current_sewer")
		current_world_data.erase("raid_sewer_loot")
		current_world_data.erase("raid_sewer_cleared_chunks")
		current_world_data.erase("raid_extraction_points")
		var ws_raw = current_world_data.get("world_settings", {})
		var ws_raid: Dictionary = ws_raw if ws_raw is Dictionary else {}
		if ws_raid.has("raid_duration_minutes"):
			raid_duration_minutes = float(ws_raid.get("raid_duration_minutes", raid_duration_minutes))
	change_state(GameState.RAID_LOADING)
	TransitionManager.change_scene("res://scenes/world/main_world.tscn", "fade", 1.0)
	current_state = GameState.IN_GAME
	EventBus.raid_started.emit()

var last_raid_result: Dictionary = {}

func end_raid(result: String, looted_items: Array = []) -> void:
	reset_raid_map_fog()
	if current_world_data is Dictionary:
		current_world_data.erase("raid_drivable_cars")
		current_world_data.erase("current_sewer")
		current_world_data.erase("raid_sewer_loot")
		current_world_data.erase("raid_sewer_cleared_chunks")
		current_world_data.erase("raid_extraction_points")
	if looted_items.is_empty():
		var cur_scene = get_tree().current_scene if get_tree() else null
		if cur_scene and cur_scene.has_method("get_backpack_items"):
			looted_items = cur_scene.get_backpack_items()
		elif get_tree():
			var p = get_tree().get_first_node_in_group("player")
			if p and "inventory_grid" in p and p.inventory_grid and "items" in p.inventory_grid:
				looted_items = p.inventory_grid.items.duplicate(true)

	# result: "survived" (탈출), "kia" (사망), "mia" (시간 초과)
	last_raid_result = {
		"result": result,
		"day": current_world_data.get("current_day", 1),
		"time_spent": time_elapsed_in_raid,
		"kills": raid_kills_count,
		"items": looted_items
	}
	
	if not current_world_data.has("player"):
		current_world_data["player"] = {}
	if not current_world_data.has("hideout"):
		current_world_data["hideout"] = {"stash": [], "upgrades": {}, "completed_quests": []}
	elif not current_world_data["hideout"].has("stash"):
		current_world_data["hideout"]["stash"] = []
	
	# 플리마켓 등록 물품 판매 정산 및 일별 시세 갱신 (만료 유찰 물품 창고 반송)
	if FleaMarket:
		var sales_report = FleaMarket.process_player_sales(current_world_data["player"])
		var failed_sales: Array = sales_report.get("failed", [])
		var returned_items: Array = []
		if not failed_sales.is_empty():
			var stash_arr: Array = current_world_data["hideout"].get("stash", [])
			for sale in failed_sales:
				if not (sale is Dictionary):
					continue
				var ret_id := str(sale.get("item_name", ""))
				var ret_amt := maxi(1, int(sale.get("count", 1)))
				if ret_id == "":
					continue
				var bsize := ItemDatabase.get_item_grid_size(ret_id) if ItemDatabase else Vector2i(1, 1)
				var raw_cd: Dictionary = sale.get("custom_data", {}) if (sale.get("custom_data") is Dictionary) else {}
				var clean_cd := InventoryGrid.sanitize_custom_data(raw_cd)
				var ret_entry := {
					"uid": InventoryGrid.next_uid(),
					"id": ret_id,
					"amount": ret_amt,
					"w": bsize.x,
					"h": bsize.y,
					"rotated": false
				}
				if not clean_cd.is_empty():
					for k in InventoryGrid.PRESERVED_CUSTOM_KEYS:
						if clean_cd.has(k):
							ret_entry[k] = clean_cd[k].duplicate(true) if (clean_cd[k] is Dictionary or clean_cd[k] is Array) else clean_cd[k]
					var stripped_cd := clean_cd.duplicate(true)
					stripped_cd.erase("inner_items")
					stripped_cd.erase("inner_grid_w")
					stripped_cd.erase("inner_grid_h")
					ret_entry["custom_data"] = stripped_cd
				InventoryGrid.ensure_container_defaults(ret_entry)
				stash_arr.append(ret_entry)
				returned_items.append({"item_name": ret_id, "count": ret_amt})
			current_world_data["hideout"]["stash"] = stash_arr
		sales_report["returned_items"] = returned_items
		last_raid_result["sales_report"] = sales_report
		FleaMarket.advance_day()
		current_world_data["flea_market"] = FleaMarket.to_save_dict()
	
	if result == "survived":
		current_world_data["player"]["raids_survived"] = int(current_world_data["player"].get("raids_survived", 0)) + 1
		if current_world_data.has("current_day"):
			current_world_data["current_day"] += 1
		else:
			current_world_data["current_day"] = 2
			
		var passive_income = HideoutProgression.get_passive_raid_income(current_world_data)
		if passive_income > 0:
			current_world_data["player"]["rubles"] = int(current_world_data["player"].get("rubles", 0)) + passive_income
			last_raid_result["passive_income"] = passive_income
			
		if raid_landmark_completed:
			current_world_data["player"]["rubles"] = int(current_world_data["player"].get("rubles", 0)) + LANDMARK_EXTRACTION_BONUS
			last_raid_result["landmark_bonus"] = LANDMARK_EXTRACTION_BONUS
			raid_landmark_completed = false
			
		# 탈출 성공: 레이드에서 가져온 배낭 아이템들을 플레이어 소지품으로 정확히 보존
		var saved_items = []
		for item in looted_items:
			if item:
				saved_items.append(item.duplicate(true))
		current_world_data["player"]["inventory"] = saved_items
		current_world_data["player"]["equipment_initialized"] = true
		
		if current_save_slot != "":
			SaveManager.save_game(current_world_data, current_save_slot)
	else:
		# 사망/실종: 좌상단 2x2 안전 컨테이너(Secure Pouch) 구역 내 아이템만 보존
		var pouch_items: Array = []
		for item in looted_items:
			if item and int(item.get("x", 99)) < 2 and int(item.get("y", 99)) < 2:
				var w = int(item.get("h", 1)) if item.get("rotated", false) else int(item.get("w", 1))
				var h = int(item.get("w", 1)) if item.get("rotated", false) else int(item.get("h", 1))
				if int(item.get("x", 0)) + w <= 2 and int(item.get("y", 0)) + h <= 2:
					pouch_items.append(item.duplicate(true))
		current_world_data["player"]["inventory"] = pouch_items
		current_world_data["player"]["equipment_initialized"] = true
		last_raid_result["pouch_saved_count"] = pouch_items.size()
		
		# 장비 보험(Insurance) 적용 여부 확인 (미가입 시 장착 장비 전실, 무료 스타터 재지급 없음)
		if current_world_data["player"].get("insured", false):
			current_world_data["player"]["insured"] = false
			last_raid_result["insurance_claimed"] = true
		else:
			last_raid_result["insurance_claimed"] = false
			current_world_data["player"]["equipment"] = create_empty_equipment()
		
		var diff = current_world_data.get("difficulty", "normal")
		var ws = current_world_data.get("world_settings", {})
		var is_permadeath = ws.get("permadeath", false) or (GameSettings.DIFFICULTY_PRESETS.has(diff) and GameSettings.DIFFICULTY_PRESETS[diff].get("permadeath", false))
		if is_permadeath:
			last_raid_result["permadeath"] = true
			if current_save_slot != "":
				SaveManager.delete_save(current_save_slot)
				current_save_slot = ""
			current_world_data.clear()
			EventBus.raid_ended.emit(result, last_raid_result)
			change_state(GameState.MAIN_MENU)
			return
		else:
			if current_save_slot != "":
				SaveManager.save_game(current_world_data, current_save_slot)
	
	if HideoutProgression.is_shelter_raid_due(current_world_data):
		last_raid_result["shelter_raid_due"] = true
	EventBus.raid_ended.emit(result, last_raid_result)
	change_state(GameState.HIDEOUT)

func start_shelter_defense() -> void:
	if not (current_world_data is Dictionary):
		current_world_data = {}
	HideoutProgression.ensure_shelter_defense_state(current_world_data)
	time_elapsed_in_raid = 0.0
	raid_kills_count = 0
	var day: int = maxi(1, int(current_world_data.get("current_day", 1)))
	var w_seed: int = int(current_world_data.get("world_seed", 1))
	current_world_data["current_interior"] = {
		"type": "shelter_defense",
		"seed": w_seed + day * 97,
		"entry_kind": "shelter_defense"
	}
	current_world_data.erase("raid_time_remaining")
	current_state = GameState.IN_GAME
	TransitionManager.change_scene("res://scenes/interior/building_interior_scene.tscn", "fade", 0.5)

func end_shelter_defense(victory: bool, remaining_integrity: float, kills: int) -> void:
	var summary: Dictionary = HideoutProgression.complete_shelter_defense(current_world_data, victory, remaining_integrity, kills)
	if current_world_data is Dictionary:
		current_world_data.erase("current_interior")
		current_world_data.erase("raid_time_remaining")
	last_raid_result = {
		"result": "defense_won" if victory else "defense_lost",
		"day": current_world_data.get("current_day", 1),
		"time_spent": time_elapsed_in_raid,
		"kills": kills,
		"remaining_integrity": float(summary.get("integrity", remaining_integrity)),
		"max_integrity": float(summary.get("max_integrity", 100.0)),
		"reward_rubles": int(summary.get("reward_rubles", 0)),
		"rubles_lost": int(summary.get("rubles_lost", 0)),
		"items": []
	}
	if current_save_slot != "":
		SaveManager.save_game(current_world_data, current_save_slot)
	EventBus.raid_ended.emit(last_raid_result["result"], last_raid_result)
	change_state(GameState.HIDEOUT)
