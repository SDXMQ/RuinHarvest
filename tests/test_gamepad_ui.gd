extends SceneTree

## 게임패드 메뉴 포커스 + HUD 키 배지 회귀 테스트
## 실행: godot --headless --path . -s tests/test_gamepad_ui.gd

var _passed: int = 0
var _failed: int = 0

func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		print("  [FAIL] ", label)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	_test_find_candidate()
	await _test_focus_on_pad_input()
	_test_key_badge()
	print("[test_gamepad_ui] passed=%d failed=%d" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _make_button(parent: Node, n: String) -> Button:
	var b := Button.new()
	b.name = n
	b.text = n
	parent.add_child(b)
	return b

func _test_find_candidate() -> void:
	var focus_script: Script = load("res://systems/gamepad_ui_focus.gd")
	var holder := Control.new()
	root.add_child(holder)
	var back_menu := VBoxContainer.new()
	holder.add_child(back_menu)
	var back_btn := _make_button(back_menu, "Back")
	var popup := VBoxContainer.new()
	holder.add_child(popup)
	var disabled_btn := _make_button(popup, "Disabled")
	disabled_btn.disabled = true
	var ok_btn := _make_button(popup, "Ok")
	var hidden_btn := _make_button(popup, "Hidden")
	hidden_btn.visible = false

	var found: Control = focus_script.find_focus_candidate(holder)
	_check(found == ok_btn, "나중에 열린 창의 보이는·활성 버튼을 고름 (got %s)" % (found.name if found else "null"))

	popup.visible = false
	found = focus_script.find_focus_candidate(holder)
	_check(found == back_btn, "위 창이 닫히면 아래 메뉴 버튼을 고름")

	back_btn.focus_mode = Control.FOCUS_NONE
	found = focus_script.find_focus_candidate(holder)
	_check(found == null, "포커스 불가 버튼만 있으면 null")
	holder.queue_free()

func _test_focus_on_pad_input() -> void:
	var focus_node: Node = root.get_node_or_null("GamepadUIFocus")
	_check(focus_node != null, "GamepadUIFocus 오토로드 등록")
	var holder := VBoxContainer.new()
	root.add_child(holder)
	var a := _make_button(holder, "A")
	_make_button(holder, "B")
	await process_frame
	root.gui_release_focus()

	var ev := InputEventJoypadButton.new()
	ev.button_index = JOY_BUTTON_DPAD_DOWN
	ev.pressed = true
	root.push_input(ev)
	await process_frame
	_check(root.gui_get_focus_owner() == a, "메뉴 화면에서 패드 입력 시 첫 버튼에 포커스")

	# 키보드·마우스 입력은 포커스를 건드리지 않는다
	root.gui_release_focus()
	var key := InputEventKey.new()
	key.keycode = KEY_DOWN
	key.pressed = true
	root.push_input(key)
	await process_frame
	_check(root.gui_get_focus_owner() == null, "키보드 입력은 자동 포커스하지 않음")

	# 레이드 중(플레이어 있음, UI 차단 아님)에는 패드 입력 시 포커스를 해제
	var fake_player := Node2D.new()
	fake_player.set_script(_fake_player_script())
	fake_player.add_to_group("player")
	root.add_child(fake_player)
	a.grab_focus()
	root.push_input(ev)
	await process_frame
	_check(root.gui_get_focus_owner() == null, "레이드 조작 중 패드 입력은 HUD 포커스 해제")

	# 인벤토리 등 UI가 열려 있으면(ui_input_blocked) 다시 메뉴처럼 포커스
	fake_player.set("ui_input_blocked", true)
	root.push_input(ev)
	await process_frame
	_check(root.gui_get_focus_owner() == a, "UI 열림 상태에서는 패드로 포커스")

	fake_player.queue_free()
	holder.queue_free()
	await process_frame

func _fake_player_script() -> GDScript:
	var s := GDScript.new()
	s.source_code = "extends Node2D\nvar ui_input_blocked: bool = false\n"
	s.reload()
	return s

func _test_key_badge() -> void:
	var gs: Node = root.get_node("GameSettings")
	var HudTacticalHelper: Script = load("res://scenes/ui/hud_tactical_helper.gd")
	gs.setup_default_input_map()
	_check(HudTacticalHelper.key_badge("weapon_slot_1", "1") == "1", "기본 1번 슬롯 배지 = 1")
	_check(HudTacticalHelper.key_badge("quick_bleed", "5") == "5", "기본 지혈 슬롯 배지 = 5")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_Z
	InputBindings.set_kbm_events("quick_bleed", [ev])
	_check(HudTacticalHelper.key_badge("quick_bleed", "5") == "Z", "재지정하면 배지도 Z로 바뀜")
	_check(HudTacticalHelper.key_badge("no_such_action", "N") == "N", "없는 액션은 기본 표기")
	InputBindings.reset_all()
