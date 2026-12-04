# res://tests/test_input_bindings.gd
extends SceneTree

## 조작 액션(InputBindings)·키 변경 설정 화면 회귀 테스트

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
	print("=== RuinHarvest Input Binding Tests ===")
	_run.call_deferred()

func _key(code: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = code as Key
	ev.pressed = true
	return ev

func _has_joy_button(action: String, button: int) -> bool:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton and ev.button_index == button:
			return true
	return false

func _run() -> void:
	InputBindings.reset_all()
	for spec in InputBindings.ACTIONS:
		_assert(InputMap.has_action(spec["id"]), "action '%s' registered" % spec["id"])
	_assert(_key(KEY_E).is_action("interact"), "E triggers interact by default")
	_assert(_has_joy_button("interact", JOY_BUTTON_A), "Gamepad A triggers interact")
	_assert(_has_joy_button("pause", JOY_BUTTON_START), "Gamepad Start triggers pause")
	_assert(InputBindings.get_binding_text("move_up") == "W / Up", "binding text lists all keys (move_up = W / Up)")

	# 설정 화면에서 키 변경
	var sw = load("res://scenes/ui/settings_window.tscn").instantiate()
	root.add_child(sw)
	await process_frame
	var tc: TabContainer = sw.get_node("Panel/VBox/TabContainer")
	_assert(tc.has_node("조작"), "Settings window has controls tab")
	_assert(sw._binding_buttons.has("interact") and sw._binding_buttons.has("reload"), "Controls tab lists interact and reload")

	sw.apply_captured_binding("interact", _key(KEY_G))
	_assert(_key(KEY_G).is_action("interact") and not _key(KEY_E).is_action("interact"), "Rebinding interact to G replaces E")
	_assert(_has_joy_button("interact", JOY_BUTTON_A), "Rebinding keeps gamepad binding")
	_assert(root.get_node("GameSettings").custom_bindings.has("interact"), "Custom binding is stored in GameSettings")

	sw.apply_captured_binding("interact", _key(KEY_R))
	_assert(_key(KEY_R).is_action("interact"), "Interact rebound to R")
	_assert(not _key(KEY_R).is_action("reload") and _key(KEY_G).is_action("reload"), "Conflicting reload receives interact's previous key (swap)")

	var exported: Dictionary = InputBindings.export_custom_bindings()
	InputBindings.reset_all()
	_assert(_key(KEY_E).is_action("interact") and _key(KEY_R).is_action("reload"), "reset_all restores defaults")
	InputBindings.apply_custom_bindings(exported)
	_assert(_key(KEY_R).is_action("interact") and _key(KEY_G).is_action("reload"), "Exported bindings round-trip")

	sw.apply_captured_binding("map", _key(KEY_K))
	_assert(_key(KEY_K).is_action("map_toggle"), "Rebinding map also updates map_toggle mirror")

	InputBindings.reset_all()
	root.get_node("GameSettings").save_input_bindings()
	_assert(root.get_node("GameSettings").custom_bindings.is_empty(), "Defaults export as no custom bindings")
	sw.queue_free()

	print("=== Input Binding Test Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
