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

	# 게임패드: PAD #번호로 다시 지정
	_assert(sw._pad_binding_buttons.has("pause") and sw._pad_binding_buttons.has("aim_left"), "Controls tab lists pad bindings for every action")
	_assert(InputBindings.get_pad_binding_text("interact") == "PAD #0", "interact pad text shows PAD #0 (Xbox A)")
	_assert(InputBindings.get_pad_binding_text("attack") == "PAD 축 5+", "attack pad text shows right trigger axis")
	sw.apply_captured_pad_binding("interact", InputBindings.make_pad_button_event(7))
	_assert(_has_joy_button("interact", 7) and not _has_joy_button("interact", JOY_BUTTON_A), "Pad rebinding interact to PAD #7 replaces A")
	_assert(_key(KEY_R).is_action("interact"), "Pad rebinding keeps keyboard binding")
	_assert(_has_joy_button("sprint", JOY_BUTTON_A), "Conflicting sprint (PAD #7) receives interact's previous pad button (swap)")
	sw.apply_captured_pad_binding("attack", InputBindings.make_pad_button_event(5))
	_assert(_has_joy_button("attack", 5), "Attack can be bound to a pad button (generic pads with digital triggers)")
	_assert(root.get_node("GameSettings").custom_pad_bindings.has("interact"), "Custom pad binding is stored in GameSettings")
	var pad_exported: Dictionary = InputBindings.export_custom_pad_bindings()
	InputBindings.reset_all()
	_assert(_has_joy_button("interact", JOY_BUTTON_A) and _has_joy_button("sprint", JOY_BUTTON_LEFT_STICK), "reset_all restores pad defaults")
	InputBindings.apply_custom_pad_bindings(pad_exported)
	_assert(_has_joy_button("interact", 7) and _has_joy_button("attack", 5), "Exported pad bindings round-trip")
	var axis_ev := InputBindings.deserialize_event(InputBindings.serialize_event(InputBindings.make_pad_axis_event(JOY_AXIS_RIGHT_Y, -1.0)))
	_assert(axis_ev is InputEventJoypadMotion and axis_ev.axis == JOY_AXIS_RIGHT_Y and axis_ev.axis_value < 0.0, "Pad axis event serializes with direction")

	InputBindings.reset_all()
	root.get_node("GameSettings").save_input_bindings()
	_assert(root.get_node("GameSettings").custom_bindings.is_empty(), "Defaults export as no custom bindings")
	_assert(root.get_node("GameSettings").custom_pad_bindings.is_empty(), "Default pad bindings export as nothing")
	sw.queue_free()

	print("=== Input Binding Test Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
