# res://scenes/ui/character_customizer_panel.gd
class_name CharacterCustomizerPanel
extends PanelContainer

signal appearance_changed(appearance: Dictionary)

const CharacterPaperdollPreviewScript = preload("res://scenes/hideout/components/character_paperdoll_preview.gd")

var appearance: Dictionary = {}
var _preview: Control = null
var _male_btn: Button = null
var _female_btn: Button = null
var _hair_style_lbl: Label = null
var _skin_btns: Array[Button] = []
var _hair_col_btns: Array[Button] = []
var _outfit_btns: Array[Button] = []

func _ready() -> void:
	if appearance.is_empty():
		appearance = GameManager.get_player_appearance() if GameManager else GameManager.create_default_appearance()
	_build_ui()
	_refresh_controls()

func get_appearance() -> Dictionary:
	return GameManager.sanitize_appearance(appearance) if GameManager else appearance.duplicate(true)

func set_appearance(app: Dictionary) -> void:
	appearance = GameManager.sanitize_appearance(app) if GameManager else app.duplicate(true)
	_refresh_controls()

func _emit_updated() -> void:
	_refresh_controls()
	appearance_changed.emit(get_appearance())

func _build_ui() -> void:
	custom_minimum_size = Vector2(320, 360)
	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 8)
	add_child(root_vbox)

	var hdr := Label.new()
	hdr.text = "캐릭터 외형 커스터마이징"
	hdr.add_theme_font_size_override("font_size", 14)
	hdr.add_theme_color_override("font_color", Color(0.55, 0.90, 1.0))
	if UiIconManager:
		UiIconManager.set_label_icon(hdr, "person", "", 15, 5)
	root_vbox.add_child(hdr)

	var body_hbox := HBoxContainer.new()
	body_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_hbox.add_theme_constant_override("separation", 10)
	root_vbox.add_child(body_hbox)

	_preview = CharacterPaperdollPreviewScript.new()
	_preview.custom_minimum_size = Vector2(126, 196)
	body_hbox.add_child(_preview)

	var ctrl_vbox := VBoxContainer.new()
	ctrl_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl_vbox.add_theme_constant_override("separation", 8)
	body_hbox.add_child(ctrl_vbox)

	# 1. 성별 선택
	var g_lbl := Label.new()
	g_lbl.text = "성별:"
	g_lbl.add_theme_font_size_override("font_size", 12)
	ctrl_vbox.add_child(g_lbl)

	var g_row := HBoxContainer.new()
	g_row.add_theme_constant_override("separation", 6)
	ctrl_vbox.add_child(g_row)

	_male_btn = Button.new()
	_male_btn.text = "남성"
	_male_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_male_btn.pressed.connect(func():
		appearance["gender"] = "male"
		if SoundManager: SoundManager.play("menu_select")
		_emit_updated()
	)
	g_row.add_child(_male_btn)

	_female_btn = Button.new()
	_female_btn.text = "여성"
	_female_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_female_btn.pressed.connect(func():
		appearance["gender"] = "female"
		if SoundManager: SoundManager.play("menu_select")
		_emit_updated()
	)
	g_row.add_child(_female_btn)

	# 2. 피부톤
	var s_lbl := Label.new()
	s_lbl.text = "피부톤:"
	s_lbl.add_theme_font_size_override("font_size", 12)
	ctrl_vbox.add_child(s_lbl)

	var s_row := HBoxContainer.new()
	s_row.add_theme_constant_override("separation", 5)
	ctrl_vbox.add_child(s_row)
	_skin_btns.clear()
	for i in range(GameManager.APPEARANCE_SKIN_TONES.size()):
		var sb := _make_swatch_button(GameManager.APPEARANCE_SKIN_TONES[i], func():
			appearance["skin_idx"] = i
			if SoundManager: SoundManager.play("menu_move")
			_emit_updated()
		)
		s_row.add_child(sb)
		_skin_btns.append(sb)

	# 3. 헤어스타일
	var hs_lbl := Label.new()
	hs_lbl.text = "헤어스타일:"
	hs_lbl.add_theme_font_size_override("font_size", 12)
	ctrl_vbox.add_child(hs_lbl)

	var hs_row := HBoxContainer.new()
	hs_row.add_theme_constant_override("separation", 6)
	ctrl_vbox.add_child(hs_row)

	var prev_hs := Button.new()
	prev_hs.text = "<"
	prev_hs.custom_minimum_size = Vector2(30, 26)
	prev_hs.pressed.connect(func():
		var cnt: int = GameManager.APPEARANCE_HAIR_STYLES.size()
		appearance["hair_style"] = (int(appearance.get("hair_style", 0)) - 1 + cnt) % cnt
		if SoundManager: SoundManager.play("menu_move")
		_emit_updated()
	)
	hs_row.add_child(prev_hs)

	_hair_style_lbl = Label.new()
	_hair_style_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hair_style_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hair_style_lbl.add_theme_font_size_override("font_size", 12)
	hs_row.add_child(_hair_style_lbl)

	var next_hs := Button.new()
	next_hs.text = ">"
	next_hs.custom_minimum_size = Vector2(30, 26)
	next_hs.pressed.connect(func():
		var cnt: int = GameManager.APPEARANCE_HAIR_STYLES.size()
		appearance["hair_style"] = (int(appearance.get("hair_style", 0)) + 1) % cnt
		if SoundManager: SoundManager.play("menu_move")
		_emit_updated()
	)
	hs_row.add_child(next_hs)

	# 4. 머리 색상
	var hc_lbl := Label.new()
	hc_lbl.text = "머리 색상:"
	hc_lbl.add_theme_font_size_override("font_size", 12)
	ctrl_vbox.add_child(hc_lbl)

	var hc_row := HBoxContainer.new()
	hc_row.add_theme_constant_override("separation", 4)
	ctrl_vbox.add_child(hc_row)
	_hair_col_btns.clear()
	for i in range(GameManager.APPEARANCE_HAIR_COLORS.size()):
		var hb := _make_swatch_button(GameManager.APPEARANCE_HAIR_COLORS[i], func():
			appearance["hair_color"] = i
			if SoundManager: SoundManager.play("menu_move")
			_emit_updated()
		)
		hc_row.add_child(hb)
		_hair_col_btns.append(hb)

	# 5. 기본 복장 색상
	var oc_lbl := Label.new()
	oc_lbl.text = "기본 복장 색상:"
	oc_lbl.add_theme_font_size_override("font_size", 12)
	ctrl_vbox.add_child(oc_lbl)

	var oc_row := HBoxContainer.new()
	oc_row.add_theme_constant_override("separation", 5)
	ctrl_vbox.add_child(oc_row)
	_outfit_btns.clear()
	for i in range(GameManager.APPEARANCE_OUTFIT_COLORS.size()):
		var ob := _make_swatch_button(GameManager.APPEARANCE_OUTFIT_COLORS[i], func():
			appearance["outfit_color"] = i
			if SoundManager: SoundManager.play("menu_move")
			_emit_updated()
		)
		oc_row.add_child(ob)
		_outfit_btns.append(ob)

	# 무작위 버튼
	var rand_btn := Button.new()
	rand_btn.theme_type_variation = &"SmallButton"
	if UiIconManager:
		UiIconManager.set_button(rand_btn, "refresh", "무작위 외형", 13)
	else:
		rand_btn.text = "무작위 외형"
	rand_btn.pressed.connect(func():
		appearance = {
			"gender": "female" if randf() < 0.5 else "male",
			"skin_idx": randi() % GameManager.APPEARANCE_SKIN_TONES.size(),
			"hair_style": randi() % GameManager.APPEARANCE_HAIR_STYLES.size(),
			"hair_color": randi() % GameManager.APPEARANCE_HAIR_COLORS.size(),
			"outfit_color": randi() % GameManager.APPEARANCE_OUTFIT_COLORS.size()
		}
		if SoundManager: SoundManager.play("menu_select")
		_emit_updated()
	)
	ctrl_vbox.add_child(rand_btn)

func _make_swatch_button(col: Color, on_press: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(24, 22)
	b.focus_mode = Control.FOCUS_NONE
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_border_width_all(2)
	sb.border_color = Color(0.22, 0.28, 0.36)
	sb.set_corner_radius_all(3)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb)
	b.add_theme_stylebox_override("pressed", sb)
	b.pressed.connect(on_press)
	return b

func _refresh_controls() -> void:
	var clean := get_appearance()
	if is_instance_valid(_preview) and _preview.has_method("update_appearance"):
		_preview.update_appearance(clean)
	var is_fem: bool = (String(clean.get("gender", "male")) == "female")
	if _male_btn:
		_male_btn.add_theme_color_override("font_color", Color(0.45, 0.95, 1.0) if not is_fem else Color(0.68, 0.72, 0.78))
	if _female_btn:
		_female_btn.add_theme_color_override("font_color", Color(1.0, 0.65, 0.82) if is_fem else Color(0.68, 0.72, 0.78))
	if _hair_style_lbl:
		var hs: int = clampi(int(clean.get("hair_style", 0)), 0, GameManager.APPEARANCE_HAIR_STYLES.size() - 1)
		_hair_style_lbl.text = GameManager.APPEARANCE_HAIR_STYLES[hs]
	_highlight_swatch(_skin_btns, int(clean.get("skin_idx", 1)))
	_highlight_swatch(_hair_col_btns, int(clean.get("hair_color", 0)))
	_highlight_swatch(_outfit_btns, int(clean.get("outfit_color", 0)))

func _highlight_swatch(btns: Array[Button], active_idx: int) -> void:
	for i in range(btns.size()):
		var b: Button = btns[i]
		if not is_instance_valid(b):
			continue
		var sb: StyleBoxFlat = b.get_theme_stylebox("normal") as StyleBoxFlat
		if sb:
			sb.border_color = Color(0.95, 0.85, 0.30) if i == active_idx else Color(0.22, 0.28, 0.36)
