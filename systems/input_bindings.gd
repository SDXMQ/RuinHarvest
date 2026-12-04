# res://systems/input_bindings.gd
class_name InputBindings
extends RefCounted

## 게임 조작의 단일 출처.
## - 각 액션의 기본 키보드/마우스/게임패드 입력을 InputMap에 등록
## - 키보드·마우스 입력은 플레이어가 다시 지정할 수 있고, 결과는 GameSettings.custom_bindings로 저장
## - 게임패드 입력은 고정(Xbox 배치 기준, 다른 패드는 SDL 매핑으로 동일 위치)

const STICK_DEADZONE: float = 0.25

## id: InputMap 액션 이름 / label: 설정 화면 표시 이름 / rebind: 설정 화면에서 변경 가능 여부
## keys: 물리 키코드 / mouse: 마우스 버튼 / joy_buttons: 패드 버튼 / joy_axes: [축, 방향(-1/1)]
const ACTIONS: Array = [
	{"id": "move_up", "label": "이동: 위", "rebind": true, "keys": [KEY_W, KEY_UP], "joy_axes": [[JOY_AXIS_LEFT_Y, -1]]},
	{"id": "move_down", "label": "이동: 아래", "rebind": true, "keys": [KEY_S, KEY_DOWN], "joy_axes": [[JOY_AXIS_LEFT_Y, 1]]},
	{"id": "move_left", "label": "이동: 왼쪽", "rebind": true, "keys": [KEY_A, KEY_LEFT], "joy_axes": [[JOY_AXIS_LEFT_X, -1]]},
	{"id": "move_right", "label": "이동: 오른쪽", "rebind": true, "keys": [KEY_D, KEY_RIGHT], "joy_axes": [[JOY_AXIS_LEFT_X, 1]]},
	{"id": "sprint", "label": "질주", "rebind": true, "keys": [KEY_SHIFT], "joy_buttons": [JOY_BUTTON_LEFT_STICK]},
	{"id": "crouch", "label": "앉기 / 은신", "rebind": true, "keys": [KEY_CTRL], "joy_buttons": [JOY_BUTTON_B]},
	{"id": "attack", "label": "공격 / 사격", "rebind": true, "mouse": [MOUSE_BUTTON_LEFT], "joy_axes": [[JOY_AXIS_TRIGGER_RIGHT, 1]]},
	{"id": "aim", "label": "정조준 (ADS)", "rebind": true, "mouse": [MOUSE_BUTTON_RIGHT], "joy_axes": [[JOY_AXIS_TRIGGER_LEFT, 1]]},
	{"id": "reload", "label": "재장전", "rebind": true, "keys": [KEY_R], "joy_buttons": [JOY_BUTTON_X]},
	{"id": "interact", "label": "상호작용 / 루팅", "rebind": true, "keys": [KEY_E], "joy_buttons": [JOY_BUTTON_A]},
	{"id": "weapon_next", "label": "다음 무기", "rebind": true, "mouse": [MOUSE_BUTTON_WHEEL_DOWN], "joy_buttons": [JOY_BUTTON_RIGHT_SHOULDER]},
	{"id": "weapon_prev", "label": "이전 무기", "rebind": true, "mouse": [MOUSE_BUTTON_WHEEL_UP], "joy_buttons": [JOY_BUTTON_LEFT_SHOULDER]},
	{"id": "weapon_slot_1", "label": "주무기 1", "rebind": true, "keys": [KEY_1, KEY_KP_1]},
	{"id": "weapon_slot_2", "label": "주무기 2", "rebind": true, "keys": [KEY_2, KEY_KP_2]},
	{"id": "weapon_slot_3", "label": "보조 무기", "rebind": true, "keys": [KEY_3, KEY_KP_3]},
	{"id": "weapon_slot_4", "label": "투척 무기", "rebind": true, "keys": [KEY_4, KEY_KP_4]},
	{"id": "quick_bleed", "label": "퀵슬롯: 붕대/지혈", "rebind": true, "keys": [KEY_5, KEY_KP_5], "joy_buttons": [JOY_BUTTON_DPAD_LEFT]},
	{"id": "quick_heal", "label": "퀵슬롯: 치료킷", "rebind": true, "keys": [KEY_6, KEY_KP_6], "joy_buttons": [JOY_BUTTON_DPAD_RIGHT]},
	{"id": "quick_food", "label": "퀵슬롯: 식량", "rebind": true, "keys": [KEY_7, KEY_KP_7]},
	{"id": "quick_water", "label": "퀵슬롯: 식수", "rebind": true, "keys": [KEY_8, KEY_KP_8]},
	{"id": "flashlight", "label": "손전등", "rebind": true, "keys": [KEY_F], "joy_buttons": [JOY_BUTTON_DPAD_UP]},
	{"id": "nvg", "label": "야간투시경", "rebind": true, "keys": [KEY_N], "joy_buttons": [JOY_BUTTON_DPAD_DOWN]},
	{"id": "inventory", "label": "인벤토리", "rebind": true, "keys": [KEY_TAB, KEY_I], "joy_buttons": [JOY_BUTTON_Y]},
	{"id": "crafting", "label": "현장 제작", "rebind": true, "keys": [KEY_C]},
	{"id": "weapon_mod", "label": "총기 개조", "rebind": true, "keys": [KEY_B]},
	{"id": "map", "label": "전술 지도", "rebind": true, "keys": [KEY_M], "joy_buttons": [JOY_BUTTON_BACK]},
	{"id": "radio", "label": "전술 무전기", "rebind": true, "keys": [KEY_U]},
	{"id": "vehicle_trunk", "label": "차량 트렁크", "rebind": true, "keys": [KEY_T]},
	{"id": "vehicle_horn", "label": "차량 경적", "rebind": true, "keys": [KEY_H], "joy_buttons": [JOY_BUTTON_RIGHT_STICK]},
	{"id": "pause", "label": "일시정지", "rebind": false, "keys": [KEY_ESCAPE], "joy_buttons": [JOY_BUTTON_START]},
	{"id": "aim_left", "label": "조준: 왼쪽", "rebind": false, "joy_axes": [[JOY_AXIS_RIGHT_X, -1]]},
	{"id": "aim_right", "label": "조준: 오른쪽", "rebind": false, "joy_axes": [[JOY_AXIS_RIGHT_X, 1]]},
	{"id": "aim_up", "label": "조준: 위", "rebind": false, "joy_axes": [[JOY_AXIS_RIGHT_Y, -1]]},
	{"id": "aim_down", "label": "조준: 아래", "rebind": false, "joy_axes": [[JOY_AXIS_RIGHT_Y, 1]]},
]

## 같은 키를 공유하던 보조 액션. 원본을 바꾸면 함께 바뀐다.
const MIRRORS: Dictionary = {"map": ["map_toggle"]}

static func get_action_spec(action: String) -> Dictionary:
	for spec in ACTIONS:
		if spec["id"] == action:
			return spec
	return {}

static func get_rebindable_actions() -> Array:
	var out: Array = []
	for spec in ACTIONS:
		if bool(spec.get("rebind", false)):
			out.append(spec)
	return out

static func make_key_event(physical_keycode: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = physical_keycode as Key
	return ev

static func make_mouse_event(button: int) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button as MouseButton
	return ev

static func is_bindable_event(ev: InputEvent) -> bool:
	return ev is InputEventKey or ev is InputEventMouseButton

static func _default_kbm_events(spec: Dictionary) -> Array:
	var out: Array = []
	for k in spec.get("keys", []):
		out.append(make_key_event(int(k)))
	for b in spec.get("mouse", []):
		out.append(make_mouse_event(int(b)))
	return out

static func _default_joy_events(spec: Dictionary) -> Array:
	var out: Array = []
	for b in spec.get("joy_buttons", []):
		var jb := InputEventJoypadButton.new()
		jb.button_index = int(b) as JoyButton
		out.append(jb)
	for pair in spec.get("joy_axes", []):
		var jm := InputEventJoypadMotion.new()
		jm.axis = int(pair[0]) as JoyAxis
		jm.axis_value = float(pair[1])
		out.append(jm)
	return out

static func _action_has_equivalent(action: String, ev: InputEvent) -> bool:
	for existing in InputMap.action_get_events(action):
		if existing.get_class() != ev.get_class():
			continue
		if ev is InputEventKey:
			var ek := existing as InputEventKey
			var nk := ev as InputEventKey
			var e_code: int = ek.physical_keycode if ek.physical_keycode != 0 else ek.keycode
			if e_code == nk.physical_keycode:
				return true
		elif ev is InputEventMouseButton and (existing as InputEventMouseButton).button_index == (ev as InputEventMouseButton).button_index:
			return true
		elif ev is InputEventJoypadButton and (existing as InputEventJoypadButton).button_index == (ev as InputEventJoypadButton).button_index:
			return true
		elif ev is InputEventJoypadMotion and (existing as InputEventJoypadMotion).axis == (ev as InputEventJoypadMotion).axis and signf((existing as InputEventJoypadMotion).axis_value) == signf((ev as InputEventJoypadMotion).axis_value):
			return true
	return false

## 모든 액션을 만들고 기본 입력을 빠짐없이 등록한다(이미 있는 입력은 건드리지 않음).
static func apply_defaults() -> void:
	for spec in ACTIONS:
		var action: String = spec["id"]
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		else:
			InputMap.action_set_deadzone(action, 0.2)
		for ev in _default_kbm_events(spec) + _default_joy_events(spec):
			if not _action_has_equivalent(action, ev):
				InputMap.action_add_event(action, ev)
	for src in MIRRORS.keys():
		for dst in MIRRORS[src]:
			if not InputMap.has_action(dst):
				InputMap.add_action(dst)

## 액션의 키보드·마우스 입력을 events로 교체한다(게임패드 입력은 유지).
static func set_kbm_events(action: String, events: Array) -> void:
	var targets: Array = [action] + Array(MIRRORS.get(action, []))
	for a in targets:
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		for existing in InputMap.action_get_events(a):
			if is_bindable_event(existing):
				InputMap.action_erase_event(a, existing)
		for ev in events:
			InputMap.action_add_event(a, ev)

static func reset_action(action: String) -> void:
	set_kbm_events(action, _default_kbm_events(get_action_spec(action)))

static func reset_all() -> void:
	for spec in get_rebindable_actions():
		reset_action(spec["id"])

## 다른 액션이 이미 같은 입력을 쓰고 있으면 그 액션 id, 없으면 "".
static func find_conflict(action: String, ev: InputEvent) -> String:
	for spec in get_rebindable_actions():
		var other: String = spec["id"]
		if other == action or not InputMap.has_action(other):
			continue
		if _action_has_equivalent(other, ev):
			return other
	return ""

static func get_kbm_events(action: String) -> Array:
	var out: Array = []
	if InputMap.has_action(action):
		for ev in InputMap.action_get_events(action):
			if is_bindable_event(ev):
				out.append(ev)
	return out

# ── 직렬화 ─────────────────────────────────────────────

static func serialize_event(ev: InputEvent) -> Dictionary:
	if ev is InputEventKey:
		var k := ev as InputEventKey
		return {"type": "key", "code": int(k.physical_keycode if k.physical_keycode != 0 else k.keycode)}
	if ev is InputEventMouseButton:
		return {"type": "mouse", "button": int((ev as InputEventMouseButton).button_index)}
	return {}

static func deserialize_event(d: Dictionary) -> InputEvent:
	match String(d.get("type", "")):
		"key":
			return make_key_event(int(d.get("code", 0))) if int(d.get("code", 0)) != 0 else null
		"mouse":
			return make_mouse_event(int(d.get("button", 0))) if int(d.get("button", 0)) != 0 else null
	return null

## 기본값과 다른 액션만 저장한다.
static func export_custom_bindings() -> Dictionary:
	var out: Dictionary = {}
	for spec in get_rebindable_actions():
		var action: String = spec["id"]
		var cur: Array = []
		for ev in get_kbm_events(action):
			cur.append(serialize_event(ev))
		var def: Array = []
		for ev in _default_kbm_events(spec):
			def.append(serialize_event(ev))
		if JSON.stringify(cur) != JSON.stringify(def):
			out[action] = cur
	return out

static func apply_custom_bindings(data: Dictionary) -> void:
	for action in data.keys():
		if get_action_spec(String(action)).is_empty() or not (data[action] is Array):
			continue
		var events: Array = []
		for d in data[action]:
			if d is Dictionary:
				var ev := deserialize_event(d)
				if ev:
					events.append(ev)
		set_kbm_events(String(action), events)

# ── 표시 ──────────────────────────────────────────────

static func event_to_text(ev: InputEvent) -> String:
	if ev is InputEventKey:
		var k := ev as InputEventKey
		var code: int = k.physical_keycode if k.physical_keycode != 0 else k.keycode
		var label := OS.get_keycode_string(code as Key)
		if code >= KEY_KP_0 and code <= KEY_KP_9:
			label = "숫자패드 %d" % (code - KEY_KP_0)
		return label
	if ev is InputEventMouseButton:
		match (ev as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT: return "마우스 좌클릭"
			MOUSE_BUTTON_RIGHT: return "마우스 우클릭"
			MOUSE_BUTTON_MIDDLE: return "마우스 휠 클릭"
			MOUSE_BUTTON_WHEEL_UP: return "휠 위"
			MOUSE_BUTTON_WHEEL_DOWN: return "휠 아래"
			MOUSE_BUTTON_XBUTTON1: return "마우스 4"
			MOUSE_BUTTON_XBUTTON2: return "마우스 5"
		return "마우스 %d" % int((ev as InputEventMouseButton).button_index)
	return ""

static func get_binding_text(action: String) -> String:
	var parts: PackedStringArray = []
	for ev in get_kbm_events(action):
		var t := event_to_text(ev)
		if t != "" and not parts.has(t):
			parts.append(t)
	return " / ".join(parts) if parts.size() > 0 else "(미지정)"

## 첫 번째 키 이름만 짧게(HUD 힌트용).
static func get_primary_text(action: String) -> String:
	var evs := get_kbm_events(action)
	return event_to_text(evs[0]) if evs.size() > 0 else "?"

# ── 게임패드 ───────────────────────────────────────────

## 오른쪽 스틱 조준 벡터. 데드존 안이면 Vector2.ZERO.
static func get_aim_vector() -> Vector2:
	if not InputMap.has_action("aim_right"):
		return Vector2.ZERO
	var v := Input.get_vector("aim_left", "aim_right", "aim_up", "aim_down", STICK_DEADZONE)
	return v

static func has_connected_gamepad() -> bool:
	return Input.get_connected_joypads().size() > 0
