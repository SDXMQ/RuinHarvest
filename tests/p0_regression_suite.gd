# res://tests/p0_regression_suite.gd
extends Node

var _passed: int = 0
var _failed: int = 0
var _temp_saves: Array[String] = []

func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		printerr("[FAIL] %s" % label)

func _make_test_world_data(mode_str: String = "normal") -> Dictionary:
	var m4: Dictionary = WeaponPartsDatabase.create_default_weapon("M4_리시버")
	var m9: Dictionary = WeaponPartsDatabase.create_default_weapon("M9_리시버")
	return {
		"world_name": "P0_Test_World",
		"current_day": 1,
		"difficulty": "normal",
		"world_settings": {
			"mode": mode_str,
			"sandbox_mode": (mode_str == "sandbox"),
			"raid_duration_minutes": 30.0
		},
		"player": {
			"rubles": 250000,
			"inventory": [],
			"equipment": {
				"helmet": {},
				"vest": {"id": "1레벨_방탄복", "name": "1레벨 경찰 조끼", "durability": 40.0, "max_durability": 40.0},
				"backpack": {"id": "2레벨_가방", "name": "2레벨 대형 백팩"},
				"bottom": {},
				"primary1": m4,
				"primary2": {},
				"sidearm": m9,
				"throwable": {}
			},
			"equipment_initialized": true,
			"insured": false
		},
		"hideout": {
			"stash": [],
			"upgrades": {
				"stash_expansion": 0,
				"med_station": 0,
				"bitcoin_farm": 0,
				"intel_center": 0
			},
			"completed_quests": [],
			"trader_stats": {}
		}
	}

func _cleanup_temp_saves() -> void:
	for s in _temp_saves:
		if s != "" and SaveManager:
			SaveManager.delete_save(s)
	_temp_saves.clear()
	if SaveManager and DirAccess.dir_exists_absolute(SaveManager.LEGACY_BACKUP_DIR):
		var bk_dir := DirAccess.open(SaveManager.LEGACY_BACKUP_DIR)
		if bk_dir:
			bk_dir.list_dir_begin()
			var fname := bk_dir.get_next()
			while fname != "":
				if fname.begins_with("p0_legacy_"):
					bk_dir.remove(fname)
				fname = bk_dir.get_next()
			bk_dir.list_dir_end()

func _find_button_by_text(node: Node, target_text: String) -> Button:
	if node is Button and String((node as Button).text).contains(target_text):
		return node as Button
	for ch in node.get_children():
		var found: Button = _find_button_by_text(ch, target_text)
		if found != null:
			return found
	return null

func run_all() -> void:
	await get_tree().process_frame

	_test_uid_collision_and_non_mutating_fit()
	await _test_workbench_and_modding_exploits()
	await _test_split_channel_flea_overflow_exploits()
	await _test_combat_and_reload_fixes()
	_test_weighted_loot_tables()
	await _test_insurance_and_no_free_starter_refill()
	await _test_raid_timer_unification_and_unlimited()
	await _test_sandbox_f1_guard_and_font_fallbacks()
	await _test_issue4_play_feedback_regressions()
	await _test_issue5_minor_fixes_regressions()
	await _test_issue6_features_regressions()
	await _test_playtest_tc01_to_tc08_fixes()
	await _test_v201_features_regressions()
	await _test_permadeath_returns_to_main_menu()

	_cleanup_temp_saves()
	print("=== P0 Regression Summary: %d passed, %d failed ===" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 else 1)

# ------------------------------------------------------------
# 1. UID Collision After Restart & Non-Mutating Fit Check
# ------------------------------------------------------------
func _test_uid_collision_and_non_mutating_fit() -> void:
	print("-- [P0 Test 1] UID Collision & Non-Mutating can_fit_item() --")
	var root: Window = get_tree().get_root()
	var g := InventoryGrid.new()
	g.grid_width = 6
	g.grid_height = 5
	root.add_child(g)

	# Simulate fresh restart resetting counter while loading saved nested UID=item_105
	InventoryGrid._uid_counter = 0
	var saved_items: Array = [
		{
			"uid": "item_42",
			"id": "탄약 케이스",
			"amount": 1,
			"w": 2,
			"h": 2,
			"x": 0,
			"y": 0,
			"inner_grid_w": 6,
			"inner_grid_h": 6,
			"inner_items": [
				{"uid": "item_105", "id": "9mm", "amount": 20, "w": 1, "h": 1, "x": 0, "y": 0}
			]
		}
	]
	g.load_items(saved_items)
	var fresh_uid: String = InventoryGrid.next_uid()
	_assert(InventoryGrid._uid_counter >= 106 and fresh_uid == "item_106" and fresh_uid != "item_42" and fresh_uid != "item_105", "load_items() syncs _uid_counter past nested max UID (next=%s)" % fresh_uid)

	var before_count: int = g.items.size()
	var can_med: bool = g.can_fit_item("구급상자", 1)
	_assert(can_med and g.items.size() == before_count, "can_fit_item() returns true for free 2x2 slot without mutating items")

	# Explicitly occupy remaining cells without auto-stacking so no 2x2 slot exists anywhere
	for cy in range(g.grid_height):
		for cx in range(g.grid_width):
			if cx < 2 and cy < 2:
				continue
			g.place_item({"uid": InventoryGrid.next_uid(), "id": "고철", "amount": 1, "w": 1, "h": 1}, cx, cy, false)
	var items_before_fail: int = g.items.size()
	var can_fit_full: bool = g.can_fit_item("구급상자", 1)
	_assert(not can_fit_full and g.items.size() == items_before_fail, "can_fit_item() returns false cleanly without side-effects when full")

	g.queue_free()

# ------------------------------------------------------------
# 2. Workbench Preset Preview Exploit & Modding Single-Slot Sync
# ------------------------------------------------------------
func _test_workbench_and_modding_exploits() -> void:
	print("-- [P0 Test 2] Workbench Preset Preview & Modding Window Single-Slot Sync --")
	var root: Window = get_tree().get_root()
	GameManager.last_raid_result.clear()
	GameManager.current_world_data = _make_test_world_data()

	var hideout: Control = (load("res://scenes/hideout/hideout.tscn") as PackedScene).instantiate()
	root.add_child(hideout)
	await get_tree().process_frame

	var wb: Control = hideout.workbench
	var p1: Dictionary = hideout.equipment_data.get("primary1", {})
	var orig_parts: Dictionary = p1.get("parts", {}).duplicate(true)
	wb._select_workbench_weapon(p1, {"type": "equipment", "slot": "primary1"})

	# Choose preset requiring parts player does not own (expensive sniper build on M4)
	var sniper_preset: Dictionary = wb.WEAPON_PRESETS["M4_리시버"][2]
	wb._apply_workbench_preset(sniper_preset)
	_assert(wb.wb_preset_pending_assembly, "Applying workbench preset sets wb_preset_pending_assembly=true")

	wb._save_workbench_weapon()
	var eq_parts_after_save: Dictionary = hideout.equipment_data["primary1"].get("parts", {})
	_assert(eq_parts_after_save == orig_parts, "_save_workbench_weapon() blocks committing unpurchased preset preview parts")

	var stash_before_detach: int = hideout.stash_grid_mgr.items.size()
	wb._detach_workbench_part("optic")
	_assert(not wb.wb_preset_pending_assembly and wb.wb_selected_weapon.get("parts", {}) == orig_parts, "_detach_workbench_part() cancels pending preset preview cleanly")
	_assert(hideout.stash_grid_mgr.items.size() == stash_before_detach, "Detaching during preset preview does not dupe unowned parts into stash")

	hideout.queue_free()
	await get_tree().process_frame

	# WeaponModdingWindow with duplicate M4 receivers in primary1 & primary2
	var player: CharacterBody2D = (load("res://scenes/entities/player/player.tscn") as PackedScene).instantiate()
	root.add_child(player)
	await get_tree().process_frame

	var m4_a: Dictionary = WeaponPartsDatabase.create_default_weapon("M4_리시버")
	var m4_b: Dictionary = WeaponPartsDatabase.create_default_weapon("M4_리시버")
	player.equipment["primary1"] = m4_a
	player.equipment["primary2"] = m4_b
	player.active_weapon_slot = "primary1"

	var wmod_script: GDScript = load("res://scenes/ui/weapon_modding_window.gd")
	var wmod: Control = wmod_script.new()
	root.add_child(wmod)
	wmod.setup(player.inventory_grid, null, m4_a, "primary1")
	await get_tree().process_frame

	wmod.current_weapon["parts"]["muzzle"] = ""
	wmod._recompute_and_update_ui()
	wmod._sync_to_equipped_player_weapon()
	_assert(String(player.equipment["primary1"].get("parts", {}).get("muzzle", "")) == "", "WeaponModdingWindow updates targeted primary1 weapon slot")
	_assert(String(player.equipment["primary2"].get("parts", {}).get("muzzle", "")) == "소음기", "WeaponModdingWindow leaves duplicate M4 in primary2 untouched")

	wmod.queue_free()
	player.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------
# 3. Split-Drag, Channeling Pre-Consume, FleaMarket & Overflow Guards
# ------------------------------------------------------------
func _test_split_channel_flea_overflow_exploits() -> void:
	print("-- [P0 Test 3] Split-Drag, Channeling, FleaMarket & Overflow/Capacity Guards --")
	var root: Window = get_tree().get_root()

	# A) Split-drag equip clears is_split (no phantom refund on _end_drag)
	var s_grid := InventoryGrid.new()
	s_grid.grid_width = 6
	s_grid.grid_height = 5
	root.add_child(s_grid)
	s_grid.auto_add_item("수류탄", 3)
	var orig_g: Dictionary = s_grid.items[0]
	orig_g["amount"] = 2 # Simulates split dialog taking 1 grenade out of 3

	var inv_win: Control = (load("res://scenes/ui/inventory_window.tscn") as PackedScene).instantiate()
	root.add_child(inv_win)
	inv_win.setup(null, s_grid, GameManager.create_empty_equipment())
	await get_tree().process_frame

	inv_win.is_dragging = true
	inv_win.drag_data = {
		"source": "split",
		"is_split": true,
		"split_source_item": orig_g,
		"split_amount": 1,
		"split_source_grid": s_grid,
		"item": {"id": "수류탄", "amount": 1, "uid": InventoryGrid.next_uid()}
	}
	inv_win._try_equip_weapon("throwable")
	_assert(String(inv_win.equipment_data.get("throwable", {}).get("id", "")) == "수류탄" and int(orig_g.get("amount", 0)) == 2, "Equipping split-dragged throwable keeps source stack at 2 without duplicating")

	inv_win.queue_free()
	s_grid.queue_free()
	await get_tree().process_frame

	# B) Channeling consumable aborts cleanly if item disappears mid-channel
	GameManager.current_world_data = _make_test_world_data()
	var player: CharacterBody2D = (load("res://scenes/entities/player/player.tscn") as PackedScene).instantiate()
	root.add_child(player)
	await get_tree().process_frame

	player.hp = 50.0
	player.inventory_grid.clear()
	player.inventory_grid.auto_add_item("구급상자", 1)
	var medkit: Dictionary = player.inventory_grid.items[0]
	var started_ch: bool = player.use_consumable_item(medkit)
	_assert(started_ch and player.is_channeling, "use_consumable_item() starts channeling without pre-consuming")
	player.inventory_grid.remove_item_by_uid(String(medkit.get("uid", "")))
	player.complete_channeling()
	_assert(absf(player.hp - 50.0) < 0.01 and not player.is_channeling, "Channeling completion aborts healing when item was removed mid-channel")

	# C) FleaMarket bounty exclusion, custom_data preservation on expiry, & trends save
	_assert(not ("고철" in FleaMarket.BOUNTY_CANDIDATE_POOL) and not ("폐전선" in FleaMarket.BOUNTY_CANDIDATE_POOL), "BOUNTY_CANDIDATE_POOL excludes 고철 & 폐전선 arbitrage items")
	FleaMarket.refresh_daily_bounties(7)
	var bad_bounty_found: bool = false
	for b in FleaMarket.daily_bounties:
		if String(b.get("item_id", "")) in ["고철", "폐전선"]:
			bad_bounty_found = true
	_assert(not bad_bounty_found, "Daily bounties do not generate 고철 or 폐전선")

	FleaMarket.supply_pressure.clear()
	FleaMarket.player_listings.clear()
	GameManager.current_world_data = _make_test_world_data()
	GameManager.current_world_data["current_day"] = 1
	GameManager.current_world_data["player"]["rubles"] = 500000
	var custom_m4_meta: Dictionary = {
		"type": "assembled_weapon",
		"receiver": "M4_리시버",
		"parts": {"muzzle": "소음기", "optic": "4배율_ACOG"},
		"loaded_ammo": "5.56mm",
		"durability": 88.0,
		"max_durability": 100.0
	}
	FleaMarket.register_item("M4_리시버", 1, 9999999, false, custom_m4_meta)
	FleaMarket.player_listings[-1]["timer"] = 1.0
	seed(12345)
	GameManager.end_raid("survived", [])
	await get_tree().process_frame

	var stash_ret: Array = GameManager.current_world_data.get("hideout", {}).get("stash", [])
	var ret_found: bool = false
	for it in stash_ret:
		if String(it.get("id", "")) == "M4_리시버":
			var ret_parts: Dictionary = it.get("parts", {})
			var ret_dur: float = float(it.get("durability", 0.0))
			if String(ret_parts.get("muzzle", "")) == "소음기" and absf(ret_dur - 88.0) < 0.01:
				ret_found = true
	_assert(ret_found, "Expired FleaMarket listing restores modded weapon parts & durability on return")

	FleaMarket.trends["나무"] = 0.25
	var fm_save: Dictionary = FleaMarket.to_save_dict()
	FleaMarket.trends.clear()
	FleaMarket.load_from_save_dict(fm_save)
	_assert(absf(float(FleaMarket.trends.get("나무", 0.0)) - 0.25) < 0.001, "FleaMarket to_save_dict()/load_from_save_dict() preserves price trends")

	# D) Shop, Market, Quest, and Fulton capacity rejections
	GameManager.last_raid_result.clear()
	var w_full: Dictionary = _make_test_world_data()
	var full_stash: Array = []
	for sy in range(12):
		for sx in range(10):
			full_stash.append({"uid": InventoryGrid.next_uid(), "id": "고철", "amount": 1, "w": 1, "h": 1, "x": sx, "y": sy})
	w_full["hideout"]["stash"] = full_stash
	# Row 0..6 filled in 6x7 (2레벨_가방) bag except (0,0)=붕대 x2 and (1,0)=생수 x1 so consuming req leaves only 2x1 (no 2x2 room for 구급상자)
	var full_bag: Array = [
		{"uid": InventoryGrid.next_uid(), "id": "붕대", "amount": 2, "w": 1, "h": 1, "x": 0, "y": 0},
		{"uid": InventoryGrid.next_uid(), "id": "생수", "amount": 1, "w": 1, "h": 1, "x": 1, "y": 0}
	]
	for by in range(7):
		for bx in range(6):
			if by == 0 and (bx == 0 or bx == 1):
				continue
			full_bag.append({"uid": InventoryGrid.next_uid(), "id": "고철", "amount": 1, "w": 1, "h": 1, "x": bx, "y": by})
	w_full["player"]["inventory"] = full_bag
	w_full["player"]["rubles"] = 50000
	GameManager.current_world_data = w_full.duplicate(true)

	var h_full: Control = (load("res://scenes/hideout/hideout.tscn") as PackedScene).instantiate()
	root.add_child(h_full)
	await get_tree().process_frame

	h_full._buy_item("1레벨_방탄복", 1, 5000)
	_assert(int(GameManager.current_world_data["player"]["rubles"]) == 50000, "_buy_item() rejects purchase without charging RUB when bag+stash are full")

	var fake_listing: Dictionary = {"id": 9999, "item_name": "1레벨_방탄복", "count": 1, "stock_remaining": 1, "sold_out": false, "price": 5000, "is_player": false}
	h_full._buy_market_item(fake_listing, 5000)
	_assert(int(GameManager.current_world_data["player"]["rubles"]) == 50000 and int(fake_listing["stock_remaining"]) == 1, "_buy_market_item() rejects purchase without charging RUB or draining stock when full")

	HideoutProgression.refresh_progression_tab(h_full, h_full.progression_tab)
	var quest_btn: Button = _find_button_by_text(h_full.progression_tab, "의뢰 완수 및 보상 수령")
	_assert(quest_btn != null and not quest_btn.disabled, "Quest button for q_therapist_1 is enabled with req items")
	if quest_btn != null:
		quest_btn.pressed.emit()
	_assert(int(GameManager.current_world_data["player"]["rubles"]) == 50000 and h_full.player_grid_mgr.has_item("붕대", 2) and not ("q_therapist_1" in GameManager.current_world_data["hideout"]["completed_quests"]), "Quest completion rolls back consumed items and reward when no 2x2 room exists")

	h_full.queue_free()
	await get_tree().process_frame

	# Fulton capacity rejection
	GameManager.current_world_data = w_full.duplicate(true)
	player.inventory_grid.clear()
	player.inventory_grid.auto_add_item("금시계", 1)
	var watch_uid: String = String(player.inventory_grid.items[0].get("uid", ""))
	var rw_scene: PackedScene = load("res://scenes/ui/radio_window.tscn") as PackedScene
	var rw: Control = rw_scene.instantiate()
	root.add_child(rw)
	rw.setup(player, null)
	await get_tree().process_frame
	var fulton_ok: bool = rw.request_fulton_extract_item(watch_uid)
	_assert(not fulton_ok and int(GameManager.current_world_data["player"]["rubles"]) == 50000 and player.inventory_grid.has_item("금시계", 1), "Fulton extract rejects without charging 2,000 RUB or deleting item when Hideout stash is full")

	rw.queue_free()
	player.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------
# 4. Combat Formulas, Ammo-Type Switching Reload & Jam Fixes
# ------------------------------------------------------------
func _test_combat_and_reload_fixes() -> void:
	print("-- [P0 Test 4] Combat Formulas, Ammo-Type Reload & Jam Persistence --")
	var m9_s: Dictionary = WeaponPartsDatabase.compute_weapon_stats("M9_리시버")
	var mp5_s: Dictionary = WeaponPartsDatabase.compute_weapon_stats("MP5_리시버")
	var ak_s: Dictionary = WeaponPartsDatabase.compute_weapon_stats("AK_리시버")
	var m4_s: Dictionary = WeaponPartsDatabase.compute_weapon_stats("M4_리시버")
	var sv98_s: Dictionary = WeaponPartsDatabase.compute_weapon_stats("SV98_리시버")
	_assert(not WeaponPartsDatabase.is_automatic_weapon(m9_s) and int(m9_s["rpm"]) == 240, "M9 is semi-auto (rpm=240)")
	_assert(WeaponPartsDatabase.is_automatic_weapon(mp5_s) and int(mp5_s["rpm"]) == 450, "MP5 is full-auto (rpm=450)")
	_assert(WeaponPartsDatabase.is_automatic_weapon(ak_s) and int(ak_s["rpm"]) == 300, "AK is full-auto (rpm=300)")
	_assert(WeaponPartsDatabase.is_automatic_weapon(m4_s) and int(m4_s["rpm"]) == 360, "M4 is full-auto (rpm=360)")
	_assert(not WeaponPartsDatabase.is_automatic_weapon(sv98_s) and int(sv98_s["rpm"]) == 40, "SV98 is bolt-action (rpm=40)")

	var mp5_def: Dictionary = WeaponPartsDatabase.create_default_weapon("MP5_리시버")
	_assert(not mp5_def.get("parts", {}).is_empty() and String(mp5_def.get("id", "")) == "MP5_리시버", "create_default_weapon('MP5_리시버') builds full default parts")

	var m4_short: Dictionary = WeaponPartsDatabase.compute_weapon_stats("M4_리시버", {"barrel": "짧은_총열"})
	_assert(absf(float(m4_short.get("weight", 0.0)) - 1.3) < 0.01, "_apply_part_modifier avoids double-adding weight (1.6 - 0.3 == 1.3)")

	var m9_px: float = maxf(160.0, float(m9_s["range"]) * 32.0)
	var m4_px: float = maxf(160.0, float(m4_s["range"]) * 32.0)
	var sv_px: float = maxf(160.0, float(sv98_s["range"]) * 32.0)
	_assert(sv_px > m4_px and m4_px > m9_px, "32x range scaling cleanly separates M9(%.0f) < M4(%.0f) < SV98(%.0f)" % [m9_px, m4_px, sv_px])

	var root: Window = get_tree().get_root()
	GameManager.current_world_data = _make_test_world_data()
	var player: CharacterBody2D = (load("res://scenes/entities/player/player.tscn") as PackedScene).instantiate()
	root.add_child(player)
	await get_tree().process_frame

	var m9_eq: Dictionary = WeaponPartsDatabase.create_default_weapon("M9_리시버")
	m9_eq["loaded_ammo"] = "9mm"
	m9_eq["current_magazine_ammo"] = 10
	player.equipment["sidearm"] = m9_eq
	player.equipment["primary1"] = WeaponPartsDatabase.create_default_weapon("M4_리시버")
	player.weapon_handler.equipment = player.equipment

	player.inventory_grid.clear()
	player.inventory_grid.auto_add_item(".45ACP", 15)
	player.weapon_handler.switch_weapon_slot("sidearm")
	player.weapon_handler.cycle_ammo_type()
	_assert(player.inventory_grid.has_item("9mm", 10), "cycle_ammo_type() returns existing 10x 9mm to bag before switching")
	_assert(player.weapon_handler.is_reloading, "cycle_ammo_type() begins reloading selected ammo")

	player.weapon_handler.reload_timer = 0.01
	player.weapon_handler._process(0.05)
	_assert(String(player.weapon_handler.equipped_weapon_data.get("loaded_ammo", "")) == ".45ACP", "_finish_reload() updates loaded_ammo to .45ACP")
	_assert(String(player.weapon_handler.equipped_weapon_data.get("computed_stats", {}).get("ammo_type", "")) == ".45ACP", "_finish_reload() recomputes weapon stats for newly loaded .45ACP")
	_assert(int(player.weapon_handler.equipped_weapon_data.get("current_magazine_ammo", 0)) == 15 and not player.inventory_grid.has_item(".45ACP", 1), "_finish_reload() loads 15x .45ACP without mixing 9mm")

	# Partial mag preserves current caliber (.45ACP) and refuses 9mm
	player.weapon_handler.equipped_weapon_data["current_magazine_ammo"] = 5
	player.equipment["sidearm"]["current_magazine_ammo"] = 5
	player.weapon_handler.preferred_ammo_type = "9mm"
	player.weapon_handler._finish_reload()
	_assert(int(player.weapon_handler.equipped_weapon_data.get("current_magazine_ammo", 0)) == 5 and player.inventory_grid.has_item("9mm", 10), "Partial mag reload refuses mixing 9mm into .45ACP mag")

	# Jam persists on weapon swap and clearing jam grants 0 free rounds
	player.weapon_handler.is_jammed = true
	player.weapon_handler.equipped_weapon_data["is_jammed"] = true
	player.weapon_handler.equipped_weapon_data["current_magazine_ammo"] = 0
	player.equipment["sidearm"]["is_jammed"] = true
	player.equipment["sidearm"]["current_magazine_ammo"] = 0
	player.weapon_handler.switch_weapon_slot("primary1")
	_assert(not player.weapon_handler.is_jammed, "Swapping to clean primary1 does not inherit sidearm jam")
	player.weapon_handler.switch_weapon_slot("sidearm")
	_assert(player.weapon_handler.is_jammed, "Swapping back to jammed sidearm preserves is_jammed=true")

	player.weapon_handler.start_reload()
	player.weapon_handler.reload_timer = 0.01
	player.weapon_handler._process(0.05)
	_assert(not player.weapon_handler.is_jammed and not player.weapon_handler.is_reloading, "Clearing jam completes unjamming timer")
	_assert(int(player.weapon_handler.equipped_weapon_data.get("current_magazine_ammo", -1)) == 0, "Clearing jam does NOT grant a free reload on empty mag")

	player.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------
# 5. Weighted Loot Tables, Stack Splitting & Alias Grid Size
# ------------------------------------------------------------
func _test_weighted_loot_tables() -> void:
	print("-- [P0 Test 5] Weighted Loot Tables, Stack Split & Alias Grid Size --")
	var unique_ids: Dictionary = {}
	for _i in range(600):
		var drop: Array[Dictionary] = ItemDatabase.generate_loot("locked_armory", 1)
		for d in drop:
			unique_ids[String(d.get("id", ""))] = true
	_assert(unique_ids.size() >= 6, "Weighted generate_loot('locked_armory') distributes across tail items (distinct=%d)" % unique_ids.size())

	var bag_res: Array = []
	var ammo_cap: int = int(ItemDatabase.get_item_data("9mm").get("max_stack", 60))
	ItemDatabase._add_to_loot(bag_res, "9mm", ammo_cap * 2 + 15)
	var total_added: int = 0
	var all_within_cap: bool = true
	for entry in bag_res:
		var amt: int = int(entry.get("amount", 0))
		total_added += amt
		if amt > ammo_cap:
			all_within_cap = false
	_assert(total_added == ammo_cap * 2 + 15 and all_within_cap and bag_res.size() == 3, "_add_to_loot() splits 135x 9mm cleanly across max_stack=%d stacks" % ammo_cap)

	_assert(ItemDatabase.get_item_grid_size("짧은 총열") == Vector2i(1, 2), "get_item_grid_size('짧은 총열') resolves alias to Vector2i(1, 2)")

# ------------------------------------------------------------
# 6. Uninsured Death Gear Loss & Starter Refill Prevention
# ------------------------------------------------------------
func _test_insurance_and_no_free_starter_refill() -> void:
	print("-- [P0 Test 6] Uninsured Gear Loss, Insured Recovery & No Starter Refill --")
	var root: Window = get_tree().get_root()
	GameManager.start_new_game({"world_name": "InsTest", "difficulty": "normal"})
	_temp_saves.append(GameManager.current_save_slot)

	GameManager.current_world_data["player"]["insured"] = false
	GameManager.end_raid("kia", [])
	var uninsured_kia_res: Dictionary = GameManager.last_raid_result.duplicate(true)
	await get_tree().process_frame

	var eq_after_kia: Dictionary = GameManager.current_world_data.get("player", {}).get("equipment", {})
	_assert(eq_after_kia.get("primary1", {}).is_empty() and eq_after_kia.get("vest", {}).is_empty(), "Uninsured KIA clears equipped weapon and armor")
	_assert(bool(GameManager.current_world_data["player"].get("equipment_initialized", false)), "Uninsured KIA marks equipment_initialized=true")
	_assert(not bool(uninsured_kia_res.get("insurance_claimed", true)), "Uninsured KIA sets insurance_claimed=false")

	var hideout_post_kia: Control = (load("res://scenes/hideout/hideout.tscn") as PackedScene).instantiate()
	root.add_child(hideout_post_kia)
	await get_tree().process_frame
	_assert(hideout_post_kia.equipment_data.get("primary1", {}).is_empty() and hideout_post_kia.equipment_data.get("sidearm", {}).is_empty(), "Hideout does NOT refill free starter M4/M9 after uninsured death")
	hideout_post_kia.queue_free()
	await get_tree().process_frame

	var blank_player := Node.new()
	blank_player.set_script(null)
	var empty_inv_win: Control = (load("res://scenes/ui/inventory_window.tscn") as PackedScene).instantiate()
	root.add_child(empty_inv_win)
	var p_grid := InventoryGrid.new()
	p_grid.grid_width = 6
	p_grid.grid_height = 5
	root.add_child(p_grid)
	empty_inv_win.setup(null, p_grid, {})
	await get_tree().process_frame
	_assert(empty_inv_win.equipment_data.get("primary1", {}).is_empty() and empty_inv_win.equipment_data.get("backpack", {}).is_empty(), "InventoryWindow.setup() with empty equipment does NOT spawn free starter gear")
	empty_inv_win.queue_free()
	p_grid.queue_free()
	blank_player.free()
	await get_tree().process_frame

	# Insured KIA retains equipped weapon & resets insured flag
	GameManager.current_world_data["player"]["equipment"] = GameManager.create_starter_equipment()
	GameManager.current_world_data["player"]["insured"] = true
	GameManager.end_raid("kia", [])
	var insured_kia_res: Dictionary = GameManager.last_raid_result.duplicate(true)
	await get_tree().process_frame
	var eq_insured: Dictionary = GameManager.current_world_data.get("player", {}).get("equipment", {})
	_assert(not eq_insured.get("primary1", {}).is_empty() and not bool(GameManager.current_world_data["player"].get("insured", true)) and bool(insured_kia_res.get("insurance_claimed", false)), "Insured KIA preserves equipment and consumes insured flag")

# ------------------------------------------------------------
# 7. Raid Timer Unification, Reload Persistence & Unlimited Mode
# ------------------------------------------------------------
func _test_raid_timer_unification_and_unlimited() -> void:
	print("-- [P0 Test 7] Raid Timer Unification, Load Restore & Unlimited Mode --")
	GameManager.start_new_game({"world_name": "TimerTest", "mode": "sandbox", "raid_duration_minutes": 99999.0})
	var timer_slot: String = GameManager.current_save_slot
	_temp_saves.append(timer_slot)

	GameManager.raid_duration_minutes = 12.0
	GameManager.load_game(timer_slot)
	_assert(absf(GameManager.raid_duration_minutes - 99999.0) < 0.01, "load_game() restores raid_duration_minutes from world_settings")

	# Paused tree must not advance timer or trigger MIA
	GameManager.current_state = GameManager.GameState.IN_GAME
	GameManager.is_paused = false
	GameManager.time_elapsed_in_raid = 0.0
	GameManager.raid_duration_minutes = 0.01
	get_tree().paused = true
	GameManager._process(5.0)
	_assert(GameManager.current_state == GameManager.GameState.IN_GAME, "GameManager._process() pauses raid timer when get_tree().paused is true")
	get_tree().paused = false

	# Unlimited timer threshold skips GameManager backup MIA
	GameManager.raid_duration_minutes = 99999.0
	GameManager.time_elapsed_in_raid = 1000000.0
	GameManager._process(1.0)
	_assert(GameManager.current_state == GameManager.GameState.IN_GAME, "GameManager._process() never triggers MIA when raid_duration_minutes >= 90000.0")

	# MainWorld renders unlimited label cleanly
	var root: Window = get_tree().get_root()
	GameManager.current_world_data = _make_test_world_data("sandbox")
	GameManager.current_world_data["world_settings"]["raid_duration_minutes"] = 99999.0
	var world: Node2D = (load("res://scenes/world/main_world.tscn") as PackedScene).instantiate()
	root.add_child(world)
	await get_tree().process_frame
	world._process(0.1)
	_assert(world.raid_timer_label != null and world.raid_timer_label.text == "탈출 시간: 무제한", "MainWorld renders '탈출 시간: 무제한' without countdown for 99999m sandbox")
	world.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------
# 8. Sandbox-Only F1 Tool & Korean/Emoji Font Fixes
# ------------------------------------------------------------
func _test_sandbox_f1_guard_and_font_fallbacks() -> void:
	print("-- [P0 Test 8] Sandbox-Only F1 Cheat Guard & Font System Fallbacks --")
	var root: Window = get_tree().get_root()
	GameManager.last_raid_result.clear()
	GameManager.current_world_data = _make_test_world_data("normal")
	_assert(not GameManager.is_sandbox_mode(), "is_sandbox_mode() is false in normal mode")

	var hideout_norm: Control = (load("res://scenes/hideout/hideout.tscn") as PackedScene).instantiate()
	root.add_child(hideout_norm)
	await get_tree().process_frame
	var sb_btn_hideout: Node = hideout_norm.find_child("SandboxToolBtn", true, false)
	hideout_norm._open_item_spawner()
	var spawner_in_hideout: Node = hideout_norm.find_child("ItemSpawnerWindow", true, false)
	_assert(sb_btn_hideout == null and spawner_in_hideout == null, "Normal Hideout hides SandboxToolBtn and blocks _open_item_spawner()")
	hideout_norm.queue_free()
	await get_tree().process_frame

	var world_norm: Node2D = (load("res://scenes/world/main_world.tscn") as PackedScene).instantiate()
	root.add_child(world_norm)
	await get_tree().process_frame
	world_norm._open_item_spawner()
	var sb_btn_norm: Node = world_norm.find_child("SandboxToolBtn", true, false)
	_assert(sb_btn_norm == null and world_norm.current_spawner_window == null, "Normal MainWorld hides SandboxToolBtn and blocks F1 spawner")
	world_norm.queue_free()
	await get_tree().process_frame

	GameManager.current_world_data = _make_test_world_data("sandbox")
	_assert(GameManager.is_sandbox_mode(), "is_sandbox_mode() is true in sandbox mode")
	var world_sb: Node2D = (load("res://scenes/world/main_world.tscn") as PackedScene).instantiate()
	root.add_child(world_sb)
	await get_tree().process_frame
	var sb_btn_sb: Node = world_sb.find_child("SandboxToolBtn", true, false)
	_assert(sb_btn_sb != null, "Sandbox MainWorld displays UI/SandboxToolBtn")
	world_sb.queue_free()
	await get_tree().process_frame

	# Font system fallback & draw_string fallback_font regression guard
	var reg_font: Font = PixelAssetManager.get_pixel_font_regular()
	_assert(reg_font is FontFile and (reg_font as FontFile).allow_system_fallback, "PixelAssetManager regular font has allow_system_fallback=true")

	var checked_paths: Array[String] = [
		"res://scenes/ui/map_window.gd",
		"res://scenes/world/main_world.gd",
		"res://scenes/entities/player/player_visuals.gd",
		"res://scenes/hideout/components/hideout_workbench.gd",
		"res://scenes/ui/shooting_range_window.gd",
		"res://scenes/ui/hud_tactical_helper.gd"
	]
	for p in checked_paths:
		var f := FileAccess.open(p, FileAccess.READ)
		var src: String = f.get_as_text() if f else ""
		if f:
			f.close()
		var has_bare_draw: bool = src.contains("draw_string(ThemeDB.fallback_font") or src.contains("ThemeDB.fallback_font.get_string_size") or src.contains("var font := ThemeDB.fallback_font") or src.contains("var font = ThemeDB.fallback_font")
		_assert(src != "" and not has_bare_draw, "Patched render script avoids bare ThemeDB.fallback_font (%s)" % p.get_file())

# ------------------------------------------------------------
# 9. Issue #4 Play Feedback Regressions (Ghosting, Quickslots, Auto-Fire, Audio)
# ------------------------------------------------------------
func _test_issue4_play_feedback_regressions() -> void:
	print("-- [P0 Test 9] Issue #4 Play Feedback Regressions --")
	var root: Window = get_tree().get_root()

	# 1. Bug #1: InventoryWindow & Hideout drag preview, hover cell, tooltip, marquee, popup dedupe
	var inv_grid := InventoryGrid.new()
	inv_grid.grid_width = 6
	inv_grid.grid_height = 5
	root.add_child(inv_grid)
	inv_grid.auto_add_item("붕대", 4)

	var inv_win: Control = (load("res://scenes/ui/inventory_window.tscn") as PackedScene).instantiate()
	root.add_child(inv_win)
	inv_win.setup(null, inv_grid, {})
	await get_tree().process_frame

	inv_win._start_drag("grid", inv_grid.items[0], Vector2i(0, 0), "", null, inv_grid)
	inv_win.hovered_grid_cell = Vector2i(1, 1)
	_assert(inv_win.is_dragging and inv_win.drag_preview != null, "InventoryWindow._start_drag creates drag_preview")
	inv_win._end_drag()
	_assert(not inv_win.is_dragging and inv_win.drag_preview == null and inv_win.hovered_grid_cell == Vector2i(-1, -1), "InventoryWindow._end_drag clears drag_preview and resets hovered_grid_cell")

	var orig_bandages: Dictionary = inv_grid.items[0]
	var split_copy: Dictionary = orig_bandages.duplicate(true)
	split_copy["amount"] = 2
	orig_bandages["amount"] = int(orig_bandages.get("amount", 4)) - 2
	inv_win._start_drag("split", split_copy, Vector2i(0, 0), "", null, inv_grid)
	inv_win.drag_data["is_split"] = true
	inv_win.drag_data["split_source_item"] = orig_bandages
	inv_win.drag_data["split_source_grid"] = inv_grid
	inv_win.drag_data["split_amount"] = 2
	if inv_win.tooltip:
		inv_win.tooltip.visible = true
	inv_win._on_close_pressed()
	await get_tree().process_frame
	_assert(inv_grid.get_item_count("붕대") == 4, "InventoryWindow._on_close_pressed restores active split-drag amount without item loss")
	if is_instance_valid(inv_win):
		inv_win.queue_free()
	inv_grid.queue_free()
	await get_tree().process_frame

	GameManager.last_raid_result.clear()
	GameManager.current_world_data = _make_test_world_data()
	var hideout_i4: Control = (load("res://scenes/hideout/hideout.tscn") as PackedScene).instantiate()
	root.add_child(hideout_i4)
	await get_tree().process_frame

	hideout_i4.hovered_player_cell = Vector2i(0, 0)
	if hideout_i4.tooltip:
		hideout_i4.tooltip.visible = true
	hideout_i4.player_grid_control.mouse_exited.emit()
	_assert(hideout_i4.hovered_player_cell == Vector2i(-1, -1) and (hideout_i4.tooltip == null or not hideout_i4.tooltip.visible), "Hideout player_grid_control mouse_exited clears hovered cell and hides tooltip")

	hideout_i4.hovered_stash_cell = Vector2i(1, 1)
	if hideout_i4.tooltip:
		hideout_i4.tooltip.visible = true
	hideout_i4.stash_grid_control.mouse_exited.emit()
	_assert(hideout_i4.hovered_stash_cell == Vector2i(-1, -1) and (hideout_i4.tooltip == null or not hideout_i4.tooltip.visible), "Hideout stash_grid_control mouse_exited clears hovered cell and hides tooltip")

	hideout_i4._is_marquee_selecting = true
	hideout_i4._on_tab_changed(1)
	_assert(not hideout_i4.is_dragging and not hideout_i4._is_marquee_selecting, "Hideout._on_tab_changed clears drag and marquee selection")

	hideout_i4._open_inventory_window()
	hideout_i4._open_inventory_window()
	var inv_script := load("res://scenes/ui/inventory_window.gd")
	var inv_win_count: int = 0
	for ch in hideout_i4.get_children():
		if ch.get_script() == inv_script:
			inv_win_count += 1
	_assert(is_instance_valid(hideout_i4._current_inventory_window) and inv_win_count == 1, "Hideout._open_inventory_window prevents stacking duplicate InventoryWindow instances")
	if is_instance_valid(hideout_i4._current_inventory_window):
		hideout_i4._current_inventory_window.queue_free()
	hideout_i4.queue_free()
	await get_tree().process_frame

	# 2. Bug #2: Food [7] vs Water [8] quickslot separation & HUD 1:1 sync
	GameManager.current_world_data = _make_test_world_data()
	var player: CharacterBody2D = (load("res://scenes/entities/player/player.tscn") as PackedScene).instantiate()
	root.add_child(player)
	await get_tree().process_frame

	player.inventory_grid.clear()
	player.inventory_grid.auto_add_item("생수", 1)
	player.inventory_grid.auto_add_item("식량통조림", 1)

	var found_food: Dictionary = Player.find_quickslot_item(player.inventory_grid, "food").get("item", {})
	var found_water: Dictionary = Player.find_quickslot_item(player.inventory_grid, "water").get("item", {})
	_assert(String(found_food.get("id", "")) == "식량통조림", "find_quickslot_item('food') selects 식량통조림 even when 생수 comes first")
	_assert(String(found_water.get("id", "")) == "생수", "find_quickslot_item('water') selects 생수 separately")

	var world_qs: Node2D = (load("res://scenes/world/main_world.tscn") as PackedScene).instantiate()
	root.add_child(world_qs)
	await get_tree().process_frame
	HudTacticalHelper.update_quickslot_bar(world_qs.quickslot_hbox, player)
	var slot7_btn: Button = world_qs.quickslot_hbox.get_node_or_null("Slot7")
	var slot8_btn: Button = world_qs.quickslot_hbox.get_node_or_null("Slot8")
	var food_disp_name: String = String(ItemDatabase.get_item_data("식량통조림").get("name", "식량통조림"))
	var water_disp_name: String = String(ItemDatabase.get_item_data("생수").get("name", "생수"))
	_assert(slot7_btn != null and slot7_btn.tooltip_text.contains(food_disp_name) and not slot7_btn.tooltip_text.contains(water_disp_name), "Quickslot Slot7 displays food tooltip without mixing water")
	_assert(slot8_btn != null and slot8_btn.tooltip_text.contains(water_disp_name), "Quickslot Slot8 displays water tooltip")
	world_qs.queue_free()
	await get_tree().process_frame

	player.hunger = 50.0
	player.thirst = 50.0
	player._use_quickslot_item("food")
	_assert(player.is_channeling and player.channel_item_name.contains(food_disp_name), "Quickslot [7] starts channeling 식량통조림")
	player.complete_channeling()
	_assert(player.hunger > 50.0 and not player.inventory_grid.has_item("식량통조림", 1) and player.inventory_grid.has_item("생수", 1), "Quickslot [7] restores hunger and leaves 생수 untouched")

	player._use_quickslot_item("water")
	_assert(player.is_channeling and player.channel_item_name.contains(water_disp_name), "Quickslot [8] starts channeling 생수")
	player.complete_channeling()
	_assert(player.thirst > 50.0 and not player.inventory_grid.has_item("생수", 1), "Quickslot [8] restores thirst and consumes 생수")

	# 3. Bug #3: Reliable automatic fire across WeaponPartsDatabase, ShootingRangeWindow, WeaponHandler
	var empty_rec := WeaponPartsDatabase.compute_weapon_from_dict({"id": "M4_리시버", "receiver": ""})
	_assert(String(empty_rec.get("computed_stats", {}).get("fire_mode", "")) == "auto" and int(empty_rec.get("computed_stats", {}).get("rpm", 0)) == 360, "compute_weapon_from_dict resolves empty receiver string to id (M4_리시버)")

	var legacy_m4 := {"id": "M4_리시버", "parts": {}, "computed_stats": {"rpm": 135}}
	var legacy_ak := {"id": "AK_리시버", "parts": {}, "computed_stats": {"rpm": 110}}
	var legacy_mp5 := {"id": "MP5_리시버", "parts": {}, "computed_stats": {}}
	_assert(WeaponPartsDatabase.is_automatic_weapon_dict(legacy_m4) and WeaponPartsDatabase.is_automatic_weapon_dict(legacy_ak) and WeaponPartsDatabase.is_automatic_weapon_dict(legacy_mp5), "is_automatic_weapon_dict detects auto receivers despite stale legacy computed_stats")

	var srw_script := load("res://scenes/ui/shooting_range_window.gd") as GDScript
	var srw: Control = srw_script.new()
	root.add_child(srw)
	await get_tree().process_frame
	srw.setup(legacy_m4)
	_assert(String(srw.computed_stats.get("fire_mode", "")) == "auto" and int(srw.computed_stats.get("rpm", 0)) == 360, "ShootingRangeWindow.setup recomputes stale M4 stats to fire_mode=auto and rpm=360")
	srw.queue_free()
	await get_tree().process_frame

	var prev_scene: Node = get_tree().current_scene
	var fire_host := Node2D.new()
	root.add_child(fire_host)
	get_tree().current_scene = fire_host
	get_tree().paused = false
	player.hp = 100.0
	player.ui_input_blocked = false
	var auto_m4: Dictionary = WeaponPartsDatabase.create_default_weapon("M4_리시버")
	auto_m4["current_magazine_ammo"] = 30
	auto_m4["durability"] = 100.0
	auto_m4["max_durability"] = 100.0
	player.equipment["primary1"] = auto_m4
	player.weapon_handler.equipment = player.equipment
	player.weapon_handler.switch_weapon_slot("primary1")
	player.weapon_handler.attack_cooldown_timer = 0.0
	player.weapon_handler.is_reloading = false
	player.weapon_handler.is_jammed = false

	Input.action_press("attack")
	player.weapon_handler._process(0.01)
	player.weapon_handler._process(0.20)
	player.weapon_handler._process(0.20)
	Input.action_release("attack")

	var ammo_after_burst: int = int(player.weapon_handler.equipped_weapon_data.get("current_magazine_ammo", 30))
	_assert(ammo_after_burst <= 27, "WeaponHandler auto-fire fires consecutive shots while trigger is held (ammo=%d)" % ammo_after_burst)
	player.weapon_handler._process(0.25)
	var ammo_after_release: int = int(player.weapon_handler.equipped_weapon_data.get("current_magazine_ammo", 30))
	_assert(ammo_after_release == ammo_after_burst and not player.weapon_handler._trigger_held, "WeaponHandler stops firing cleanly after trigger release")

	get_tree().current_scene = prev_scene if is_instance_valid(prev_scene) else null
	fire_host.queue_free()
	player.queue_free()
	await get_tree().process_frame

	# 4. Bug #4: Audio buses, softened SFX headroom/waveform peak, SettingsWindow sync
	var sfx_bus_idx: int = AudioServer.get_bus_index("SFX")
	var bgm_bus_idx: int = AudioServer.get_bus_index("BGM")
	_assert(sfx_bus_idx != -1 and bgm_bus_idx != -1, "AudioServer registers both SFX and BGM buses")
	_assert(SoundManager._players.size() > 0 and SoundManager._players[0].bus == &"SFX" and SoundManager.SFX_BASE_GAIN_DB <= -6.0, "SoundManager routes players to SFX bus with attenuated base gain")

	var max_peaks_ok: bool = true
	for sname in ["hit_ranged", "hit_melee", "explosion", "dry_fire"]:
		var wav: AudioStreamWAV = SoundManager.get_sound(sname)
		var peak: float = 0.0
		if wav and wav.data.size() >= 2:
			for byte_i in range(0, wav.data.size() - 1, 2):
				var amp: float = absf(float(wav.data.decode_s16(byte_i))) / 32767.0
				if amp > peak:
					peak = amp
		if peak <= 0.001 or peak > 0.25:
			max_peaks_ok = false
	_assert(max_peaks_ok, "Procedural SFX PCM peaks stay within soft headroom (0.001 < peak <= 0.25)")

	var prev_master: float = GameSettings.master_volume
	var prev_bgm: float = GameSettings.bgm_volume
	var prev_sfx: float = GameSettings.sfx_volume
	var settings_existed: bool = FileAccess.file_exists(GameSettings.SETTINGS_FILE_PATH)
	var prev_settings_raw: String = ""
	if settings_existed:
		var rf := FileAccess.open(GameSettings.SETTINGS_FILE_PATH, FileAccess.READ)
		if rf:
			prev_settings_raw = rf.get_as_text()
			rf.close()

	GameSettings.sfx_volume = 0.35
	GameSettings.apply_audio_settings()
	var sw: Control = (load("res://scenes/ui/settings_window.tscn") as PackedScene).instantiate()
	root.add_child(sw)
	await get_tree().process_frame
	_assert(absf(sw.sfx_vol.value - 0.35) < 0.01, "SettingsWindow initializes SFXVol slider from GameSettings")
	sw.sfx_vol.value = 0.25
	var sfx_db_after: float = AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX"))
	_assert(absf(GameSettings.sfx_volume - 0.25) < 0.01 and absf(sfx_db_after - linear_to_db(0.25)) < 0.2, "SettingsWindow volume change updates GameSettings and SFX bus dB")
	sw.queue_free()
	await get_tree().process_frame

	GameSettings.master_volume = prev_master
	GameSettings.bgm_volume = prev_bgm
	GameSettings.sfx_volume = prev_sfx
	GameSettings.apply_audio_settings()
	if settings_existed:
		var wf := FileAccess.open(GameSettings.SETTINGS_FILE_PATH, FileAccess.WRITE)
		if wf:
			wf.store_string(prev_settings_raw)
			wf.close()
	elif FileAccess.file_exists(GameSettings.SETTINGS_FILE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.SETTINGS_FILE_PATH))

# ------------------------------------------------------------
# 10. Issue #5 (26.11.23 minor fixes) Regression Suite
# ------------------------------------------------------------
func _test_issue5_minor_fixes_regressions() -> void:
	print("-- [P0 Test 10] Issue #5 (26.11.23 minor fixes) Regressions --")
	var root: Window = get_tree().get_root()

	# 1. Exterior building doors & south facade excluded from roof tiles
	var wg_script := load("res://scenes/world/world_generator.gd") as GDScript
	var wg: RefCounted = wg_script.new(12345)
	var found_ext_door_uncovered := false
	for cy in range(-4, 5):
		for cx in range(-4, 5):
			var cdata: Dictionary = wg.generate_chunk(Vector2i(cx, cy))
			var objs: Array = cdata.get("objects", [])
			var roofs: Array = cdata.get("roofs", [])
			var ins: PackedByteArray = cdata.get("inside_mask", PackedByteArray())
			for idx in range(objs.size()):
				var obj_v: Vector2i = objs[idx] if objs[idx] is Vector2i else Vector2i(-1, -1)
				if idx < ins.size() and int(ins[idx]) == 1 and TileManager.is_door_closed(obj_v):
					if roofs[idx] != TileManager.TILE_ROOF:
						found_ext_door_uncovered = true
					else:
						found_ext_door_uncovered = false
						break
			if found_ext_door_uncovered:
				break
		if found_ext_door_uncovered:
			break
	_assert(found_ext_door_uncovered, "Issue#5 #1: exterior building doors are not covered by roofs")

	# 2. Immediate DeathOverlay & low-HP vignette strength curve
	var pp_script := load("res://graphics/post_process_controller.gd") as GDScript
	var val_full: float = float(pp_script.compute_low_hp_effect_strength(1.0, 0.0))
	var val_mid: float = float(pp_script.compute_low_hp_effect_strength(0.30, 0.0))
	var val_crit: float = float(pp_script.compute_low_hp_effect_strength(0.08, 0.0))
	_assert(is_zero_approx(val_full) and val_mid > 0.0 and val_crit > val_mid, "Issue#5 #2: low-HP perimeter effect scales up as HP drops (mid=%.2f, crit=%.2f)" % [val_mid, val_crit])

	var hud_host := Control.new()
	root.add_child(hud_host)
	var d_overlay: Control = HudTacticalHelper.show_death_overlay(hud_host)
	_assert(d_overlay != null and d_overlay.name == "DeathOverlay" and d_overlay.visible, "Issue#5 #2: HudTacticalHelper.show_death_overlay() creates visible DeathOverlay immediately")
	hud_host.queue_free()
	await get_tree().process_frame

	# 3. Player local ShaderMaterial + visual reset + dead-player damage guard
	var p_scene := load("res://scenes/entities/player/player.tscn") as PackedScene
	var p: CharacterBody2D = p_scene.instantiate() as CharacterBody2D
	root.add_child(p)
	await get_tree().process_frame
	var p_vis: Node2D = p.get_node_or_null("Visuals") as Node2D
	var p_mat: ShaderMaterial = p_vis.material as ShaderMaterial if p_vis else null
	_assert(p_mat != null and p_mat.resource_local_to_scene, "Issue#5 #3: Player Visuals ShaderMaterial has resource_local_to_scene=true")
	if p_mat and p_vis:
		p_mat.set_shader_parameter("flash_modifier", 1.0)
		p_vis.reset_visual_state()
		var flash_after: float = float(p_mat.get_shader_parameter("flash_modifier"))
		_assert(is_zero_approx(flash_after), "Issue#5 #3: reset_visual_state() clears stuck red flash_modifier")
	p.hp = 0.0
	p._is_dying = true
	if p_mat:
		p_mat.set_shader_parameter("flash_modifier", 0.0)
	p._on_player_damaged(25.0, "test")
	var flash_dead: float = float(p_mat.get_shader_parameter("flash_modifier")) if p_mat else 0.0
	_assert(is_zero_approx(flash_dead), "Issue#5 #3: dead player ignores subsequent damage and does not trigger red flash")
	p.queue_free()
	await get_tree().process_frame

	# 4 & 5. VitalsPanel below QuickslotBar + vertical StatusBadgesContainer + cure tooltips
	for scene_path in ["res://scenes/world/main_world.tscn", "res://scenes/interior/building_interior_scene.tscn"]:
		var packed := load(scene_path) as PackedScene
		var inst: Node = packed.instantiate()
		var qbar := inst.get_node_or_null("UI/HUD/QuickslotBar") as Control
		var vpanel := inst.get_node_or_null("UI/HUD/VitalsPanel") as Control
		var st_box := inst.get_node_or_null("UI/HUD/Panel/VBox/StatusBadgesContainer") as VBoxContainer
		var panel := inst.get_node_or_null("UI/HUD/Panel") as PanelContainer
		var qbar_above_ok: bool = (qbar == null or vpanel.offset_top > qbar.offset_top)
		_assert(vpanel != null and vpanel.offset_top >= -68.0 and qbar_above_ok and st_box != null, "Issue#5 #4: %s places VitalsPanel below QuickslotBar and uses vertical StatusBadgesContainer" % scene_path.get_file())
		var bleed := inst.get_node_or_null("UI/HUD/Panel/VBox/StatusBadgesContainer/BleedBadge") as PanelContainer
		var fracture := inst.get_node_or_null("UI/HUD/Panel/VBox/StatusBadgesContainer/FractureBadge") as PanelContainer
		var biohazard := inst.get_node_or_null("UI/HUD/Panel/VBox/StatusBadgesContainer/BiohazardBadge") as PanelContainer
		HudTacticalHelper.style_vitals_and_status_containers(panel, vpanel)
		HudTacticalHelper.style_status_badges([bleed, fracture, biohazard])
		_assert(bleed != null and bleed.mouse_filter == Control.MOUSE_FILTER_STOP and bleed.tooltip_text.contains("해결") and bleed.tooltip_text.contains("붕대") and biohazard != null and biohazard.tooltip_text.contains("치료"), "Issue#5 #5: %s status badges have hover cure tooltips" % scene_path.get_file())
		inst.free()
	_assert(HudTacticalHelper.STATUS_BADGE_META.has("BleedBadge") and HudTacticalHelper.STATUS_BADGE_META.has("PainkillerBadge"), "Issue#5 #5: STATUS_BADGE_META registers status effect cure metadata")

	# 6. Stock firearm loot helper vs rare modded guns & preserved default preset
	var stock_ak: Dictionary = WeaponPartsDatabase.create_stock_weapon("AK_리시버")
	var loot_stock: Dictionary = WeaponPartsDatabase.create_loot_weapon("AK_리시버", 0.0)
	var loot_mod: Dictionary = WeaponPartsDatabase.create_loot_weapon("AK_리시버", 1.0)
	var mp5_def: Dictionary = WeaponPartsDatabase.create_default_weapon("MP5_리시버")
	var loot_mod_parts: Dictionary = loot_mod.get("parts", {})
	_assert((stock_ak.get("parts", {}) as Dictionary).is_empty() and (loot_stock.get("parts", {}) as Dictionary).is_empty(), "Issue#5 #6: create_stock_weapon and modded_chance=0.0 produce unmodded stock receivers")
	_assert(not loot_mod_parts.is_empty() and loot_mod_parts.size() <= 2 and not (mp5_def.get("parts", {}) as Dictionary).is_empty(), "Issue#5 #6: modded_chance=1.0 attaches 1..2 parts while create_default_weapon retains preset parts")

	# 7. Dual movement modes (screen-axis vs aim-relative) & SettingsWindow toggle
	var dir_screen: Vector2 = Player.compute_movement_direction(Vector2(0.0, -1.0), 0.0, 0)
	var dir_aim_fwd: Vector2 = Player.compute_movement_direction(Vector2(0.0, -1.0), 0.0, 1)
	var dir_aim_right: Vector2 = Player.compute_movement_direction(Vector2(1.0, 0.0), 0.0, 1)
	_assert(dir_screen.is_equal_approx(Vector2(0.0, -1.0)) and dir_aim_fwd.is_equal_approx(Vector2(1.0, 0.0)) and dir_aim_right.is_equal_approx(Vector2(0.0, 1.0)), "Issue#5 #7: compute_movement_direction switches between screen-axis and cursor-relative WASD")

	var prev_move_mode: int = GameSettings.movement_mode
	var s_existed: bool = FileAccess.file_exists(GameSettings.SETTINGS_FILE_PATH)
	var s_prev_raw: String = ""
	if s_existed:
		var rf := FileAccess.open(GameSettings.SETTINGS_FILE_PATH, FileAccess.READ)
		if rf:
			s_prev_raw = rf.get_as_text()
			rf.close()
	var sw: Control = (load("res://scenes/ui/settings_window.tscn") as PackedScene).instantiate() as Control
	root.add_child(sw)
	await get_tree().process_frame
	var mm_opt: OptionButton = sw.get("movement_mode_opt") as OptionButton
	_assert(mm_opt != null and mm_opt.item_count == 2, "Issue#5 #7: SettingsWindow provides 2 movement mode options")
	if mm_opt:
		sw._on_movement_mode_selected(1)
	_assert(GameSettings.movement_mode == 1, "Issue#5 #7: Selecting mode 1 updates GameSettings.movement_mode")
	sw.queue_free()
	await get_tree().process_frame
	GameSettings.movement_mode = prev_move_mode
	if s_existed:
		var wf := FileAccess.open(GameSettings.SETTINGS_FILE_PATH, FileAccess.WRITE)
		if wf:
			wf.store_string(s_prev_raw)
			wf.close()
	elif FileAccess.file_exists(GameSettings.SETTINGS_FILE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.SETTINGS_FILE_PATH))

	# 8. Corpse separate equipment slots + Tarkov progressive backpack search
	var fake_scene_script := GDScript.new()
	fake_scene_script.source_code = "extends Node2D\nvar container_inventories: Dictionary = {}\nvar container_titles: Dictionary = {}\n"
	fake_scene_script.reload()
	var c_host := Node2D.new()
	c_host.set_script(fake_scene_script)
	root.add_child(c_host)
	var prev_sc: Node = get_tree().current_scene
	get_tree().current_scene = c_host

	var e_scene := load("res://scenes/entities/enemies/enemy.tscn") as PackedScene
	var raider: CharacterBody2D = e_scene.instantiate() as CharacterBody2D
	raider.enemy_type = 4 # EnemyType.RAIDER
	c_host.add_child(raider)
	await get_tree().process_frame
	var test_drops: Array = [
		{"id": "AK_리시버", "amount": 1},
		{"id": "2레벨_헬멧", "amount": 1},
		{"id": "2레벨_방탄복", "amount": 1},
		{"id": "Scav 인식표", "amount": 1},
		{"id": "붕대", "amount": 1}
	]
	raider._spawn_corpse_loot_box(test_drops)
	await get_tree().process_frame
	await get_tree().process_frame

	var corpse_keys: Array = c_host.container_inventories.keys()
	_assert(corpse_keys.size() == 1, "Issue#5 #8: Raider _spawn_corpse_loot_box registers 1 corpse Inventory")
	var c_inv: Inventory = c_host.container_inventories[corpse_keys[0]] as Inventory
	var c_eq_raw = c_inv.get_meta("corpse_equipment", {})
	var c_eq: Dictionary = c_eq_raw if c_eq_raw is Dictionary else {}
	var bp_slot: Dictionary = c_eq.get("backpack", {}) if (c_eq.get("backpack") is Dictionary) else {}
	var bp_inner: Array = bp_slot.get("inner_items", []) if (bp_slot.get("inner_items") is Array) else []
	_assert(bool(c_inv.get_meta("is_corpse", false)) and str((c_eq.get("primary1", {}) as Dictionary).get("id", "")) == "AK_리시버" and str((c_eq.get("helmet", {}) as Dictionary).get("id", "")) == "2레벨_헬멧" and str((c_eq.get("vest", {}) as Dictionary).get("id", "")) == "2레벨_방탄복", "Issue#5 #8: Corpse separates primary weapon, helmet, and vest from bag")
	_assert(not bp_slot.is_empty() and bp_inner.size() == 2 and bool((bp_inner[0] as Dictionary).get("unsearched", false)), "Issue#5 #8: Bag items are packed into corpse backpack and marked unsearched=true")

	var popup_win := ContainerPopupWindow.new()
	root.add_child(popup_win)
	popup_win.setup(bp_slot, null, null)
	_assert(popup_win.has_unsearched_items() and popup_win.get_unsearched_items().size() == 2, "Issue#5 #8: ContainerPopupWindow starts with 2 unsearched items")
	var revealed1: Dictionary = popup_win.reveal_next_unsearched_item()
	_assert(not revealed1.is_empty() and popup_win.get_unsearched_items().size() == 1, "Issue#5 #8: Progressive reveal reveals strictly 1 item at a time")
	var revealed2: Dictionary = popup_win.reveal_next_unsearched_item()
	_assert(not revealed2.is_empty() and not popup_win.has_unsearched_items(), "Issue#5 #8: Second reveal completes backpack search cleanly")
	var synced_inner: Array = bp_slot.get("inner_items", []) if (bp_slot.get("inner_items") is Array) else []
	_assert(synced_inner.size() == 2 and not ContainerPopupWindow.is_item_unsearched(synced_inner[0]), "Issue#5 #8: Revealed state syncs back to corpse backpack container_item")

	popup_win.queue_free()
	get_tree().current_scene = prev_sc if is_instance_valid(prev_sc) else null
	c_host.queue_free()
	await get_tree().process_frame

	# 9. Boss range tuning, telegraph & Boss HUD warning bar
	var boss: CharacterBody2D = e_scene.instantiate() as CharacterBody2D
	boss.enemy_type = 5 # EnemyType.BOSS
	root.add_child(boss)
	await get_tree().process_frame
	_assert(is_equal_approx(float(boss.detection_radius), 290.0) and is_equal_approx(float(boss.attack_radius), 225.0) and float(boss.BOSS_TELEGRAPH_DURATION) > 0.0, "Issue#5 #9: Boss detection=290, attack=225, and telegraph duration > 0")
	var bhud_host := Control.new()
	root.add_child(bhud_host)
	var b_widgets: Dictionary = HudTacticalHelper.ensure_boss_hud_widgets(bhud_host)
	boss.global_position = Vector2(900.0, 0.0)
	var st_far: Dictionary = HudTacticalHelper.update_boss_hud(b_widgets, boss, Vector2.ZERO)
	boss.global_position = Vector2(520.0, 0.0)
	var st_warn: Dictionary = HudTacticalHelper.update_boss_hud(b_widgets, boss, Vector2.ZERO)
	boss.global_position = Vector2(220.0, 0.0)
	boss.boss_telegraph_timer = 0.4
	var st_danger: Dictionary = HudTacticalHelper.update_boss_hud(b_widgets, boss, Vector2.ZERO)
	_assert(not bool(st_far["visible"]) and bool(st_warn["visible"]) and not bool(st_warn["in_danger"]) and bool(st_danger["in_danger"]) and bool(st_danger["telegraphing"]), "Issue#5 #9: Boss HUD shows wide warning (520m), danger (220m), and lock-on telegraph state")
	bhud_host.queue_free()
	boss.queue_free()
	await get_tree().process_frame

	# 10. Cumulative Map Fog of War & reset on end_raid()
	GameManager.reset_raid_map_fog()
	GameManager.reveal_map_fog_at(Vector2(0.0, 0.0))
	_assert(GameManager.is_world_pos_explored(Vector2(100.0, 100.0)) and not GameManager.is_world_pos_explored(Vector2(2000.0, 2000.0)), "Issue#5 #10: Fog of War reveals local radius while keeping distant terrain unexplored")
	var mw_scene := load("res://scenes/ui/map_window.tscn") as PackedScene
	var mw: Control = mw_scene.instantiate() as Control
	root.add_child(mw)
	mw.setup(Vector2(1500.0, 0.0), 0.0, [], "도심")
	await get_tree().process_frame
	_assert(mw.is_point_revealed(Vector2(100.0, 100.0)) and not mw.is_point_in_live_sight(Vector2(100.0, 100.0)), "Issue#5 #10: MapWindow preserves previously visited terrain cumulatively outside live sight radius")
	mw.queue_free()
	GameManager.reset_raid_map_fog()
	_assert(not GameManager.is_world_pos_explored(Vector2(100.0, 100.0)), "Issue#5 #10: reset_raid_map_fog clears explored cells")
	await get_tree().process_frame

# ------------------------------------------------------------
# 10B. GitHub Issue #6 (26-11-23 minor fixes) Regressions
# ------------------------------------------------------------
func _test_issue6_features_regressions() -> void:
	print("-- [P0 Test 9B] GitHub Issue #6 Features (All 9 Stages) --")
	var root: Window = get_tree().get_root()

	# Stage 1: Rock / prop non-square sprite-fitted collision & occluder polygon
	var ts: TileSet = TileManager.get_tileset()
	var atlas_src: TileSetAtlasSource = ts.get_source(0) as TileSetAtlasSource
	var rock_td: TileData = atlas_src.get_tile_data(TileManager.OBJ_ROCK, 0) if atlas_src else null
	var rock_col: PackedVector2Array = rock_td.get_collision_polygon_points(0, 0) if (rock_td and rock_td.get_collision_polygons_count(0) > 0) else PackedVector2Array()
	var rock_occ: OccluderPolygon2D = rock_td.get_occluder_polygon(0, 0) if rock_td else null
	var is_non_square: bool = rock_col.size() >= 4 and not rock_col[0].is_equal_approx(Vector2(-16.0, -16.0))
	_assert(is_non_square and rock_occ != null and rock_occ.polygon.size() >= 4, "Issue#6 Stage1: OBJ_ROCK uses sprite-fitted non-square collision & occluder polygon")

	# Stage 2: Player/Enemy physics layer separation & soft separation
	var p_inst: CharacterBody2D = (load("res://scenes/entities/player/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	var e_scene_6: PackedScene = load("res://scenes/entities/enemies/enemy.tscn") as PackedScene
	var e1: CharacterBody2D = e_scene_6.instantiate() as CharacterBody2D
	var e2: CharacterBody2D = e_scene_6.instantiate() as CharacterBody2D
	var b_inst: Node2D = (load("res://scenes/entities/projectiles/bullet.tscn") as PackedScene).instantiate() as Node2D
	e1.position = Vector2(100.0, 100.0)
	e2.position = Vector2(108.0, 100.0)
	root.add_child(p_inst)
	root.add_child(e1)
	root.add_child(e2)
	root.add_child(b_inst)
	await get_tree().process_frame
	var sep_vec: Vector2 = e1.compute_soft_separation(24.0, 54.0)
	_assert(p_inst.collision_layer == 2 and p_inst.collision_mask == 1 and e1.collision_layer == 4 and e1.collision_mask == 1 and int(b_inst.get("collision_mask")) == 7, "Issue#6 Stage2: Player(2/1), Enemy(4/1), Bullet(mask=7) layers avoid character blocking")
	_assert(sep_vec.x < -1.0, "Issue#6 Stage2: Enemy.compute_soft_separation() pushes overlapping enemies gently apart")
	p_inst.queue_free()
	e1.queue_free()
	e2.queue_free()
	b_inst.queue_free()
	await get_tree().process_frame

	# Stage 3: FleaMarket 12 slots & batch listing
	_assert(FleaMarket.MAX_PLAYER_LISTINGS == 12, "Issue#6 Stage3: FleaMarket.MAX_PLAYER_LISTINGS == 12")
	var saved_listings: Array = FleaMarket.player_listings.duplicate(true)
	FleaMarket.player_listings.clear()
	var batch_res: Dictionary = FleaMarket.register_items_batch([
		{"item_name": "붕대", "count": 1, "price": 500},
		{"item_name": "고철", "count": 2, "price": 800},
		{"item_name": "생수", "count": 1, "price": 400},
		{"item_name": "못", "count": 3, "price": 600}
	])
	_assert(int(batch_res.get("registered", 0)) == 4 and FleaMarket.player_listings.size() == 4, "Issue#6 Stage3: FleaMarket.register_items_batch registers >3 bulk listings cleanly")
	FleaMarket.player_listings = saved_listings

	# Stage 4: Distinct procedural SFX keys
	var sfx_ok: bool = true
	for k in ["footstep_sprint", "footstep_crouch", "door_open", "door_close", "window_break", "manhole_open", "repair_hammer", "car_engine_start", "car_crash", "car_horn"]:
		if SoundManager.get_sound(k) == null:
			sfx_ok = false
			break
	_assert(sfx_ok, "Issue#6 Stage4: SoundManager generates all new distinct procedural SFX keys")

	# Stage 5: Rusted abandoned car overlay
	var car_inst: StaticBody2D = (load("res://scenes/world/objects/car.tscn") as PackedScene).instantiate() as StaticBody2D
	car_inst.position = Vector2(320.0, 240.0)
	root.add_child(car_inst)
	await get_tree().process_frame
	var r_spots: Array = car_inst.get("_rust_spots")
	_assert(r_spots is Array and r_spots.size() >= 4, "Issue#6 Stage5: Abandoned car generates deterministic rust overlay spots")
	car_inst.queue_free()
	await get_tree().process_frame

	# Stage 6: Character appearance sanitization & customization panel
	var app_bad: Dictionary = GameManager.sanitize_appearance({"gender": "invalid", "skin_idx": 99, "hair_style": -2, "hair_color": 99, "outfit_color": 3})
	var app_fem: Dictionary = GameManager.sanitize_appearance({"gender": "female", "skin_idx": 2, "hair_style": 3, "hair_color": 2, "outfit_color": 1})
	_assert(String(app_bad.get("gender", "")) == "male" and int(app_bad.get("skin_idx", -1)) == GameManager.APPEARANCE_SKIN_TONES.size() - 1 and String(app_fem.get("gender", "")) == "female", "Issue#6 Stage6: GameManager.sanitize_appearance clamps and preserves male/female presets")
	var cust_script: Script = load("res://scenes/ui/character_customizer_panel.gd") as Script
	var cust_panel: Control = cust_script.new() as Control
	root.add_child(cust_panel)
	await get_tree().process_frame
	cust_panel.call("set_appearance", app_fem)
	var got_app: Dictionary = cust_panel.call("get_appearance") as Dictionary
	_assert(String(got_app.get("gender", "")) == "female", "Issue#6 Stage6: CharacterCustomizerPanel reflects and preserves customizer appearance")
	cust_panel.queue_free()
	await get_tree().process_frame

	# Stage 7: Manhole -> Underground Sewer Interior generation
	var sewer_data: Dictionary = BuildingInterior.generate_interior("sewer", 12345)
	_assert(bool(sewer_data.get("is_sewer", false)) and int(sewer_data.get("width", 0)) == 28 and (sewer_data.get("furnitures", []) as Array).size() >= 4, "Issue#6 Stage7: BuildingInterior.generate_interior('sewer') builds 28-wide sewer dungeon with loot containers")

	# Stage 8: DrivableCar, fuel item, refuel, repair & roadkill damage
	var dcar_script: Script = load("res://scenes/world/objects/drivable_car.gd") as Script
	var fuel_item: Dictionary = ItemDatabase.get_item_data("연료통")
	_assert(not fuel_item.is_empty() and is_equal_approx(float(dcar_script.call("compute_roadkill_damage", 50.0)), 0.0) and float(dcar_script.call("compute_roadkill_damage", 260.0)) >= 80.0, "Issue#6 Stage8: Fuel canister registered and DrivableCar.compute_roadkill_damage scales with speed")
	var dcar: CharacterBody2D = dcar_script.new() as CharacterBody2D
	dcar.position = Vector2(200.0, 200.0)
	root.add_child(dcar)
	await get_tree().process_frame
	dcar.set("fuel", 40.0)
	dcar.set("hp", 120.0)
	var added_f: float = float(dcar.call("refuel", 40.0))
	var added_h: float = float(dcar.call("repair_hull", 50.0))
	var hl_state: bool = bool(dcar.call("toggle_headlights"))
	var dummy_p: CharacterBody2D = (load("res://scenes/entities/player/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	root.add_child(dummy_p)
	await get_tree().process_frame
	var boarded: bool = bool(dcar.call("try_board", dummy_p))
	_assert(boarded and dummy_p.get("active_vehicle") == dcar and is_equal_approx(added_f, 40.0) and is_equal_approx(added_h, 50.0) and hl_state, "Issue#6 Stage8: DrivableCar supports boarding, refuel(+40), repair(+50), and headlights")
	dcar.call("dismount")
	_assert(dcar.get("driver") == null and dummy_p.get("active_vehicle") == null, "Issue#6 Stage8: DrivableCar.dismount clears active_vehicle cleanly")
	dcar.queue_free()
	dummy_p.queue_free()
	await get_tree().process_frame

	# Stage 9: Shelter Defense (3-day cadence, repair, upgrades, interior map)
	var dw_data: Dictionary = _make_test_world_data("normal")
	dw_data["current_day"] = 1
	dw_data["player"]["rubles"] = 50000
	var d_pgrid := InventoryGrid.new()
	d_pgrid.grid_width = 6
	d_pgrid.grid_height = 5
	root.add_child(d_pgrid)
	d_pgrid.auto_add_item("나무", 10)
	d_pgrid.auto_add_item("못", 10)
	d_pgrid.auto_add_item("고철", 10)
	d_pgrid.auto_add_item("폐전선", 6)
	_assert(not HideoutProgression.is_shelter_raid_due(dw_data) and HideoutProgression.get_days_until_next_raid(dw_data) == 2, "Issue#6 Stage9: Day 1 is not raid-due (D-2 remaining)")
	dw_data["current_day"] = 3
	_assert(HideoutProgression.is_shelter_raid_due(dw_data), "Issue#6 Stage9: Day 3 triggers shelter raid due state")
	var up_bar: Dictionary = HideoutProgression.try_upgrade_defense("barricade", dw_data, d_pgrid, null)
	var up_trp: Dictionary = HideoutProgression.try_upgrade_defense("security_traps", dw_data, d_pgrid, null)
	_assert(bool(up_bar.get("ok", false)) and bool(up_trp.get("ok", false)) and is_equal_approx(HideoutProgression.get_shelter_max_integrity(dw_data), 130.0), "Issue#6 Stage9: Defense upgrades raise max_integrity to 130 and unlock security traps")
	var pen_res: Dictionary = HideoutProgression.apply_unattended_raid_penalty(dw_data)
	_assert(float(pen_res.get("damage", 0.0)) > 0.0 and not HideoutProgression.is_shelter_raid_due(dw_data), "Issue#6 Stage9: Unattended raid penalty damages integrity and resets 3-day cooldown")
	var rep_res: Dictionary = HideoutProgression.try_repair_shelter(dw_data, d_pgrid, null)
	_assert(bool(rep_res.get("ok", false)) and is_equal_approx(float(dw_data["hideout"]["shelter_defense"]["integrity"]), 130.0), "Issue#6 Stage9: try_repair_shelter restores shelter integrity back to max")
	var def_map: Dictionary = BuildingInterior.generate_interior("shelter_defense", 777, {"trap_level": 1, "trap_count": 2})
	_assert(bool(def_map.get("is_shelter_defense", false)) and (def_map.get("trap_zones", []) as Array).size() == 2 and (def_map.get("breach_spawns", []) as Array).size() == 4, "Issue#6 Stage9: BuildingInterior.generate_interior('shelter_defense') builds 4 breach lanes and 2 trap zones")
	d_pgrid.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------
# 10C. Playtest TC-01 ~ TC-08 Bugfix Regressions
# ------------------------------------------------------------
func _test_playtest_tc01_to_tc08_fixes() -> void:
	print("-- [P0 Test 9C] Playtest TC-01 ~ TC-08 Bugfix Regressions --")
	var root: Window = get_tree().get_root()
	var orig_win_size: Vector2i = root.size

	# 1. TC-03 (FAIL-1): ExtractionZone collision_mask detects Player (layer=2)
	var ez: Area2D = (load("res://scenes/world/extraction_zone.tscn") as PackedScene).instantiate() as Area2D
	var p_ez: CharacterBody2D = (load("res://scenes/entities/player/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	ez.position = Vector2(600.0, 400.0)
	p_ez.position = Vector2(610.0, 400.0)
	root.add_child(ez)
	root.add_child(p_ez)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	_assert(ez.collision_mask == 3 and (ez.collision_mask & p_ez.collision_layer) != 0 and bool(ez.get("player_inside")), "TC-03 FAIL-1: ExtractionZone(mask=3) detects Player(layer=2) and starts extraction")
	ez.queue_free()
	p_ez.queue_free()
	await get_tree().process_frame

	# 2. TC-04: footstep_grass SFX audible RMS without clipping
	var grass_wav: AudioStreamWAV = SoundManager.get_sound("footstep_grass")
	var g_rms: float = 0.0
	var g_peak: float = 0.0
	if grass_wav and grass_wav.data.size() >= 2:
		var samples: int = grass_wav.data.size() / 2
		var sum_sq: float = 0.0
		for si in range(samples):
			var sv: float = float(grass_wav.data.decode_s16(si * 2)) / 32767.0
			sum_sq += sv * sv
			g_peak = maxf(g_peak, absf(sv))
		g_rms = sqrt(sum_sq / float(maxi(1, samples)))
	_assert(g_rms >= 0.012 and g_peak < 0.99, "TC-04: footstep_grass has audible RMS (%.4f) and zero clipping (peak=%.4f)" % [g_rms, g_peak])

	# 3. TC-01: Gas mask preserves skin/hair, full helmet puts hair overlay under head sprite
	var p_vis_node: CharacterBody2D = (load("res://scenes/entities/player/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	root.add_child(p_vis_node)
	await get_tree().process_frame
	var vis: Node2D = p_vis_node.get_node_or_null("Visuals") as Node2D
	vis.call("apply_appearance", {"gender": "female", "skin_idx": 3, "hair_style": 2, "hair_color": 1, "outfit_color": 0})
	p_vis_node.equipment["helmet"] = {"id": "방독면", "amount": 1}
	vis.call("_sync_pixel_layers")
	var head_spr: Sprite2D = vis.get("_head_spr") as Sprite2D
	var hair_ov: Node2D = vis.get("_hair_overlay") as Node2D
	var gm_skin_ok: bool = head_spr != null and not head_spr.modulate.is_equal_approx(Color.WHITE)
	var gm_hair_z_ok: bool = hair_ov != null and hair_ov.z_index == 6
	p_vis_node.equipment["helmet"] = {"id": "1레벨 헬멧", "amount": 1}
	vis.call("_sync_pixel_layers")
	var helm_hair_z_ok: bool = hair_ov != null and head_spr != null and hair_ov.z_index < head_spr.z_index
	_assert(gm_skin_ok and gm_hair_z_ok and helm_hair_z_ok, "TC-01: Gas mask preserves skin/hair (z=6), full helmet moves hair behind helmet (z<head)")
	p_vis_node.queue_free()
	await get_tree().process_frame

	# 4. TC-05 (FAIL-5) & TC-08 (FAIL-3): Hideout market secure-zone exclusion + DefenseButton/ProgressionTab text & layout
	var ho_data: Dictionary = _make_test_world_data("normal")
	ho_data["current_day"] = 3
	ho_data["player"]["rubles"] = 25000
	HideoutProgression.ensure_shelter_defense_state(ho_data)["integrity"] = 70.0
	ho_data["player"]["inventory"] = [
		{"uid": "sec_item_1", "id": "고철", "amount": 1, "x": 0, "y": 0, "w": 1, "h": 1, "rotated": false},
		{"uid": "norm_item_1", "id": "고철", "amount": 1, "x": 2, "y": 0, "w": 1, "h": 1, "rotated": false},
		{"uid": "wood_item_1", "id": "나무", "amount": 5, "x": 3, "y": 0, "w": 1, "h": 1, "rotated": false}
	]
	GameManager.current_world_data = ho_data
	var ho_scene: Control = (load("res://scenes/hideout/hideout.tscn") as PackedScene).instantiate() as Control
	root.add_child(ho_scene)
	await get_tree().process_frame
	await get_tree().process_frame
	var market_helper: Script = load("res://scenes/hideout/components/hideout_market_helper.gd") as Script
	market_helper.call("select_all_filtered_market_items", ho_scene)
	var m_sel: Dictionary = ho_scene.get("market_selected_uids") as Dictionary
	_assert(not m_sel.has("sec_item_1") and m_sel.has("norm_item_1"), "TC-05 FAIL-5: Market Select-All excludes 2x2 SECURE item while selecting normal item")

	var def_btn: Button = ho_scene.get("defense_button") as Button
	var raid_btn: Button = ho_scene.get_node_or_null("BottomBar/RaidButton") as Button
	var menu_btn: Button = ho_scene.get_node_or_null("BottomBar/MenuButton") as Button
	var def_btn_text_ok: bool = def_btn != null and def_btn.text.strip_edges() != "" and def_btn.text.contains("방어")
	var def_btn_no_overlap: bool = true
	for sz in [Vector2i(1024, 600), Vector2i(1280, 720)]:
		ho_scene.set_size(Vector2(sz))
		await get_tree().process_frame
		if def_btn and raid_btn and def_btn.get_global_rect().intersects(raid_btn.get_global_rect()):
			def_btn_no_overlap = false
		if def_btn and menu_btn and def_btn.get_global_rect().intersects(menu_btn.get_global_rect()):
			def_btn_no_overlap = false
	var blank_prog_btns: int = 0
	var prog_tab: Node = ho_scene.get_node_or_null("CenterArea/TabContainer/ProgressionTab")
	if prog_tab:
		var stack: Array[Node] = [prog_tab]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is Button and (cur as Button).text.strip_edges() == "":
				blank_prog_btns += 1
			for ch in cur.get_children():
				stack.append(ch)
	_assert(def_btn_text_ok and def_btn_no_overlap and blank_prog_btns == 0, "TC-08 FAIL-3: DefenseButton & ProgressionTab buttons have non-empty text and zero overlap (blank=%d)" % blank_prog_btns)
	ho_scene.queue_free()
	await get_tree().process_frame

	# 5. TC-06 (FAIL-6): Manhole channeling cancels on movement & skips quickslot 6 sweep; consumable keeps walk-slow
	var p_ch: CharacterBody2D = (load("res://scenes/entities/player/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	root.add_child(p_ch)
	await get_tree().process_frame
	p_ch.call("start_channeling", 1.2, "맨홀 뚜껑 개방", func(): pass, true)
	var ev_d_down := InputEventKey.new()
	ev_d_down.physical_keycode = KEY_D
	ev_d_down.pressed = true
	Input.parse_input_event(ev_d_down)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var manhole_cancelled: bool = not bool(p_ch.get("is_channeling"))
	var ev_d_up := InputEventKey.new()
	ev_d_up.physical_keycode = KEY_D
	ev_d_up.pressed = false
	Input.parse_input_event(ev_d_up)
	await get_tree().physics_frame

	p_ch.call("start_channeling", 2.0, "붕대", func(): pass, false)
	Input.parse_input_event(ev_d_down)
	await get_tree().physics_frame
	var consumable_kept: bool = bool(p_ch.get("is_channeling"))
	Input.parse_input_event(ev_d_up)
	p_ch.call("cancel_channeling")
	await get_tree().physics_frame
	_assert(manhole_cancelled and consumable_kept, "TC-06 FAIL-6: Manhole channeling cancels on movement while consumable channeling preserves walk-slow")
	p_ch.queue_free()
	await get_tree().process_frame

	# 6. TC-07 (FAIL-2 + Wall Dismount + Hull Bullet Damage + State Save/Restore)
	var dcar_script: Script = load("res://scenes/world/objects/drivable_car.gd") as Script
	var car_t: CharacterBody2D = dcar_script.new() as CharacterBody2D
	car_t.position = Vector2(500.0, 500.0)
	var p_car: CharacterBody2D = (load("res://scenes/entities/player/player.tscn") as PackedScene).instantiate() as CharacterBody2D
	p_car.position = Vector2(500.0, 520.0)
	root.add_child(car_t)
	root.add_child(p_car)
	await get_tree().process_frame
	await get_tree().physics_frame

	car_t.call("try_board", p_car)
	var idet_c: Node = p_car.get_node_or_null("InteractionDetector")
	if idet_c:
		idet_c.set("interact_cooldown", 0.0)
	var ev_e_down := InputEventKey.new()
	ev_e_down.physical_keycode = KEY_E
	ev_e_down.pressed = true
	Input.parse_input_event(ev_e_down)
	p_car._unhandled_input(ev_e_down)
	await get_tree().process_frame
	await get_tree().process_frame
	var dismount_stayed_out: bool = p_car.get("active_vehicle") == null and car_t.get("driver") == null
	var ev_e_up := InputEventKey.new()
	ev_e_up.physical_keycode = KEY_E
	ev_e_up.pressed = false
	Input.parse_input_event(ev_e_up)
	await get_tree().process_frame
	_assert(dismount_stayed_out, "TC-07 FAIL-2: Pressing [E] dismounts vehicle without same-frame re-boarding")

	# Wall-adjacent dismount must avoid right-side wall
	var wall_blk := StaticBody2D.new()
	wall_blk.collision_layer = 1
	wall_blk.position = Vector2(500.0, 536.0)
	var w_cs := CollisionShape2D.new()
	var w_rect := RectangleShape2D.new()
	w_rect.size = Vector2(120.0, 24.0)
	w_cs.shape = w_rect
	wall_blk.add_child(w_cs)
	root.add_child(wall_blk)
	await get_tree().physics_frame
	car_t.call("try_board", p_car)
	car_t.call("dismount")
	_assert(p_car.global_position.y < 520.0, "TC-07: Wall-adjacent dismount avoids blocked right side (y=%.1f)" % p_car.global_position.y)
	wall_blk.queue_free()
	await get_tree().process_frame

	# Enemy bullet damages hull only; destroying hull forces dismount
	car_t.set("hp", 40.0)
	p_car.hp = 100.0
	car_t.call("try_board", p_car)
	var b_en: Area2D = (load("res://scenes/entities/projectiles/bullet.tscn") as PackedScene).instantiate() as Area2D
	root.add_child(b_en)
	b_en.call("setup", car_t.global_position, Vector2.RIGHT, 25.0, 400.0, 1, "enemies", 600.0)
	b_en.call("_on_body_entered", car_t)
	var hull_dmg_only: bool = is_equal_approx(float(car_t.get("hp")), 15.0) and is_equal_approx(p_car.hp, 100.0) and car_t.get("driver") == p_car
	var b_en2: Area2D = (load("res://scenes/entities/projectiles/bullet.tscn") as PackedScene).instantiate() as Area2D
	root.add_child(b_en2)
	b_en2.call("setup", car_t.global_position, Vector2.RIGHT, 25.0, 400.0, 1, "enemies", 600.0)
	b_en2.call("_on_body_entered", car_t)
	var destroyed_ejected: bool = is_equal_approx(float(car_t.get("hp")), 0.0) and car_t.get("driver") == null and p_car.get("active_vehicle") == null
	_assert(hull_dmg_only and destroyed_ejected, "TC-07: Enemy bullets damage car hull only (driver hp=100) and force dismount when hull reaches 0")

	# Vehicle state & trunk serialization round-trip
	car_t.set("fuel", 33.5)
	car_t.set("hp", 145.0)
	car_t.set("headlights_on", true)
	var t_inv: Inventory = car_t.get("trunk_inventory") as Inventory
	t_inv.clear()
	t_inv.add_item("금괴", 2)
	var car_state: Dictionary = car_t.call("to_state_dict") as Dictionary
	var car_restored: CharacterBody2D = dcar_script.new() as CharacterBody2D
	car_restored.set("skip_default_trunk_loot", true)
	root.add_child(car_restored)
	await get_tree().process_frame
	car_restored.call("apply_state_dict", car_state)
	var rest_inv: Inventory = car_restored.get("trunk_inventory") as Inventory
	_assert(is_equal_approx(float(car_restored.get("fuel")), 33.5) and is_equal_approx(float(car_restored.get("hp")), 145.0) and rest_inv.get_item_count("금괴") == 2, "TC-06/07: DrivableCar state and trunk items round-trip cleanly across interior transitions")
	car_t.queue_free()
	car_restored.queue_free()
	p_car.queue_free()
	await get_tree().process_frame

	# 7. TC-07 MainWorld [R] reload compatibility & VehicleHudPanel zero-overlap across resolutions
	var mw_data: Dictionary = _make_test_world_data("normal")
	mw_data["player"]["inventory"] = [{"uid": "ammo_r1", "id": "5.56mm", "amount": 30, "x": 0, "y": 0, "w": 1, "h": 1, "rotated": false}]
	GameManager.current_world_data = mw_data
	var mw_v: Node2D = (load("res://scenes/world/main_world.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(mw_v)
	await get_tree().process_frame
	await get_tree().process_frame
	var v_car: Node2D = get_tree().get_first_node_in_group("drivable_cars") as Node2D
	var p_mw: CharacterBody2D = mw_v.get("player") as CharacterBody2D
	var can_svc_no_mat: bool = bool(mw_v.call("_can_service_drivable_car", v_car)) if v_car else true
	var can_svc_with_fuel: bool = false
	if v_car and p_mw and p_mw.inventory_grid:
		p_mw.inventory_grid.auto_add_item("연료통", 1)
		can_svc_with_fuel = bool(mw_v.call("_can_service_drivable_car", v_car))
	if v_car and p_mw:
		v_car.call("try_board", p_mw)
		mw_v.call("_update_vehicle_hud")
	var v_hud: Control = mw_v.get("vehicle_hud_panel") as Control
	var qs_bar: Control = mw_v.get("quickslot_bar") as Control
	var wp_bar: Control = mw_v.get("weapon_panel") as Control
	var hud_ctrl: Control = mw_v.get_node_or_null("UI/HUD") as Control
	var vhud_no_overlap: bool = v_hud != null and v_hud.visible
	var vhud_diag: String = ""
	for vp_sz in [Vector2(1024, 600), Vector2(1280, 720), Vector2(1920, 1080)]:
		if hud_ctrl:
			hud_ctrl.set_size(vp_sz)
		await get_tree().process_frame
		if v_hud and qs_bar and v_hud.get_global_rect().intersects(qs_bar.get_global_rect()):
			vhud_no_overlap = false
			vhud_diag += " QS@%s(v=%s,q=%s)" % [str(vp_sz), str(v_hud.get_global_rect()), str(qs_bar.get_global_rect())]
		if v_hud and wp_bar and v_hud.get_global_rect().intersects(wp_bar.get_global_rect()):
			vhud_no_overlap = false
			vhud_diag += " WP@%s(v=%s,w=%s)" % [str(vp_sz), str(v_hud.get_global_rect()), str(wp_bar.get_global_rect())]
	_assert(not can_svc_no_mat and can_svc_with_fuel and vhud_no_overlap, "TC-07: On-foot [R] respects service materials (no_mat=%s with_fuel=%s) and VehicleHudPanel has zero overlap at 1024/1280/1920 (diag=%s)" % [str(can_svc_no_mat), str(can_svc_with_fuel), vhud_diag])
	mw_v.queue_free()
	await get_tree().process_frame

	# 8. TC-08 (FAIL-4 + Defense HUD + Infighting + Perimeter Lights)
	var def_w0: Dictionary = _make_test_world_data("normal")
	def_w0["current_interior"] = {"type": "shelter_defense", "seed": 42, "entry_kind": "shelter_defense"}
	GameManager.current_world_data = def_w0
	var def_s0: Node2D = (load("res://scenes/interior/building_interior_scene.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(def_s0)
	await get_tree().process_frame
	await get_tree().process_frame
	var obj_l0: TileMapLayer = def_s0.get("object_layer") as TileMapLayer
	var ex_pos0: Vector2i = def_s0.get("exit_tile_pos")
	var ex_atlas0: Vector2i = obj_l0.get_cell_atlas_coords(ex_pos0) if obj_l0 else Vector2i(-1, -1)
	var has_bounds0: bool = def_s0.get_node_or_null("DefenseOuterBounds") != null
	var d_hud0: Control = def_s0.get("_defense_hud_panel") as Control
	var r_timer0: Control = def_s0.get_node_or_null("UI/HUD/RaidTimerPanel") as Control
	var d_hud_ok: bool = d_hud0 != null and r_timer0 != null and not d_hud0.get_global_rect().intersects(r_timer0.get_global_rect())
	var fl0: Array = def_s0.get("_flicker_lights") as Array
	var base_e0: float = float(fl0[0]["base_energy"]) if not fl0.is_empty() else 0.0
	var mod0: CanvasModulate = def_s0.get_node_or_null("DefenseDarkness") as CanvasModulate
	var mod0_r: float = mod0.color.r if mod0 else 0.0
	# Spawn Wave 2 and confirm no faction infighting
	def_s0.call("_spawn_defense_wave", 2)
	await get_tree().process_frame
	var no_infight_ok: bool = true
	var scav_en: Node2D = null
	for en in get_tree().get_nodes_in_group("enemies"):
		if not bool(en.get("ignore_faction_infighting")):
			no_infight_ok = false
		if bool(en.get("is_ranged_human")):
			scav_en = en as Node2D
	if scav_en != null and scav_en.has_method("_scan_hostile_target"):
		var tgt: Node2D = scav_en.call("_scan_hostile_target") as Node2D
		if tgt != null and tgt.is_in_group("enemies"):
			no_infight_ok = false
	_assert(TileManager.is_door_closed(ex_atlas0) and has_bounds0 and d_hud_ok and no_infight_ok, "TC-08 FAIL-4: Defense exit door placed, outer bounds active, top HUD non-overlapping, wave enemies ignore infighting")
	def_s0.queue_free()
	await get_tree().process_frame

	# Perimeter lights Lv.2 visibly brighter than Lv.0
	var def_w2: Dictionary = _make_test_world_data("normal")
	HideoutProgression.ensure_shelter_defense_state(def_w2)["defenses"]["perimeter_lights"] = 2
	def_w2["current_interior"] = {"type": "shelter_defense", "seed": 42, "entry_kind": "shelter_defense"}
	GameManager.current_world_data = def_w2
	var def_s2: Node2D = (load("res://scenes/interior/building_interior_scene.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(def_s2)
	await get_tree().process_frame
	var fl2: Array = def_s2.get("_flicker_lights") as Array
	var base_e2: float = float(fl2[0]["base_energy"]) if not fl2.is_empty() else 0.0
	var mod2: CanvasModulate = def_s2.get_node_or_null("DefenseDarkness") as CanvasModulate
	var mod2_r: float = mod2.color.r if mod2 else 0.0
	_assert(base_e2 > base_e0 and mod2_r > mod0_r, "TC-08: perimeter_lights Lv.2 brightens DefenseDarkness (%.2f>%.2f) and lights (%.2f>%.2f)" % [mod2_r, mod0_r, base_e2, base_e0])
	def_s2.queue_free()
	root.size = orig_win_size
	await get_tree().process_frame

# ------------------------------------------------------------
# 10B. v2.0.1 Features Regressions (Version, 1:2 Sewer, PatchNotes, Legacy, Tutorial)
# ------------------------------------------------------------
func _test_v201_features_regressions() -> void:
	print("-- [P0 Test 10B] v2.0.1 Features (Version, 1:2 Sewer, PatchNotes, Legacy, Tutorial) --")
	var root := get_tree().root
	var orig_win_size := root.size

	var v201_settings_existed: bool = FileAccess.file_exists(GameSettings.SETTINGS_FILE_PATH) if GameSettings else false
	var v201_prev_settings_raw: String = ""
	if v201_settings_existed:
		var rf_v201 := FileAccess.open(GameSettings.SETTINGS_FILE_PATH, FileAccess.READ)
		if rf_v201:
			v201_prev_settings_raw = rf_v201.get_as_text()
			rf_v201.close()

	var saved_fullscreen: bool = GameSettings.fullscreen if GameSettings else false
	var saved_res_idx: int = GameSettings.resolution_index if GameSettings else 1
	var saved_int_scale: bool = GameSettings.integer_scaling if GameSettings else false
	var saved_auto_upd: bool = GameSettings.auto_update_enabled if GameSettings else true
	var saved_pinned: String = GameSettings.pinned_version_tag if GameSettings else ""
	var saved_seen_patch: String = GameSettings.last_seen_patch_version if GameSettings else ""
	var saved_tut_done: bool = GameSettings.tutorial_completed if GameSettings else false

	# 1. Central Version Management (2.0.2) & Main Menu Layout
	var VerUtils = load("res://systems/version_utils.gd")
	_assert(VerUtils.get_app_version() == "2.0.2", "VersionUtils.get_app_version() returns '2.0.2'")
	_assert(VerUtils.get_version_tag() == "v2.0.2", "VersionUtils.get_version_tag() returns 'v2.0.2'")
	var footer_live: String = VerUtils.get_build_footer_text("")
	var footer_pinned: String = VerUtils.get_build_footer_text("v1.9.0")
	_assert(footer_live.contains("v2.0.2") and footer_pinned.contains("v1.9.0"), "VersionUtils.get_build_footer_text formats normal & legacy pinned footers")

	var main_menu_scene: PackedScene = load("res://scenes/main_menu/main_menu.tscn") as PackedScene
	var menu_layout_ok := true
	for sz in [Vector2i(1024, 600), Vector2i(1280, 720)]:
		root.size = sz
		await get_tree().process_frame
		var mm := main_menu_scene.instantiate() as Control
		root.add_child(mm)
		await get_tree().process_frame
		var flbl := mm.get_node_or_null("FooterLabel") as Label
		var mframe := mm.get_node_or_null("MenuFrame") as Control
		var tut_btn := mm.get_node_or_null("VBoxContainer/TutorialButton") as Button
		var pn_btn := mm.get_node_or_null("VBoxContainer/PatchNotesButton") as Button
		var q_btn := mm.get_node_or_null("VBoxContainer/QuitButton") as Button
		if not flbl or not flbl.text.contains("2.0.2") or not tut_btn or not pn_btn or not q_btn or not mframe:
			menu_layout_ok = false
		else:
			var mf_r := mframe.get_global_rect()
			var qb_r := q_btn.get_global_rect()
			if pn_btn.get_global_rect().intersects(qb_r) or qb_r.end.y > mf_r.end.y + 4.0:
				menu_layout_ok = false
		mm.queue_free()
		await get_tree().process_frame
	root.size = orig_win_size
	_assert(menu_layout_ok, "MainMenu footer displays 2.0.2 and Tutorial/PatchNotes buttons fit cleanly at 1024x600 & 1280x720")

	# 2. 1:2 Scale Continuous Underground Sewer & Sparse Surface Manholes
	var wg := WorldGenerator.new(42)
	_assert(wg.has_manhole_at_intersection(0, 0), "WorldGenerator guarantees spawn intersection (0, 0) has a manhole")
	var mh_count: int = 0
	for iy in range(-5, 6):
		for ix in range(-5, 6):
			if wg.has_manhole_at_intersection(ix, iy):
				mh_count += 1
	_assert(mh_count > 0 and mh_count < 121, "Surface road manholes are sparse (%d / 121 intersections)" % mh_count)
	var surf0: Vector2i = wg.get_manhole_surface_tile(0, 0)
	var sew0: Vector2i = wg.get_manhole_sewer_tile(0, 0)
	_assert(sew0 == wg.surface_tile_to_sewer_tile(surf0), "Surface manhole maps 1:2 cleanly to sewer hub tile")

	GameManager.current_world_data = _make_test_world_data("normal")
	GameManager.current_world_data["world_seed"] = 42
	GameManager.current_world_data["current_sewer"] = {
		"world_seed": 42,
		"entry_sewer_tile": sew0,
		"entry_surface_tile": surf0
	}
	var sewer_scene: PackedScene = load("res://scenes/world/sewer_world.tscn") as PackedScene
	var sw := sewer_scene.instantiate() as Node2D
	root.add_child(sw)
	await get_tree().process_frame
	var sw_ladders: Dictionary = sw.get("ladder_tiles") as Dictionary
	var linked_surf_ok := false
	for lt in sw_ladders.keys():
		if sw_ladders[lt].get("surface_tile", Vector2i(-999, -999)) == surf0:
			linked_surf_ok = true
			break
	_assert(linked_surf_ok, "SewerWorld hub ladder links to exact surface manhole tile %s" % str(surf0))
	sw.call("_open_map_window")
	await get_tree().process_frame
	var mw = sw.get("current_map_window")
	_assert(
		mw != null and bool(mw.get("is_underground_mode")) and is_equal_approx(float(mw.get("position_scale_mult")), 2.0) and not (mw.get("manhole_points") as Array).is_empty(),
		"SewerWorld MapWindow enables 2x underground scaling and manhole markers"
	)
	if mw != null and mw.has_method("_on_close_pressed"):
		mw.call("_on_close_pressed")
	sw.queue_free()
	await get_tree().process_frame

	# 3. In-Game Patch Notes System
	var PnData = load("res://systems/patch_notes_data.gd")
	var local_notes: Array = PnData.get_local_patch_notes()
	_assert(not local_notes.is_empty() and String(local_notes[0].get("version", "")) == "2.0.2", "PatchNotesData local catalog leads with v2.0.2")
	var merged: Array = PnData.merge_github_releases(local_notes, [{"tag_name": "v2.0.3-rc1", "name": "Test Release", "body": "- Mock fix", "published_at": "2026-12-01T00:00:00Z"}])
	_assert(merged.size() >= local_notes.size() + 1 and String(merged[0].get("tag", "")) == "v2.0.3-rc1" and String(merged[0].get("version", "")) == "2.0.3", "PatchNotesData.merge_github_releases sorts newest release first")
	var PnWinScript = load("res://scenes/ui/patch_notes_window.gd")
	var pn_win := PnWinScript.new() as Control
	root.add_child(pn_win)
	await get_tree().process_frame
	pn_win.call("_on_close_pressed")
	await get_tree().process_frame
	_assert(GameSettings.last_seen_patch_version == "2.0.2", "Closing PatchNotesWindow marks GameSettings.last_seen_patch_version = '2.0.2'")

	# 3B. Modal Centering & Dynamic Resize (PatchNotesWindow / VersionManagerWindow under MainMenu)
	root.size = Vector2i(1280, 720)
	await get_tree().process_frame
	var modal_mm := main_menu_scene.instantiate() as Control
	root.add_child(modal_mm)
	await get_tree().process_frame
	modal_mm.call("_on_patch_notes_pressed")
	await get_tree().process_frame
	await get_tree().process_frame
	var mm_pn := modal_mm.get_node_or_null("PatchNotesWindow") as Control
	var mm_pn_panel := modal_mm.get_node_or_null("PatchNotesWindow/CenterContainer/PatchNotesPanel") as Control
	var pn_center_1280_ok := false
	var vp1 := Vector2.ZERO
	if mm_pn and mm_pn_panel:
		vp1 = mm_pn.get_viewport_rect().size
		var r1280 := mm_pn_panel.get_global_rect()
		pn_center_1280_ok = (
			vp1.x > 0.0 and vp1.y > 0.0
			and mm_pn.size.x >= vp1.x - 1.0 and mm_pn.size.y >= vp1.y - 1.0
			and Rect2(Vector2.ZERO, vp1).encloses(r1280)
			and r1280.get_center().distance_to(vp1 * 0.5) <= 2.0
		)
	root.size = Vector2i(1024, 600)
	await get_tree().process_frame
	await get_tree().process_frame
	var pn_center_1024_ok := false
	if mm_pn and mm_pn_panel:
		var vp2 := mm_pn.get_viewport_rect().size
		var r1024 := mm_pn_panel.get_global_rect()
		pn_center_1024_ok = (
			vp2.x > 0.0 and vp2.y > 0.0
			and mm_pn.size.x >= vp2.x - 1.0 and mm_pn.size.y >= vp2.y - 1.0
			and Rect2(Vector2.ZERO, vp2).encloses(r1024)
			and r1024.get_center().distance_to(vp2 * 0.5) <= 2.0
		)
	_assert(pn_center_1280_ok and pn_center_1024_ok, "PatchNotesWindow stays centered and inside viewport at 1280x720 and after dynamic resize to 1024x600")

	modal_mm.call("_on_open_version_manager_requested")
	await get_tree().process_frame
	await get_tree().process_frame
	var mm_vm := modal_mm.get_node_or_null("VersionManagerWindow") as Control
	var mm_vm_panel := modal_mm.get_node_or_null("VersionManagerWindow/CenterContainer/VersionManagerPanel") as Control
	var vm_center_ok := false
	if mm_vm and mm_vm_panel:
		var vp_vm := mm_vm.get_viewport_rect().size
		var rvm := mm_vm_panel.get_global_rect()
		vm_center_ok = (
			vp_vm.x > 0.0 and vp_vm.y > 0.0
			and mm_vm.size.x >= vp_vm.x - 1.0 and mm_vm.size.y >= vp_vm.y - 1.0
			and Rect2(Vector2.ZERO, vp_vm).encloses(rvm)
			and rvm.get_center().distance_to(vp_vm * 0.5) <= 2.0
		)
	_assert(vm_center_ok, "VersionManagerWindow stays centered and inside viewport under MainMenu (1024x600)")
	if mm_vm and mm_vm.has_method("_on_close_pressed"):
		mm_vm.call("_on_close_pressed")
	if mm_pn and mm_pn.has_method("_on_close_pressed"):
		mm_pn.call("_on_close_pressed")
	modal_mm.queue_free()
	root.size = orig_win_size
	await get_tree().process_frame

	# 3C. Display Resizability & Resolution Selection From Fullscreen
	_assert(bool(ProjectSettings.get_setting("display/window/size/resizable", true)), "ProjectSettings display/window/size/resizable is true")
	GameSettings.fullscreen = true
	GameSettings.resolution_index = 1
	var sett_scene: PackedScene = load("res://scenes/ui/settings_window.tscn") as PackedScene
	var sett_win := sett_scene.instantiate() as Control
	root.add_child(sett_win)
	await get_tree().process_frame
	sett_win.call("_on_resolution_selected", 2)
	await get_tree().process_frame
	var fs_btn := sett_win.get("fullscreen_btn") as CheckButton
	_assert(
		not GameSettings.fullscreen
		and fs_btn != null and not fs_btn.button_pressed
		and GameSettings.resolution_index == 2
		and not root.unresizable,
		"Selecting resolution exits fullscreen, updates dropdown/resolution_index=2, and keeps root window resizable"
	)
	sett_win.queue_free()
	await get_tree().process_frame

	GameSettings.integer_scaling = true
	_assert(
		not GameSettings.should_use_integer_stretch(Vector2i(1920, 1200))
		and not GameSettings.should_use_integer_stretch(Vector2i(1920, 1080))
		and not GameSettings.should_use_integer_stretch(Vector2i(1600, 900))
		and GameSettings.should_use_integer_stretch(Vector2i(2560, 1440))
		and GameSettings.should_use_integer_stretch(Vector2i(1280, 720)),
		"Integer scaling falls back cleanly to fractional fill between 1x and 2x resolutions"
	)
	root.size = Vector2i(1920, 1200)
	GameSettings.apply_content_scale_stretch()
	await get_tree().process_frame
	_assert(
		root.content_scale_stretch == Window.CONTENT_SCALE_STRETCH_FRACTIONAL,
		"Root content_scale_stretch expands to FRACTIONAL at 1920x1200 even when integer_scaling=true"
	)
	root.size = orig_win_size
	GameSettings.integer_scaling = saved_int_scale
	GameSettings.apply_content_scale_stretch()
	await get_tree().process_frame

	# 4. Legacy Version Retention, Pinning & Save Auto-Backup
	var UpdHelper = load("res://systems/self_updater_helper.gd")
	var ps1_upd: String = UpdHelper.build_apply_update_ps1(1234, "C:\\Game\\RuinHarvest", "C:\\Temp\\upd.zip", "RuinHarvest.zip", "v2.0.1", "2.0.1", "C:\\Temp\\upd.ps1", "v2.0.0")
	var ps1_rst: String = UpdHelper.build_restore_legacy_ps1(1234, "C:\\Game\\RuinHarvest", "C:\\Game\\RuinHarvest\\legacy\\v2.0.0", "v2.0.0", "2.0.0", "C:\\Temp\\rst.ps1")
	_assert(ps1_upd.contains("legacy") and ps1_upd.contains("Select-Object -Skip 5") and ps1_rst.contains("RuinHarvest.exe"), "SelfUpdaterHelper scripts archive previous build to legacy/ (keep 5) and restore legacy exe")
	_assert(UpdHelper.sanitize_tag_folder("v2.0.0:beta") == "v2.0.0_beta", "SelfUpdaterHelper.sanitize_tag_folder strips unsafe path chars")
	var mock_rels: Array = [{"tag_name": "v1.9.0"}, {"tag_name": "v2.0.1"}]
	_assert(UpdHelper.select_release_by_tag(mock_rels, "1.9.0").get("tag_name", "") == "v1.9.0", "SelfUpdaterHelper.select_release_by_tag matches pinned version")

	GameSettings.pinned_version_tag = "v2.0.0"
	GameSettings.auto_update_enabled = false
	var boot_scene: PackedScene = load("res://scenes/main_menu/boot_update_screen.tscn") as PackedScene
	var boot_inst := boot_scene.instantiate()
	_assert(bool(boot_inst.call("_should_skip_update_check")) and boot_inst.has_method("_on_keep_legacy_pressed") and boot_inst.has_method("_on_pin_legacy_pressed"), "BootUpdateScreen skips auto-update when legacy pinned/disabled and exposes legacy choice callbacks")
	boot_inst.free()

	SaveManager.ensure_save_dir()
	var legacy_slot := "p0_legacy_v1_test.json"
	_temp_saves.append(legacy_slot)
	_temp_saves.append("p0_legacy_v1_restored.json")
	var legacy_path := SaveManager.SAVE_DIR + "/" + legacy_slot
	var lf := FileAccess.open(legacy_path, FileAccess.WRITE)
	lf.store_string(JSON.stringify({"world_name": "LegacyWorld", "save_version": 1, "game_version": "1.9.0", "current_day": 3, "player": {"rubles": 7777}}))
	lf.close()
	var migrated_data: Dictionary = SaveManager.load_game(legacy_slot)
	var bks: Array = SaveManager.get_legacy_save_backups()
	var bk_fname := ""
	for bk in bks:
		if bk is Dictionary and String(bk.get("filename", "")).begins_with("p0_legacy_v1_test"):
			bk_fname = String(bk.get("filename", ""))
			break
	var bk_restored: bool = bk_fname != "" and SaveManager.restore_legacy_backup(bk_fname, "p0_legacy_v1_restored.json")
	_assert(String(migrated_data.get("legacy_origin_version", "")) == "1.9.0" and bk_fname != "" and bk_restored, "SaveManager auto-backs up legacy v1 save before migration and restores backup")

	# 5. Interactive 6-Step Tutorial & Save Isolation
	var before_saves: Array = SaveManager.get_save_files()
	var sentinel_world := {"sentinel": "keep_me_intact", "player": {"rubles": 99999}}
	GameManager.current_world_data = sentinel_world.duplicate(true)
	GameManager.current_save_slot = "sentinel_slot.json"

	root.size = Vector2i(1280, 720)
	await get_tree().process_frame
	var tut_scene: PackedScene = load("res://scenes/tutorial/tutorial_raid.tscn") as PackedScene
	var tut := tut_scene.instantiate() as Node2D
	root.add_child(tut)
	await get_tree().process_frame
	await get_tree().process_frame
	var tut_p := tut.get("player") as CharacterBody2D
	var coach_p := tut.get_node_or_null("UI/HUD/TutorialCoachBanner") as Control
	var guide_p := tut.get_node_or_null("UI/HUD/TutorialGuidePanel") as Control
	var vitals_l := tut.get_node_or_null("UI/HUD/Panel") as Control
	var w_guide := tut.get_node_or_null("TutorialWorldGuide")
	var c_title := tut.get("coach_title_label") as Label
	var c_body := tut.get("coach_body_label") as Label
	var c_keys := tut.get("coach_keys_label") as Label
	var fonts_ok: bool = (
		c_title != null and c_title.get_theme_font_size("font_size") >= 20
		and c_body != null and c_body.get_theme_font_size("font_size") >= 15
		and c_keys != null and c_keys.get_theme_font_size("font_size") >= 16
	)
	var hud_no_overlap: bool = (
		coach_p != null and guide_p != null and vitals_l != null
		and not coach_p.get_global_rect().intersects(guide_p.get_global_rect())
		and not coach_p.get_global_rect().intersects(vitals_l.get_global_rect())
	)
	_assert(int(tut.call("get_step_index")) == 0 and int(tut.call("get_step_count")) == 6 and tut_p != null, "TutorialRaid starts at step 0/6 with active player")
	_assert(coach_p != null and w_guide != null and fonts_ok and hud_no_overlap, "TutorialRaid renders large-print TutorialCoachBanner, TutorialWorldGuide, and zero HUD overlap at 1280x720")

	tut_p.hp = 5.0
	tut_p.global_position += Vector2(96.0, 0.0)
	tut_p.is_sprinting = true
	await get_tree().process_frame
	_assert(tut_p.hp >= 25.0 and int(tut.call("get_step_index")) >= 1 and (tut.call("get_active_target_world_pos") as Vector2) != Vector2.ZERO, "TutorialRaid enforces HP >= 25 safety floor, advances step 0 -> 1 on move + sprint, and tracks world target")

	tut.call("complete_all_steps_for_test")
	await get_tree().process_frame
	_assert(bool(tut.call("is_tutorial_completed")) and tut.get_node_or_null("UI/TutorialCompletionOverlay") != null, "TutorialRaid completion marks tutorial done and shows completion overlay")

	tut.queue_free()
	root.size = orig_win_size
	await get_tree().process_frame
	var after_saves: Array = SaveManager.get_save_files()
	_assert(
		GameManager.current_save_slot == "sentinel_slot.json"
		and String(GameManager.current_world_data.get("sentinel", "")) == "keep_me_intact"
		and before_saves.size() == after_saves.size(),
		"TutorialRaid exit restores pre-existing world data & save slot without modifying save files"
	)

	# Restore user's GameSettings & clean test backups
	if GameSettings:
		GameSettings.fullscreen = saved_fullscreen
		GameSettings.resolution_index = saved_res_idx
		GameSettings.integer_scaling = saved_int_scale
		GameSettings.auto_update_enabled = saved_auto_upd
		GameSettings.pinned_version_tag = saved_pinned
		GameSettings.last_seen_patch_version = saved_seen_patch
		GameSettings.tutorial_completed = saved_tut_done
		if v201_settings_existed:
			var wf_v201 := FileAccess.open(GameSettings.SETTINGS_FILE_PATH, FileAccess.WRITE)
			if wf_v201:
				wf_v201.store_string(v201_prev_settings_raw)
				wf_v201.close()
		elif FileAccess.file_exists(GameSettings.SETTINGS_FILE_PATH):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.SETTINGS_FILE_PATH))
	GameManager.current_world_data = {}
	GameManager.current_save_slot = ""

# ------------------------------------------------------------
# 11. Permadeath Returns to MAIN_MENU (Run Last)
# ------------------------------------------------------------
func _test_permadeath_returns_to_main_menu() -> void:
	print("-- [P0 Test 10] Permadeath Deletes Save & Transitions to MAIN_MENU --")
	GameManager.start_new_game({"world_name": "HardcorePermadeath", "difficulty": "hardcore"})
	var hc_slot: String = GameManager.current_save_slot
	_temp_saves.append(hc_slot)

	GameManager.end_raid("kia", [])
	var permadeath_res: Dictionary = GameManager.last_raid_result.duplicate(true)
	await get_tree().process_frame

	_assert(bool(permadeath_res.get("permadeath", false)), "Permadeath KIA sets last_raid_result.permadeath=true")
	_assert(GameManager.current_world_data.is_empty() and GameManager.current_save_slot == "", "Permadeath KIA clears world data & save slot")
	_assert(SaveManager.load_game(hc_slot).is_empty(), "Permadeath KIA deletes save file from disk")
	_assert(GameManager.current_state == GameManager.GameState.MAIN_MENU, "Permadeath KIA transitions to GameState.MAIN_MENU (not HIDEOUT)")
