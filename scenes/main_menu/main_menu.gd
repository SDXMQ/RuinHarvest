extends Control

@onready var start_button: Button = $VBoxContainer/StartButton
@onready var sandbox_button: Button = $VBoxContainer/SandboxButton
@onready var load_button: Button = $VBoxContainer/LoadButton
@onready var tutorial_button: Button = get_node_or_null("VBoxContainer/TutorialButton")
@onready var patch_notes_button: Button = get_node_or_null("VBoxContainer/PatchNotesButton")
@onready var settings_button: Button = get_node_or_null("VBoxContainer/SettingsButton")
@onready var quit_button: Button = $VBoxContainer/QuitButton

const SandboxMenuScene = preload("res://scenes/main_menu/sandbox_menu.tscn")
const NewGameCustomScene = preload("res://scenes/main_menu/new_game_custom_window.tscn")
const SaveSlotsWindowScene = preload("res://scenes/ui/save_slots_window.tscn")
const SettingsWindowScene = preload("res://scenes/ui/settings_window.tscn")
const PatchNotesWindowScript = preload("res://scenes/ui/patch_notes_window.gd")

func _ready() -> void:
	start_button.pressed.connect(_on_start_pressed)
	if sandbox_button:
		sandbox_button.pressed.connect(_on_sandbox_pressed)
	load_button.pressed.connect(_on_load_pressed)
	if tutorial_button:
		tutorial_button.pressed.connect(_on_tutorial_pressed)
		if UiIconManager:
			UiIconManager.apply_button_icon(tutorial_button, "book", "", 16)
	if patch_notes_button:
		patch_notes_button.pressed.connect(_on_patch_notes_pressed)
		if UiIconManager:
			UiIconManager.apply_button_icon(patch_notes_button, "clipboard", "", 16)
	if settings_button:
		settings_button.pressed.connect(_on_settings_pressed)
		if UiIconManager:
			UiIconManager.apply_button_icon(settings_button, "settings", "", 16)
	quit_button.pressed.connect(_on_quit_pressed)
	
	# 타이틀 다국어 적용 시뮬레이션
	if I18nManager:
		$Title.text = I18nManager.t("game_title")
		$Subtitle.text = I18nManager.t("game_subtitle")
		start_button.text = I18nManager.t("new_game")
		load_button.text = I18nManager.t("load_game")
		if tutorial_button:
			tutorial_button.text = I18nManager.t("tutorial_btn")
		if patch_notes_button:
			patch_notes_button.text = I18nManager.t("patch_notes_btn")
		quit_button.text = I18nManager.t("quit")
	if tutorial_button and GameSettings and not GameSettings.tutorial_completed:
		var has_saves: bool = SaveManager != null and not SaveManager.get_save_files().is_empty()
		if not has_saves:
			tutorial_button.text = "%s (추천)" % tutorial_button.text
			tutorial_button.modulate = Color(1.0, 0.94, 0.72, 1.0)
	_refresh_version_footer()
	if DisplayServer.get_name() != "headless" and GameSettings and GameSettings.last_seen_patch_version != VersionUtils.get_app_version():
		call_deferred("_on_patch_notes_pressed")

func _refresh_version_footer() -> void:
	var footer_lbl := get_node_or_null("FooterLabel") as Label
	if footer_lbl:
		var pinned := GameSettings.pinned_version_tag if GameSettings else ""
		footer_lbl.text = VersionUtils.get_build_footer_text(pinned)

func _on_start_pressed() -> void:
	if SoundManager:
		SoundManager.play("menu_select")
	var custom_win = NewGameCustomScene.instantiate()
	add_child(custom_win)

func _on_sandbox_pressed() -> void:
	if SoundManager:
		SoundManager.play("menu_select")
	var sand_menu = SandboxMenuScene.instantiate()
	add_child(sand_menu)

func _on_load_pressed() -> void:
	if SoundManager:
		SoundManager.play("menu_select")
	var load_win = SaveSlotsWindowScene.instantiate()
	add_child(load_win)

func _on_settings_pressed() -> void:
	if SoundManager:
		SoundManager.play("menu_select")
	var settings_win = SettingsWindowScene.instantiate()
	add_child(settings_win)
	if settings_win.has_signal("window_closed"):
		settings_win.window_closed.connect(_refresh_version_footer)

func _on_patch_notes_pressed() -> void:
	if get_node_or_null("PatchNotesWindow") != null:
		return
	if SoundManager:
		SoundManager.play("menu_select")
	var pn_win: Control = PatchNotesWindowScript.new() as Control
	pn_win.name = "PatchNotesWindow"
	add_child(pn_win)
	if pn_win.has_signal("open_version_manager_requested"):
		pn_win.open_version_manager_requested.connect(_on_open_version_manager_requested)

func _on_open_version_manager_requested() -> void:
	var vm_path := "res://scenes/ui/version_manager_window.gd"
	if not ResourceLoader.exists(vm_path):
		return
	if get_node_or_null("VersionManagerWindow") != null:
		return
	var vm_script: Script = load(vm_path) as Script
	if vm_script:
		var vm_win: Control = vm_script.new() as Control
		vm_win.name = "VersionManagerWindow"
		add_child(vm_win)
		if vm_win.has_signal("version_settings_changed"):
			vm_win.version_settings_changed.connect(_refresh_version_footer)

func _on_tutorial_pressed() -> void:
	if SoundManager:
		SoundManager.play("menu_select")
	var tut_path := "res://scenes/tutorial/tutorial_raid.tscn"
	if ResourceLoader.exists(tut_path):
		if TransitionManager:
			TransitionManager.change_scene(tut_path, "fade", 0.35)
		elif get_tree():
			get_tree().change_scene_to_file(tut_path)

func _on_quit_pressed() -> void:
	get_tree().quit()
