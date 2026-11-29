# res://scenes/ui/version_manager_window.gd
extends Control

## 레거시 버전 유지·고정, 로컬 백업 롤백 및 GitHub 릴리스 버전 전환 관리자

signal window_closed
signal version_settings_changed

const RELEASES_LIST_URL: String = "https://api.github.com/repos/SDXMQ/RuinHarvest/releases?per_page=15"
const RELEASES_WEB_URL: String = "https://github.com/SDXMQ/RuinHarvest/releases"
const SelfUpdaterHelper = preload("res://systems/self_updater_helper.gd")
const VersionUtilsScript = preload("res://systems/version_utils.gd")

var _panel: PanelContainer = null
var _auto_upd_chk: CheckButton = null
var _pin_legacy_chk: CheckButton = null
var _cur_ver_lbl: Label = null
var _local_vbox: VBoxContainer = null
var _remote_vbox: VBoxContainer = null
var _status_lbl: Label = null
var _http: HTTPRequest = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	z_index = 20
	_build_ui()
	_sync_toggles()
	_refresh_local_backups()
	if not resized.is_connected(_update_panel_size):
		resized.connect(_update_panel_size)
	_update_panel_size.call_deferred()
	if DisplayServer.get_name() != "headless":
		_fetch_remote_releases()

func _update_panel_size() -> void:
	if not is_instance_valid(_panel):
		return
	var vp := size
	if vp.x <= 0.0 or vp.y <= 0.0:
		vp = get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		vp = Vector2(1280.0, 720.0)
	var pw: float = clampf(vp.x - 40.0, 360.0, 760.0)
	var ph: float = clampf(vp.y - 40.0, 300.0, 520.0)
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
	_panel.name = "VersionManagerPanel"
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
	var hdr := HBoxContainer.new()
	root_vbox.add_child(hdr)
	var title_lbl := Label.new()
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.text = "레거시 버전 유지 & 롤백 관리"
	title_lbl.add_theme_font_size_override("font_size", 18)
	title_lbl.add_theme_color_override("font_color", Color(0.55, 0.88, 1.0))
	hdr.add_child(title_lbl)
	if UiIconManager:
		UiIconManager.set_label_icon(title_lbl, "shield", title_lbl.text, 18, 6, true)

	var close_x := Button.new()
	close_x.custom_minimum_size = Vector2(32, 32)
	close_x.text = "X"
	close_x.pressed.connect(_on_close_pressed)
	hdr.add_child(close_x)

	# 상단 버전 정책 카드
	var top_card := PanelContainer.new()
	root_vbox.add_child(top_card)
	var top_vbox := VBoxContainer.new()
	top_vbox.add_theme_constant_override("separation", 6)
	top_card.add_child(top_vbox)

	_cur_ver_lbl = Label.new()
	_cur_ver_lbl.add_theme_font_size_override("font_size", 13)
	_cur_ver_lbl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.45))
	top_vbox.add_child(_cur_ver_lbl)

	var chk_row := HBoxContainer.new()
	chk_row.add_theme_constant_override("separation", 16)
	top_vbox.add_child(chk_row)

	_auto_upd_chk = CheckButton.new()
	_auto_upd_chk.text = "실행 시 업데이트 확인 활성화"
	_auto_upd_chk.toggled.connect(_on_auto_update_toggled)
	chk_row.add_child(_auto_upd_chk)

	_pin_legacy_chk = CheckButton.new()
	_pin_legacy_chk.text = "현재(레거시) 버전 고정 (LEGACY LOCK)"
	_pin_legacy_chk.toggled.connect(_on_pin_legacy_toggled)
	chk_row.add_child(_pin_legacy_chk)

	# 2열: 좌측 로컬 백업 / 우측 GitHub 릴리스 목록
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 12)
	root_vbox.add_child(cols)

	# 좌측
	var l_box := VBoxContainer.new()
	l_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(l_box)
	var l_hdr := Label.new()
	l_hdr.text = "로컬 레거시 백업 (installDir/legacy)"
	l_hdr.add_theme_font_size_override("font_size", 13)
	l_hdr.add_theme_color_override("font_color", Color(0.75, 0.92, 0.80))
	l_box.add_child(l_hdr)
	var l_scroll := ScrollContainer.new()
	l_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	l_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	l_box.add_child(l_scroll)
	_local_vbox = VBoxContainer.new()
	_local_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_local_vbox.add_theme_constant_override("separation", 6)
	l_scroll.add_child(_local_vbox)

	# 우측
	var r_box := VBoxContainer.new()
	r_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(r_box)
	var r_hdr := Label.new()
	r_hdr.text = "GitHub Releases 버전 목록"
	r_hdr.add_theme_font_size_override("font_size", 13)
	r_hdr.add_theme_color_override("font_color", Color(0.75, 0.86, 1.0))
	r_box.add_child(r_hdr)
	var r_scroll := ScrollContainer.new()
	r_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	r_box.add_child(r_scroll)
	_remote_vbox = VBoxContainer.new()
	_remote_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_remote_vbox.add_theme_constant_override("separation", 6)
	r_scroll.add_child(_remote_vbox)

	# 하단
	var ftr := HBoxContainer.new()
	ftr.add_theme_constant_override("separation", 10)
	root_vbox.add_child(ftr)
	_status_lbl = Label.new()
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.text = "구버전 세이브 파일은 불러오기 시 user://saves/legacy_backups 에 자동 보존됩니다."
	_status_lbl.add_theme_font_size_override("font_size", 11)
	_status_lbl.add_theme_color_override("font_color", Color(0.72, 0.78, 0.84))
	ftr.add_child(_status_lbl)

	var web_btn := Button.new()
	web_btn.custom_minimum_size = Vector2(140, 34)
	web_btn.text = "릴리스 웹페이지"
	web_btn.pressed.connect(func(): OS.shell_open(RELEASES_WEB_URL))
	ftr.add_child(web_btn)

	var ok_btn := Button.new()
	ok_btn.custom_minimum_size = Vector2(90, 34)
	ok_btn.theme_type_variation = &"PrimaryButton"
	ok_btn.text = "닫기"
	ok_btn.pressed.connect(_on_close_pressed)
	ftr.add_child(ok_btn)

func _sync_toggles() -> void:
	var local_info: Dictionary = SelfUpdaterHelper.load_local_version_info()
	var tag: String = String(local_info.get("tag_name", VersionUtilsScript.get_version_tag()))
	var pinned: String = GameSettings.pinned_version_tag if GameSettings else ""
	if _cur_ver_lbl:
		_cur_ver_lbl.text = "현재 실행 버전: %s%s" % [tag, "  [고정됨: %s]" % pinned if pinned != "" else ""]
	if _auto_upd_chk and GameSettings:
		_auto_upd_chk.set_pressed_no_signal(GameSettings.auto_update_enabled)
	if _pin_legacy_chk and GameSettings:
		_pin_legacy_chk.set_pressed_no_signal(pinned != "")

func _on_auto_update_toggled(toggled: bool) -> void:
	if GameSettings:
		GameSettings.auto_update_enabled = toggled
		if toggled:
			GameSettings.pinned_version_tag = ""
		GameSettings.save_settings()
	_sync_toggles()
	version_settings_changed.emit()

func _on_pin_legacy_toggled(toggled: bool) -> void:
	if GameSettings:
		if toggled:
			var local_info: Dictionary = SelfUpdaterHelper.load_local_version_info()
			GameSettings.pinned_version_tag = String(local_info.get("tag_name", VersionUtilsScript.get_version_tag()))
			GameSettings.auto_update_enabled = false
		else:
			GameSettings.pinned_version_tag = ""
		GameSettings.save_settings()
	_sync_toggles()
	version_settings_changed.emit()

func _refresh_local_backups() -> void:
	if not _local_vbox:
		return
	for ch in _local_vbox.get_children():
		ch.queue_free()
	var backups: Array[Dictionary] = SelfUpdaterHelper.list_local_legacy_backups()
	if backups.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "보관된 로컬 레거시 실행본이 없습니다.\n(업데이트 적용 시 이전 버전이 자동 백업됩니다)"
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 11)
		empty_lbl.add_theme_color_override("font_color", Color(0.65, 0.68, 0.72))
		_local_vbox.add_child(empty_lbl)
		return
	for bk in backups:
		var row := HBoxContainer.new()
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = "%s (v%s)" % [String(bk.get("tag_name", "")), String(bk.get("version", ""))]
		row.add_child(lbl)
		var btn := Button.new()
		btn.text = "복원"
		btn.custom_minimum_size = Vector2(72, 30)
		var cap_bk: Dictionary = bk
		btn.pressed.connect(func(): _restore_local_backup(cap_bk))
		row.add_child(btn)
		_local_vbox.add_child(row)

func _restore_local_backup(bk: Dictionary) -> void:
	if OS.has_feature("editor") or DisplayServer.get_name() == "headless" or OS.get_name() != "Windows":
		if _status_lbl:
			_status_lbl.text = "에디터/테스트 환경에서는 실행 파일 교체를 건너뜁니다. (배포 EXE에서 동작)"
		return
	if not SelfUpdaterHelper.is_install_dir_writable():
		if _status_lbl:
			_status_lbl.text = "설치 폴더에 쓰기 권한이 없습니다."
		return
	var temp_dir: String = SelfUpdaterHelper.get_temp_dir()
	var script_path: String = temp_dir.path_join("ruinharvest-restore-%d.ps1" % Time.get_unix_time_from_system())
	var install_dir: String = OS.get_executable_path().get_base_dir()
	var t_tag: String = String(bk.get("tag_name", "v_legacy"))
	var c_ver: String = String(bk.get("version", "1.0.0"))
	var ps_script: String = SelfUpdaterHelper.build_restore_legacy_ps1(
		OS.get_process_id(), install_dir, String(bk.get("dir", "")), t_tag, c_ver, script_path
	)
	var sf := FileAccess.open(script_path, FileAccess.WRITE)
	if sf:
		sf.store_string(ps_script)
		sf.close()
		var pid: int = OS.create_process("powershell.exe", PackedStringArray(["-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden", "-File", script_path]))
		if pid > 0:
			get_tree().quit()

func _fetch_remote_releases() -> void:
	if not _remote_vbox:
		return
	if is_instance_valid(_http):
		_http.queue_free()
	_http = HTTPRequest.new()
	_http.timeout = 4.0
	add_child(_http)
	_http.request_completed.connect(_on_remote_fetched)
	_http.request(RELEASES_LIST_URL, PackedStringArray(["User-Agent: RuinHarvest-Client", "Accept: application/vnd.github+json"]))

func _on_remote_fetched(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if not _remote_vbox:
		return
	for ch in _remote_vbox.get_children():
		ch.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		var off_lbl := Label.new()
		off_lbl.text = "오프라인 상태이거나 GitHub 릴리스 목록을 불러올 수 없습니다."
		off_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		off_lbl.add_theme_font_size_override("font_size", 11)
		_remote_vbox.add_child(off_lbl)
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Array):
		return
	for rel in parsed:
		if not (rel is Dictionary) or bool(rel.get("draft", false)):
			continue
		var r_tag: String = String(rel.get("tag_name", "")).strip_edges()
		var r_url: String = String(rel.get("html_url", RELEASES_WEB_URL)).strip_edges()
		var row := HBoxContainer.new()
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = r_tag
		row.add_child(lbl)
		var open_btn := Button.new()
		open_btn.text = "다운로드 열기"
		open_btn.custom_minimum_size = Vector2(110, 30)
		var cap_url: String = r_url
		open_btn.pressed.connect(func(): OS.shell_open(cap_url))
		row.add_child(open_btn)
		_remote_vbox.add_child(row)

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("pause"):
		_on_close_pressed()
		get_viewport().set_input_as_handled()

func _on_close_pressed() -> void:
	if SoundManager:
		SoundManager.play("menu_select")
	queue_free()
	window_closed.emit()
