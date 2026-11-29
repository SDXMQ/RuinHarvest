# res://scenes/ui/patch_notes_window.gd
extends Control

## 내장 + GitHub Releases 연동 인게임 패치노트 모달 창

signal window_closed
signal open_version_manager_requested

const RELEASES_LIST_URL: String = "https://api.github.com/repos/SDXMQ/RuinHarvest/releases?per_page=10"
const PatchNotesDataScript = preload("res://systems/patch_notes_data.gd")
const VersionUtilsScript = preload("res://systems/version_utils.gd")

var _panel: PanelContainer = null
var _version_list_vbox: VBoxContainer = null
var _body_rtl: RichTextLabel = null
var _status_lbl: Label = null
var _refresh_btn: Button = null
var _http: HTTPRequest = null

var _notes: Array[Dictionary] = []
var _selected_idx: int = 0
var _version_buttons: Array[Button] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	z_index = 20
	_notes = PatchNotesDataScript.get_local_patch_notes()
	_build_ui()
	_rebuild_version_list()
	select_version(0)
	if not resized.is_connected(_update_panel_size):
		resized.connect(_update_panel_size)
	_update_panel_size.call_deferred()
	if DisplayServer.get_name() != "headless":
		fetch_github_releases()

func _update_panel_size() -> void:
	if not is_instance_valid(_panel):
		return
	var vp_size := size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		vp_size = get_viewport_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		vp_size = Vector2(1280.0, 720.0)
	var pw: float = clampf(vp_size.x - 40.0, 360.0, 780.0)
	var ph: float = clampf(vp_size.y - 40.0, 300.0, 520.0)
	_panel.custom_minimum_size = Vector2(pw, ph)
	_panel.reset_size()

func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.color = Color(0.02, 0.03, 0.04, 0.80)
	add_child(dim)

	var center := CenterContainer.new()
	center.name = "CenterContainer"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_panel = PanelContainer.new()
	_panel.name = "PatchNotesPanel"
	if PixelAssetManager:
		var sb := PixelAssetManager.get_pixel_stylebox("panel", 14.0, 12.0, 14.0, 12.0, 4)
		if sb != null:
			_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)
	_update_panel_size()

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 10)
	_panel.add_child(root_vbox)

	# 헤더
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	root_vbox.add_child(header)

	var title_lbl := Label.new()
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.text = "패치노트 (Patch Notes)  -  현재 %s" % VersionUtilsScript.get_version_tag()
	title_lbl.add_theme_font_size_override("font_size", 18)
	title_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.42))
	header.add_child(title_lbl)
	if UiIconManager:
		UiIconManager.set_label_icon(title_lbl, "book", title_lbl.text, 18, 6, true)

	_refresh_btn = Button.new()
	_refresh_btn.custom_minimum_size = Vector2(130, 32)
	_refresh_btn.text = "GitHub 새로고침"
	if UiIconManager:
		UiIconManager.set_button(_refresh_btn, "refresh", _refresh_btn.text, 14)
	_refresh_btn.pressed.connect(fetch_github_releases)
	header.add_child(_refresh_btn)

	var close_x := Button.new()
	close_x.custom_minimum_size = Vector2(32, 32)
	close_x.text = "X"
	close_x.pressed.connect(_on_close_pressed)
	header.add_child(close_x)

	var sep1 := HSeparator.new()
	root_vbox.add_child(sep1)

	# 본문 (좌측 버전 목록 + 우측 상세)
	var body_hbox := HBoxContainer.new()
	body_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_hbox.add_theme_constant_override("separation", 12)
	root_vbox.add_child(body_hbox)

	var left_scroll := ScrollContainer.new()
	left_scroll.custom_minimum_size = Vector2(190, 0)
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_hbox.add_child(left_scroll)

	_version_list_vbox = VBoxContainer.new()
	_version_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_version_list_vbox.add_theme_constant_override("separation", 6)
	left_scroll.add_child(_version_list_vbox)

	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var r_sb := StyleBoxFlat.new()
	r_sb.bg_color = Color(0.06, 0.08, 0.11, 0.92)
	r_sb.border_color = Color(0.24, 0.30, 0.38, 0.85)
	r_sb.set_border_width_all(1)
	r_sb.set_corner_radius_all(4)
	r_sb.content_margin_left = 12.0
	r_sb.content_margin_top = 10.0
	r_sb.content_margin_right = 12.0
	r_sb.content_margin_bottom = 10.0
	right_panel.add_theme_stylebox_override("panel", r_sb)
	body_hbox.add_child(right_panel)

	_body_rtl = RichTextLabel.new()
	_body_rtl.bbcode_enabled = true
	_body_rtl.selection_enabled = true
	_body_rtl.scroll_following = false
	_body_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_child(_body_rtl)

	# 하단 바
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	root_vbox.add_child(footer)

	_status_lbl = Label.new()
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.text = "내장 패치노트 표시 중"
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", Color(0.65, 0.74, 0.84))
	footer.add_child(_status_lbl)

	var ver_mgr_btn := Button.new()
	ver_mgr_btn.custom_minimum_size = Vector2(165, 36)
	ver_mgr_btn.text = "레거시 버전 관리"
	if UiIconManager:
		UiIconManager.set_button(ver_mgr_btn, "shield", ver_mgr_btn.text, 14)
	ver_mgr_btn.pressed.connect(func():
		if SoundManager: SoundManager.play("menu_select")
		open_version_manager_requested.emit()
	)
	footer.add_child(ver_mgr_btn)

	var confirm_btn := Button.new()
	confirm_btn.custom_minimum_size = Vector2(110, 36)
	confirm_btn.theme_type_variation = &"PrimaryButton"
	confirm_btn.text = "확인"
	if UiIconManager:
		UiIconManager.set_button(confirm_btn, "ok", confirm_btn.text, 14)
	confirm_btn.pressed.connect(_on_close_pressed)
	footer.add_child(confirm_btn)

func _rebuild_version_list() -> void:
	if not _version_list_vbox:
		return
	for ch in _version_list_vbox.get_children():
		ch.queue_free()
	_version_buttons.clear()
	var cur_ver: String = VersionUtilsScript.get_app_version()
	for idx in range(_notes.size()):
		var entry: Dictionary = _notes[idx]
		var tag_str: String = String(entry.get("tag", "v" + String(entry.get("version", ""))))
		var is_cur: bool = VersionUtilsScript.normalize_version(String(entry.get("version", ""))) == cur_ver
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 38)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.text = "%s%s" % [tag_str, "  [현재]" if is_cur else ""]
		if is_cur:
			btn.add_theme_color_override("font_color", Color(0.55, 0.98, 0.65))
		var cap_idx: int = idx
		btn.pressed.connect(func(): select_version(cap_idx))
		_version_list_vbox.add_child(btn)
		_version_buttons.append(btn)

func select_version(idx: int) -> void:
	if _notes.is_empty():
		return
	_selected_idx = clampi(idx, 0, _notes.size() - 1)
	for i in range(_version_buttons.size()):
		var b: Button = _version_buttons[i]
		if is_instance_valid(b):
			b.modulate = Color(1.12, 1.05, 0.88) if i == _selected_idx else Color(0.85, 0.88, 0.92)
	if _body_rtl:
		_body_rtl.text = PatchNotesDataScript.format_entry_bbcode(_notes[_selected_idx])

func get_displayed_versions() -> Array[String]:
	var out: Array[String] = []
	for e in _notes:
		out.append(String(e.get("version", "")))
	return out

func fetch_github_releases() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _status_lbl:
		_status_lbl.text = "GitHub 릴리스 노트를 확인하는 중..."
	if is_instance_valid(_http):
		_http.queue_free()
	_http = HTTPRequest.new()
	_http.timeout = 4.0
	add_child(_http)
	_http.request_completed.connect(_on_releases_fetched)
	var err := _http.request(RELEASES_LIST_URL, PackedStringArray([
		"User-Agent: RuinHarvest-Client",
		"Accept: application/vnd.github+json"
	]))
	if err != OK and _status_lbl:
		_status_lbl.text = "오프라인: 내장 패치노트 표시 중"

func _on_releases_fetched(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		if _status_lbl:
			_status_lbl.text = "오프라인/연결 제한: 내장 패치노트 표시 중"
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Array:
		_notes = PatchNotesDataScript.merge_github_releases(PatchNotesDataScript.get_local_patch_notes(), parsed)
		_rebuild_version_list()
		select_version(_selected_idx)
		if _status_lbl:
			_status_lbl.text = "GitHub Releases 연동 완료 (%d개 버전)" % _notes.size()

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("pause"):
		_on_close_pressed()
		get_viewport().set_input_as_handled()

func _on_close_pressed() -> void:
	if SoundManager:
		SoundManager.play("menu_select")
	if GameSettings:
		GameSettings.last_seen_patch_version = VersionUtilsScript.get_app_version()
		GameSettings.save_settings()
	queue_free()
	window_closed.emit()
