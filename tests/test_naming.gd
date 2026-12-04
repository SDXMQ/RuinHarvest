# res://tests/test_naming.gd
extends SceneTree

## 고유 명칭 교체(하르트·노엘·도크·넝마단·스크립·인식표)와 구 세이브 id 마이그레이션 회귀 테스트

const BANNED_WORDS: Array[String] = ["프라포", "테라피스트", "펜스 (", "스캐브", "루블", "Prapor", "Therapist", "Fence", "Scav", "Dogtag", "Tarkov", "타르코프", "RUB"]

var _passed: int = 0
var _failed: int = 0

func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		printerr("[FAIL] %s" % label)

func _initialize() -> void:
	print("=== RuinHarvest Naming Tests ===")
	_run.call_deferred()

func _find_banned(text: String) -> String:
	for w in BANNED_WORDS:
		if text.contains(w):
			return w
	return ""

func _run() -> void:
	var db = root.get_node("ItemDatabase")
	var sm = root.get_node("SaveManager")

	_assert(String(db.traders["prapor"]["name"]).begins_with("보급관 하르트"), "Weapons trader is named 보급관 하르트")
	_assert(String(db.traders["therapist"]["name"]).begins_with("닥터 노엘"), "Medical trader is named 닥터 노엘")
	_assert(String(db.traders["fence"]["name"]).begins_with("넝마상 도크"), "Misc trader is named 넝마상 도크")

	var bad_hits: Array = []
	for tid in db.traders.keys():
		var hit := _find_banned(String(db.traders[tid]["name"]) + " " + String(db.traders[tid].get("desc", "")))
		if hit != "":
			bad_hits.append("%s:%s" % [tid, hit])
	for iid in db.items.keys():
		var it: Dictionary = db.items[iid]
		var hit := _find_banned(String(iid) + " " + String(it.get("name", "")) + " " + String(it.get("description", "")))
		if hit != "":
			bad_hits.append("%s:%s" % [iid, hit])
	_assert(bad_hits.is_empty(), "No borrowed names in trader/item display data %s" % str(bad_hits))

	_assert(db.items.has("넝마단 인식표") and not db.items.has("Scav 인식표"), "Dogtag item is now 넝마단 인식표")
	for legacy in ["Scav 인식표", "Scav 인식표 (Dogtag)", "Scav 식별줄(Dogtag)", "Scav_인식표"]:
		_assert(db.resolve_item_id(legacy) == "넝마단 인식표", "Legacy id '%s' resolves to 넝마단 인식표" % legacy)

	var legacy_save := {
		"player": {"inventory": [{"id": "Scav 인식표", "name": "Scav 인식표 (Dogtag)", "amount": 3, "inner_items": [{"id": "Scav_인식표"}]}]},
		"hideout": {"stash": [{"id": "Scav 식별줄(Dogtag)", "amount": 1}], "upgrades": {}, "completed_quests": []},
		"flea_market": {"trends": {"Scav 인식표": 0.1, "CPU": 0.2}},
	}
	var migrated: Dictionary = sm.rename_legacy_item_ids(legacy_save)
	var inv0: Dictionary = migrated["player"]["inventory"][0]
	_assert(inv0["id"] == "넝마단 인식표" and inv0["name"] == "넝마단 인식표" and int(inv0["amount"]) == 3, "Save migration renames inventory id/name and keeps amount")
	_assert(inv0["inner_items"][0]["id"] == "넝마단 인식표", "Save migration renames nested container items")
	_assert(migrated["hideout"]["stash"][0]["id"] == "넝마단 인식표", "Save migration renames stash items")
	_assert(migrated["flea_market"]["trends"].has("넝마단 인식표") and migrated["flea_market"]["trends"].has("CPU") and not migrated["flea_market"]["trends"].has("Scav 인식표"), "Save migration renames dictionary keys")
	_assert(str(sm.rename_legacy_item_ids(migrated)) == str(migrated), "Save migration is idempotent")

	var tr_csv := FileAccess.get_file_as_string("res://resources/i18n/translations.csv")
	_assert(not tr_csv.contains("루블") and not tr_csv.contains("RUB"), "Translation table uses 스크립/SCR currency")

	print("=== Naming Test Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
