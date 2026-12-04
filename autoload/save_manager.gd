# res://autoload/save_manager.gd
extends Node

## 세이브/로드 매니저 (JSON 직렬화)

var SAVE_DIR: String = UserDataPaths.root() + "saves"
var LEGACY_BACKUP_DIR: String = UserDataPaths.root() + "saves/legacy_backups"
const SAVE_VERSION_CURRENT: int = 3
## 이름이 바뀐 아이템 id (구 id → 새 id). 불러올 때 세이브 전체에서 교체한다.
const RENAMED_ITEM_IDS: Dictionary = {
	"Scav 인식표": "넝마단 인식표",
	"Scav 인식표 (Dogtag)": "넝마단 인식표",
	"Scav 식별줄(Dogtag)": "넝마단 인식표",
	"Scav_인식표": "넝마단 인식표",
}

func _ready() -> void:
	ensure_save_dir()

func ensure_save_dir() -> void:
	if not DirAccess.dir_exists_absolute(SAVE_DIR):
		DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	if not DirAccess.dir_exists_absolute(LEGACY_BACKUP_DIR):
		DirAccess.make_dir_recursive_absolute(LEGACY_BACKUP_DIR)

func get_save_files() -> Array:
	ensure_save_dir()
	var saves: Array = []
	var dir = DirAccess.open(SAVE_DIR)
	if dir:
		dir.list_dir_begin()
		var file_name = dir.get_next()
		while file_name != "":
			if not dir.current_is_dir() and file_name.ends_with(".json"):
				var path = SAVE_DIR + "/" + file_name
				var file = FileAccess.open(path, FileAccess.READ)
				if file:
					var content = file.get_as_text()
					file.close()
					var json = JSON.new()
					if json.parse(content) == OK and json.data is Dictionary:
						var data = json.data
						var player_data = data.get("player", {})
						var rubles = player_data.get("rubles", 0) if typeof(player_data) == TYPE_DICTIONARY else 0
						
						saves.append({
							"filename": file_name,
							"path": path,
							"world_name": data.get("world_name", "알 수 없음"),
							"day": data.get("current_day", 0),
							"difficulty": data.get("difficulty", "normal"),
							"save_version": int(data.get("save_version", 1)),
							"game_version": String(data.get("game_version", "1.x")),
							"legacy_origin_version": String(data.get("legacy_origin_version", "")),
							"save_time": data.get("save_time", ""),
							"created_at": data.get("created_at", ""),
							"playtime": data.get("playtime", 0.0),
							"funds": rubles,
							"unix_time": Time.get_unix_time_from_datetime_string(data.get("save_time", "2000-01-01 00:00:00").replace(" ", "T"))
						})
			file_name = dir.get_next()
			
	# 최신순 정렬
	saves.sort_custom(func(a, b): return a.get("unix_time", 0) > b.get("unix_time", 0))
	return saves

func save_game(game_state: Dictionary, slot_name: String = "autosave") -> bool:
	ensure_save_dir()
	var filename = slot_name
	if not filename.ends_with(".json"):
		filename += ".json"
	
	var path = SAVE_DIR + "/" + filename
	var tmp_path = path + ".tmp"
	
	var current_datetime = Time.get_datetime_dict_from_system()
	var save_time = "%04d-%02d-%02d %02d:%02d:%02d" % [
		current_datetime.year, current_datetime.month, current_datetime.day,
		current_datetime.hour, current_datetime.minute, current_datetime.second
	]
	
	game_state["save_version"] = SAVE_VERSION_CURRENT
	game_state["game_version"] = VersionUtils.get_app_version()
	game_state["save_time"] = save_time
	
	# created_at 처리
	if not game_state.has("created_at"):
		if FileAccess.file_exists(path):
			var file = FileAccess.open(path, FileAccess.READ)
			if file:
				var json = JSON.new()
				if json.parse(file.get_as_text()) == OK and json.data is Dictionary:
					game_state["created_at"] = json.data.get("created_at", save_time)
				file.close()
		else:
			game_state["created_at"] = save_time

	# 임시 파일 저장 후 원자적 덮어쓰기 흉내 (GDScript FileAccess)
	var tmp_file = FileAccess.open(tmp_path, FileAccess.WRITE)
	if tmp_file:
		tmp_file.store_string(JSON.stringify(game_state, "\t"))
		tmp_file.close()
		
		# 원본 덮어쓰기
		var dir = DirAccess.open(SAVE_DIR)
		if dir.file_exists(path):
			dir.remove(path)
		dir.rename(tmp_path, path)
		return true
		
	return false

func is_legacy_save_dict(data: Dictionary) -> bool:
	var sv: int = int(data.get("save_version", 1))
	if sv < SAVE_VERSION_CURRENT:
		return true
	var gv: String = String(data.get("game_version", "")).strip_edges()
	if gv != "" and VersionUtils.compare_versions(gv, "2.0.0") < 0:
		return true
	return false

func backup_legacy_save(filename: String, raw_content: String, old_ver_label: String = "") -> String:
	ensure_save_dir()
	var base: String = filename.get_basename()
	var clean_ver: String = old_ver_label.strip_edges().replace("/", "_").replace("\\", "_").replace(":", "_").replace(" ", "_")
	if clean_ver == "":
		clean_ver = "v1"
	elif not clean_ver.begins_with("v"):
		clean_ver = "v" + clean_ver
	var bk_name: String = "%s_%s.json" % [base, clean_ver]
	var bk_path: String = LEGACY_BACKUP_DIR + "/" + bk_name
	if not FileAccess.file_exists(bk_path):
		var bf := FileAccess.open(bk_path, FileAccess.WRITE)
		if bf:
			bf.store_string(raw_content)
			bf.close()
	return bk_path

func get_legacy_save_backups() -> Array:
	ensure_save_dir()
	var out: Array = []
	var dir := DirAccess.open(LEGACY_BACKUP_DIR)
	if not dir:
		return out
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".json"):
			var fpath := LEGACY_BACKUP_DIR + "/" + fname
			var f := FileAccess.open(fpath, FileAccess.READ)
			if f:
				var content := f.get_as_text()
				f.close()
				var json := JSON.new()
				if json.parse(content) == OK and json.data is Dictionary:
					var d: Dictionary = json.data
					out.append({
						"filename": fname,
						"path": fpath,
						"world_name": d.get("world_name", fname.get_basename()),
						"day": int(d.get("current_day", 1)),
						"game_version": String(d.get("game_version", "v%d" % int(d.get("save_version", 1)))),
						"save_time": String(d.get("save_time", ""))
					})
		fname = dir.get_next()
	dir.list_dir_end()
	return out

func restore_legacy_backup(backup_filename: String, target_slot: String = "") -> bool:
	ensure_save_dir()
	var bk_path: String = LEGACY_BACKUP_DIR + "/" + backup_filename
	if not FileAccess.file_exists(bk_path):
		return false
	var f := FileAccess.open(bk_path, FileAccess.READ)
	if not f:
		return false
	var raw_content: String = f.get_as_text()
	f.close()
	var dst_name: String = target_slot.strip_edges()
	if dst_name == "":
		var base := backup_filename.get_basename()
		var v_idx := base.rfind("_v")
		dst_name = (base.substr(0, v_idx) if v_idx > 0 else base) + ".json"
	elif not dst_name.ends_with(".json"):
		dst_name += ".json"
	var dst_path: String = SAVE_DIR + "/" + dst_name
	var wf := FileAccess.open(dst_path, FileAccess.WRITE)
	if not wf:
		return false
	wf.store_string(raw_content)
	wf.close()
	return true

func load_game(slot_name: String = "autosave") -> Dictionary:
	ensure_save_dir()
	var filename = slot_name
	if not filename.ends_with(".json"):
		filename += ".json"
		
	var path = SAVE_DIR + "/" + filename
	if FileAccess.file_exists(path):
		var file = FileAccess.open(path, FileAccess.READ)
		if file:
			var content = file.get_as_text()
			file.close()
			var json = JSON.new()
			if json.parse(content) == OK and json.data is Dictionary:
				var raw_dict: Dictionary = json.data
				if is_legacy_save_dict(raw_dict):
					var old_ver := String(raw_dict.get("game_version", "v%d" % int(raw_dict.get("save_version", 1))))
					backup_legacy_save(filename, content, old_ver)
				return _migrate_save_data(raw_dict)
				
	return {}

func _migrate_save_data(data: Dictionary) -> Dictionary:
	var ver = int(data.get("save_version", 1))
	var was_legacy: bool = is_legacy_save_dict(data)
	if was_legacy and not data.has("legacy_origin_version"):
		data["legacy_origin_version"] = String(data.get("game_version", "v%d" % ver))
	if not data.has("player") or typeof(data["player"]) != TYPE_DICTIONARY:
		data["player"] = {}
	if not data["player"].has("equipment"):
		data["player"]["equipment"] = {}
	if not data["player"].has("insured"):
		data["player"]["insured"] = false
	if not data["player"].has("appearance") and GameManager:
		data["player"]["appearance"] = GameManager.create_default_appearance()
	if not data.has("hideout") or typeof(data["hideout"]) != TYPE_DICTIONARY:
		data["hideout"] = {"stash": [], "upgrades": {}, "completed_quests": []}
	else:
		if not data["hideout"].has("stash"): data["hideout"]["stash"] = []
		if not data["hideout"].has("upgrades"): data["hideout"]["upgrades"] = {}
		if not data["hideout"].has("completed_quests"): data["hideout"]["completed_quests"] = []
	HideoutProgression.ensure_shelter_defense_state(data)
	data = rename_legacy_item_ids(data)
	if ver < SAVE_VERSION_CURRENT:
		data["save_version"] = SAVE_VERSION_CURRENT
	data["game_version"] = VersionUtils.get_app_version()
	return data

## 세이브 데이터 안의 구 아이템 id(값의 "id"/"name"과 딕셔너리 키)를 새 id로 바꾼다. 여러 번 실행해도 안전.
func rename_legacy_item_ids(value: Variant) -> Variant:
	if value is Dictionary:
		var out: Dictionary = {}
		for k in value.keys():
			var new_key = k
			if k is String and RENAMED_ITEM_IDS.has(k):
				new_key = RENAMED_ITEM_IDS[k]
			var v = value[k]
			if (k == "id" or k == "name") and v is String and RENAMED_ITEM_IDS.has(v):
				out[new_key] = RENAMED_ITEM_IDS[v]
			else:
				out[new_key] = rename_legacy_item_ids(v)
		return out
	if value is Array:
		var arr: Array = []
		for v in value:
			arr.append(RENAMED_ITEM_IDS[v] if (v is String and RENAMED_ITEM_IDS.has(v)) else rename_legacy_item_ids(v))
		return arr
	return value

func delete_save(slot_name: String) -> bool:
	ensure_save_dir()
	var filename = slot_name
	if not filename.ends_with(".json"):
		filename += ".json"
		
	var path = SAVE_DIR + "/" + filename
	var dir = DirAccess.open(SAVE_DIR)
	if dir and dir.file_exists(path):
		dir.remove(path)
		return true
	return false
