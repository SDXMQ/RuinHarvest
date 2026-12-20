# res://scenes/ui/settings_window.gd
extends Control

@onready var fullscreen_btn: CheckButton = $Panel/VBox/TabContainer/비디오/VBox/FullscreenBtn
@onready var resolution_opt: OptionButton = $Panel/VBox/TabContainer/비디오/VBox/ResolutionOpt
@onready var master_lbl: Label = $Panel/VBox/TabContainer/오디오/VBox/MasterLbl
@onready var master_vol: HSlider = $Panel/VBox/TabContainer/오디오/VBox/MasterVol
@onready var bgm_lbl: Label = $Panel/VBox/TabContainer/오디오/VBox/BGMLbl
@onready var bgm_vol: HSlider = $Panel/VBox/TabContainer/오디오/VBox/BGMVol
@onready var sfx_lbl: Label = $Panel/VBox/TabContainer/오디오/VBox/SFXLbl
@onready var sfx_vol: HSlider = $Panel/VBox/TabContainer/오디오/VBox/SFXVol

@onready var log_label: Label = $Panel/VBox/TabContainer/게임플레이/VBox/LogLabel
@onready var log_count_slider: HSlider = $Panel/VBox/TabContainer/게임플레이/VBox/LogCountSlider
@onready var movement_mode_opt: OptionButton = $Panel/VBox/TabContainer/게임플레이/VBox/MovementModeOpt

signal window_closed

var resolutions: Array[Vector2i] = [
	Vector2i(640, 360),
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440)
]

var integer_scale_btn: CheckButton = null
var _auto_update_btn: CheckButton = null
var _pin_legacy_btn: CheckButton = null
var _binding_buttons: Dictionary = {} # action id -> Button (키보드·마우스)
var _pad_binding_buttons: Dictionary = {} # action id -> Button (게임패드)
var _capturing_action: String = ""
var _capturing_pad: bool = false
var _pad_axis_rest: Dictionary = {} # Vector2i(device, axis) -> 지정 시작 때 축 값(가만히 있어도 -1인 트리거 대비)
var _controls_hint: Label = null

const VersionManagerWindowScript = preload("res://scenes/ui/version_manager_window.gd")
const PatchNotesWindowScript = preload("res://scenes/ui/patch_notes_window.gd")

func _ready() -> void:
	# 초기화
	var is_fs: bool = GameSettings.fullscreen if GameSettings else false
	if DisplayServer.get_name() != "headless":
		var win_mode := DisplayServer.window_get_mode()
		is_fs = (win_mode == DisplayServer.WINDOW_MODE_FULLSCREEN or win_mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		if GameSettings:
			GameSettings.fullscreen = is_fs
	fullscreen_btn.button_pressed = is_fs
	
	resolution_opt.clear()
	for i in range(resolutions.size()):
		var res: Vector2i = resolutions[i]
		var suffix := ""
		if res == Vector2i(640, 360):
			suffix = " (0.5x 픽셀)"
		elif res == Vector2i(1280, 720):
			suffix = " (1x 정수 기준)"
		elif res == Vector2i(2560, 1440):
			suffix = " (2x 정수 배율)"
		resolution_opt.add_item("%d x %d%s" % [res.x, res.y, suffix])
		if GameSettings == null and DisplayServer.window_get_size() == res:
			resolution_opt.selected = i
	if GameSettings:
		resolution_opt.selected = clampi(GameSettings.resolution_index, 0, resolutions.size() - 1)

	var video_vbox: VBoxContainer = get_node_or_null("Panel/VBox/TabContainer/비디오/VBox") as VBoxContainer
	if video_vbox:
		integer_scale_btn = CheckButton.new()
		integer_scale_btn.name = "IntegerScaleBtn"
		integer_scale_btn.text = "정수 배율 픽셀 스케일링 (Integer Scale)"
		integer_scale_btn.tooltip_text = "2560x1440 이상(2x+) 해상도에서 정수 배율 픽셀 스케일링을 적용합니다. 1080p/1200p 구간에서는 검은 여백 방지를 위해 자동으로 화면을 채웁니다."
		var is_int_scale: bool = GameSettings.integer_scaling if GameSettings else (get_tree() != null and get_tree().root != null and get_tree().root.content_scale_stretch == Window.CONTENT_SCALE_STRETCH_INTEGER)
		integer_scale_btn.button_pressed = is_int_scale
		integer_scale_btn.toggled.connect(_on_integer_scale_toggled)
		video_vbox.add_child(integer_scale_btn)
		if Engine.is_embedded_in_editor():
			var embed_lbl := Label.new()
			embed_lbl.name = "EmbeddedHintLabel"
			embed_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			embed_lbl.text = "에디터 내장 실행 모드에서는 창 크기 변경이 제한됩니다. 상단 창 분리 또는 독립 실행 시 자유롭게 크기 변경 가능합니다."
			embed_lbl.add_theme_font_size_override("font_size", 11)
			embed_lbl.add_theme_color_override("font_color", Color(0.88, 0.80, 0.55))
			video_vbox.add_child(embed_lbl)
		_add_setting_toggle(video_vbox, "PostProcessBtn", "후처리 효과 (비네트·블룸·색수차)", "enable_post_process",
			"화면 후처리 셰이더를 켜거나 끕니다. 저사양 PC에서는 끄면 프레임이 개선됩니다.")
		_add_setting_toggle(video_vbox, "ShowFpsBtn", "성능 정보 표시 (FPS·좌표)", "show_fps",
			"레이드 화면 우상단에 FPS와 현재 좌표를 표시합니다.")
	var gameplay_vbox: VBoxContainer = get_node_or_null("Panel/VBox/TabContainer/게임플레이/VBox") as VBoxContainer
	if gameplay_vbox:
		_add_setting_toggle(gameplay_vbox, "ScreenShakeBtn", "화면 흔들림", "screen_shake",
			"폭발·피격·사격 시 화면 흔들림을 켜거나 끕니다. 멀미가 있다면 끄는 것을 권장합니다.")
		_setup_language_option(gameplay_vbox)
			
	# 로그 개수 슬라이더 초기화
	if GameSettings:
		log_count_slider.value = GameSettings.max_event_logs
		log_label.text = "이벤트 로그 최대 개수: %d개" % GameSettings.max_event_logs
		GameSettings.ensure_audio_buses()
		master_vol.value = GameSettings.master_volume
		bgm_vol.value = GameSettings.bgm_volume
		sfx_vol.value = GameSettings.sfx_volume
	_update_audio_labels()
	if movement_mode_opt:
		movement_mode_opt.clear()
		movement_mode_opt.add_item("기본 이동 (화면 상하좌우 WASD)")
		movement_mode_opt.add_item("시선 기준 이동 (W: 마우스 방향으로 전진)")
		movement_mode_opt.selected = clampi(GameSettings.movement_mode, 0, 1) if GameSettings else 0
			
	# 시그널 연결
	fullscreen_btn.toggled.connect(_on_fullscreen_toggled)
	resolution_opt.item_selected.connect(_on_resolution_selected)
	
	master_vol.value_changed.connect(func(v: float): _on_volume_changed("Master", v))
	bgm_vol.value_changed.connect(func(v: float): _on_volume_changed("BGM", v))
	sfx_vol.value_changed.connect(func(v: float): _on_volume_changed("SFX", v))
	
	log_count_slider.value_changed.connect(_on_log_count_changed)
	if movement_mode_opt:
		movement_mode_opt.item_selected.connect(_on_movement_mode_selected)
	
	var close_btn = $Panel/VBox/Header/CloseBtn
	if close_btn:
		close_btn.pressed.connect(_on_close_pressed)
	_setup_controls_tab()
	_setup_version_tab()

## 씬에 있던 언어 선택(비활성 상태)을 살려 한국어/English 중 고르면 바로 적용·저장한다.
## 언어 선택 문구는 어느 언어에서도 알아볼 수 있게 번역하지 않는다.
func _setup_language_option(parent: Control) -> void:
	var opt := parent.get_node_or_null("LanguageOpt") as OptionButton
	if opt == null:
		return
	var lbl := parent.get_node_or_null("Label") as Label
	if lbl:
		lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	opt.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	opt.disabled = false
	opt.clear()
	var current: String = GameSettings.language if GameSettings else "ko"
	for i in I18nManager.SUPPORTED_LANGUAGES.size():
		var lang: Dictionary = I18nManager.SUPPORTED_LANGUAGES[i]
		opt.add_item(String(lang["label"]))
		if lang["code"] == current:
			opt.selected = i
	opt.item_selected.connect(func(idx: int):
		I18nManager.set_language(String(I18nManager.SUPPORTED_LANGUAGES[idx]["code"]))
	)

## GameSettings의 bool 속성 하나를 즉시 저장되는 CheckButton으로 연결한다.
func _add_setting_toggle(parent: Control, node_name: String, label_text: String, setting_key: String, tooltip: String = "") -> CheckButton:
	var btn := CheckButton.new()
	btn.name = node_name
	btn.text = label_text
	btn.tooltip_text = tooltip
	btn.button_pressed = bool(GameSettings.get(setting_key)) if GameSettings else false
	btn.toggled.connect(func(on: bool):
		if GameSettings:
			GameSettings.set(setting_key, on)
			GameSettings.save_settings()
	)
	parent.add_child(btn)
	return btn

func _setup_controls_tab() -> void:
	var tab_cont := get_node_or_null("Panel/VBox/TabContainer") as TabContainer
	if not tab_cont or tab_cont.has_node("조작"):
		return
	var margin := MarginContainer.new()
	margin.name = "조작"
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 10)
	tab_cont.add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	_controls_hint = Label.new()
	_controls_hint.name = "ControlsHint"
	_controls_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_controls_hint.add_theme_font_size_override("font_size", 11)
	vbox.add_child(_controls_hint)
	_set_controls_hint("")

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	var grid := GridContainer.new()
	grid.name = "BindingGrid"
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 4)
	scroll.add_child(grid)
	for header in ["", "키보드·마우스", "게임패드"]:
		var h := Label.new()
		h.text = header
		h.add_theme_font_size_override("font_size", 11)
		h.add_theme_color_override("font_color", Color(0.75, 0.75, 0.7))
		grid.add_child(h)
	for spec in InputBindings.ACTIONS:
		var action: String = spec["id"]
		var lbl := Label.new()
		lbl.text = String(spec["label"])
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 12)
		grid.add_child(lbl)
		var btn := Button.new()
		btn.name = "Bind_" + action
		btn.custom_minimum_size = Vector2(150, 24)
		btn.add_theme_font_size_override("font_size", 12)
		if bool(spec.get("rebind", false)):
			btn.text = InputBindings.get_binding_text(action)
			btn.pressed.connect(_begin_capture.bind(action))
			_binding_buttons[action] = btn
		else:
			# 일시정지(Esc)·스틱 조준은 키보드·마우스 쪽을 바꾸지 않는다
			btn.text = InputBindings.get_binding_text(action) if not InputBindings.get_kbm_events(action).is_empty() else "-"
			btn.disabled = true
		grid.add_child(btn)
		var pad_btn := Button.new()
		pad_btn.name = "PadBind_" + action
		pad_btn.custom_minimum_size = Vector2(110, 24)
		pad_btn.add_theme_font_size_override("font_size", 12)
		pad_btn.text = InputBindings.get_pad_binding_text(action)
		pad_btn.pressed.connect(_begin_pad_capture.bind(action))
		grid.add_child(pad_btn)
		_pad_binding_buttons[action] = pad_btn

	var reset_btn := Button.new()
	reset_btn.name = "ResetBindingsBtn"
	reset_btn.text = "모든 조작 기본값으로 복원"
	reset_btn.pressed.connect(func():
		_capturing_action = ""
		_capturing_pad = false
		InputBindings.reset_all()
		if GameSettings:
			GameSettings.save_input_bindings()
		_refresh_binding_buttons()
		_set_controls_hint("모든 조작을 기본값으로 되돌렸습니다.")
	)
	vbox.add_child(reset_btn)

	# 버전 탭보다 앞에 배치
	var ver_tab := tab_cont.get_node_or_null("버전_레거시")
	if ver_tab:
		tab_cont.move_child(margin, ver_tab.get_index())

func _set_controls_hint(msg: String) -> void:
	if not _controls_hint:
		return
	if msg == "":
		msg = "버튼을 누른 뒤 새 키나 마우스 버튼을 입력하세요 (Esc: 취소). 게임패드는 PAD 번호로 지정합니다. 패드마다 버튼 번호가 다르니 직접 눌러 맞추세요."
	_controls_hint.text = msg

func _refresh_binding_buttons() -> void:
	for action in _binding_buttons.keys():
		var btn: Button = _binding_buttons[action]
		if is_instance_valid(btn):
			btn.text = InputBindings.get_binding_text(action)
	for action in _pad_binding_buttons.keys():
		var pad_btn: Button = _pad_binding_buttons[action]
		if is_instance_valid(pad_btn):
			pad_btn.text = InputBindings.get_pad_binding_text(action)

func _begin_capture(action: String) -> void:
	_refresh_binding_buttons()
	_capturing_action = action
	_capturing_pad = false
	var btn: Button = _binding_buttons.get(action)
	if btn:
		btn.text = "[ 입력 대기... ]"
	_set_controls_hint("'%s'에 지정할 키나 마우스 버튼을 누르세요. (Esc: 취소)" % String(InputBindings.get_action_spec(action).get("label", action)))

## 키 지정 확정. 다른 액션이 같은 입력을 쓰고 있으면 두 액션의 입력을 맞바꾼다.
func apply_captured_binding(action: String, ev: InputEvent) -> void:
	var new_ev: InputEvent = InputBindings.deserialize_event(InputBindings.serialize_event(ev))
	if new_ev == null:
		return
	var previous: Array = InputBindings.get_kbm_events(action)
	var conflict := InputBindings.find_conflict(action, new_ev)
	InputBindings.set_kbm_events(action, [new_ev])
	var msg := "'%s' → %s" % [String(InputBindings.get_action_spec(action).get("label", action)), InputBindings.event_to_text(new_ev)]
	if conflict != "":
		var remaining: Array = []
		for e in InputBindings.get_kbm_events(conflict):
			if InputBindings.find_conflict(conflict, e) != action:
				remaining.append(e)
		if remaining.is_empty() and previous.size() > 0:
			remaining.append(previous[0])
		InputBindings.set_kbm_events(conflict, remaining)
		msg += "  (겹치던 '%s'은(는) %s(으)로 변경)" % [String(InputBindings.get_action_spec(conflict).get("label", conflict)), InputBindings.get_binding_text(conflict)]
	if GameSettings:
		GameSettings.save_input_bindings()
	_refresh_binding_buttons()
	_set_controls_hint(msg)

func _begin_pad_capture(action: String) -> void:
	_refresh_binding_buttons()
	_capturing_action = action
	_capturing_pad = true
	_pad_axis_rest.clear()
	for device in Input.get_connected_joypads():
		for axis in JOY_AXIS_MAX:
			_pad_axis_rest[Vector2i(device, axis)] = Input.get_joy_axis(device, axis)
	var btn: Button = _pad_binding_buttons.get(action)
	if btn:
		btn.text = "[ 입력 대기... ]"
	_set_controls_hint("'%s'에 지정할 패드 버튼을 누르거나 스틱·트리거를 끝까지 미세요. (Esc: 취소)" % String(InputBindings.get_action_spec(action).get("label", action)))

## 패드 지정 확정. 다른 액션이 같은 입력을 쓰고 있으면 두 액션의 입력을 맞바꾼다.
func apply_captured_pad_binding(action: String, ev: InputEvent) -> void:
	var new_ev: InputEvent = InputBindings.deserialize_event(InputBindings.serialize_event(ev))
	if new_ev == null or not InputBindings.is_pad_event(new_ev):
		return
	var previous: Array = InputBindings.get_pad_events(action)
	var conflict := InputBindings.find_pad_conflict(action, new_ev)
	InputBindings.set_pad_events(action, [new_ev])
	var msg := "'%s' → %s" % [String(InputBindings.get_action_spec(action).get("label", action)), InputBindings.event_to_text(new_ev)]
	if conflict != "":
		var remaining: Array = []
		for e in InputBindings.get_pad_events(conflict):
			if InputBindings.find_pad_conflict(conflict, e) != action:
				remaining.append(e)
		if remaining.is_empty() and previous.size() > 0:
			remaining.append(previous[0])
		InputBindings.set_pad_events(conflict, remaining)
		msg += "  (겹치던 '%s'은(는) %s(으)로 변경)" % [String(InputBindings.get_action_spec(conflict).get("label", conflict)), InputBindings.get_pad_binding_text(conflict)]
	if GameSettings:
		GameSettings.save_input_bindings()
	_refresh_binding_buttons()
	_set_controls_hint(msg)

## 패드 지정 중 받은 입력이 지정할 만한 것이면 true(버튼 누름, 또는 축을 충분히 민 경우).
func _is_pad_capture_event(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return event.pressed
	if event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		var rest: float = float(_pad_axis_rest.get(Vector2i(m.device, int(m.axis)), 0.0))
		return absf(m.axis_value) >= InputBindings.PAD_AXIS_CAPTURE_THRESHOLD and absf(m.axis_value - rest) >= InputBindings.PAD_AXIS_CAPTURE_THRESHOLD
	return false

func _setup_version_tab() -> void:
	var tab_cont := get_node_or_null("Panel/VBox/TabContainer") as TabContainer
	if not tab_cont or tab_cont.has_node("버전/레거시"):
		return
	var margin := MarginContainer.new()
	margin.name = "버전_레거시"
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_bottom", 16)
	tab_cont.add_child(margin)
	tab_cont.set_tab_title(tab_cont.get_tab_count() - 1, "버전/레거시")

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	var ver_lbl := Label.new()
	ver_lbl.text = "현재 빌드 버전: %s" % VersionUtils.get_version_tag()
	ver_lbl.add_theme_font_size_override("font_size", 14)
	ver_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
	vbox.add_child(ver_lbl)

	_auto_update_btn = CheckButton.new()
	_auto_update_btn.text = "부팅 시 자동 업데이트 확인"
	_auto_update_btn.button_pressed = GameSettings.auto_update_enabled if GameSettings else true
	_auto_update_btn.toggled.connect(func(on: bool):
		if GameSettings:
			GameSettings.auto_update_enabled = on
			if on:
				GameSettings.pinned_version_tag = ""
				if _pin_legacy_btn:
					_pin_legacy_btn.set_pressed_no_signal(false)
			GameSettings.save_settings()
	)
	vbox.add_child(_auto_update_btn)

	_pin_legacy_btn = CheckButton.new()
	_pin_legacy_btn.text = "현재(레거시) 버전 유지 고정 (LEGACY LOCK)"
	_pin_legacy_btn.button_pressed = (GameSettings.pinned_version_tag != "") if GameSettings else false
	_pin_legacy_btn.toggled.connect(func(on: bool):
		if GameSettings:
			if on:
				GameSettings.pinned_version_tag = VersionUtils.get_version_tag()
				GameSettings.auto_update_enabled = false
				if _auto_update_btn:
					_auto_update_btn.set_pressed_no_signal(false)
			else:
				GameSettings.pinned_version_tag = ""
			GameSettings.save_settings()
	)
	vbox.add_child(_pin_legacy_btn)

	var pn_btn := Button.new()
	pn_btn.text = "패치노트 보기"
	if UiIconManager:
		UiIconManager.set_button(pn_btn, "book", "패치노트 보기", 15)
	pn_btn.pressed.connect(func():
		var pn := PatchNotesWindowScript.new()
		add_child(pn)
	)
	vbox.add_child(pn_btn)

	var vm_btn := Button.new()
	vm_btn.text = "레거시 버전 관리 / 백업 복원"
	if UiIconManager:
		UiIconManager.set_button(vm_btn, "shield", "레거시 버전 관리 / 백업 복원", 15)
	vm_btn.pressed.connect(func():
		var vm := VersionManagerWindowScript.new()
		add_child(vm)
	)
	vbox.add_child(vm_btn)

func _on_movement_mode_selected(index: int) -> void:
	if GameSettings:
		GameSettings.movement_mode = clampi(index, 0, 1)
		GameSettings.save_settings()

func _on_log_count_changed(value: float) -> void:
	var count = int(value)
	log_label.text = "이벤트 로그 최대 개수: %d개" % count
	if GameSettings:
		GameSettings.max_event_logs = count
		GameSettings.save_settings()

func _on_fullscreen_toggled(toggled_on: bool) -> void:
	if GameSettings:
		GameSettings.fullscreen = toggled_on
		GameSettings.apply_display_settings()
		GameSettings.save_settings()
	elif DisplayServer.get_name() != "headless":
		if toggled_on:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)

func _on_integer_scale_toggled(toggled_on: bool) -> void:
	if GameSettings:
		GameSettings.integer_scaling = toggled_on
		GameSettings.apply_content_scale_stretch()
		GameSettings.save_settings()
	elif get_tree() and get_tree().root:
		get_tree().root.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER if toggled_on else Window.CONTENT_SCALE_STRETCH_FRACTIONAL

func _on_resolution_selected(index: int) -> void:
	var res: Vector2i = resolutions[index]
	if GameSettings:
		GameSettings.resolution_index = index
		if GameSettings.fullscreen:
			GameSettings.fullscreen = false
			if fullscreen_btn:
				fullscreen_btn.set_pressed_no_signal(false)
		GameSettings.apply_display_settings()
		GameSettings.save_settings()
	elif DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, false)
		DisplayServer.window_set_size(res)

func _update_audio_labels() -> void:
	if master_lbl and master_vol:
		master_lbl.text = "마스터 볼륨 (Master Volume): %d%%" % int(round(master_vol.value * 100.0))
	if bgm_lbl and bgm_vol:
		bgm_lbl.text = "배경음악 (BGM Volume): %d%%" % int(round(bgm_vol.value * 100.0))
	if sfx_lbl and sfx_vol:
		sfx_lbl.text = "효과음 (SFX Volume): %d%%" % int(round(sfx_vol.value * 100.0))

func _on_volume_changed(bus_name: String, value: float) -> void:
	var clamped: float = clampf(value, 0.0, 1.0)
	if GameSettings:
		if bus_name == "Master":
			GameSettings.master_volume = clamped
		elif bus_name == "BGM":
			GameSettings.bgm_volume = clamped
		elif bus_name == "SFX":
			GameSettings.sfx_volume = clamped
		GameSettings.apply_audio_settings()
		GameSettings.save_settings()
	else:
		var idx: int = AudioServer.get_bus_index(bus_name)
		if idx != -1:
			AudioServer.set_bus_mute(idx, clamped <= 0.001)
			AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(clamped, 0.0001)))
	_update_audio_labels()

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _capturing_action != "" and _capturing_pad:
		if InputBindings.is_pad_event(event):
			# 지정 중에는 패드 입력이 메뉴 이동·버튼 누름으로 새지 않게 모두 막는다
			if _is_pad_capture_event(event):
				var pad_action := _capturing_action
				_capturing_action = ""
				_capturing_pad = false
				apply_captured_pad_binding(pad_action, event)
			if get_viewport():
				get_viewport().set_input_as_handled()
		elif event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE):
			_capturing_action = ""
			_capturing_pad = false
			_refresh_binding_buttons()
			_set_controls_hint("변경을 취소했습니다.")
			if get_viewport():
				get_viewport().set_input_as_handled()
		return
	if _capturing_action != "":
		var is_key: bool = event is InputEventKey and event.pressed and not event.echo
		var is_mouse: bool = event is InputEventMouseButton and event.pressed
		if is_key or is_mouse:
			var action := _capturing_action
			_capturing_action = ""
			if is_key and (event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE):
				_refresh_binding_buttons()
				_set_controls_hint("변경을 취소했습니다.")
			else:
				apply_captured_binding(action, event)
			if get_viewport():
				get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE or event.is_action_pressed("pause"):
			_on_close_pressed()
			if get_viewport():
				get_viewport().set_input_as_handled()

func _on_close_pressed() -> void:
	queue_free()
	window_closed.emit()
