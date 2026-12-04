# res://autoload/music_director.gd
extends Node

## 게임 상황에 맞춰 배경음악을 고르고 전환한다.
## - 메인 메뉴 / 은신처 / 레이드(탐색) 트랙을 크로스페이드로 전환
## - 레이드 중 플레이어를 추적·공격하는 적이 가까이 있으면 전투 레이어를 서서히 올림
## 트랙은 MusicSynth로 백그라운드 스레드에서 합성하며, 준비되기 전에는 무음으로 둔다.

const BUS_NAME: String = "BGM"
const BASE_VOLUME_DB: float = -6.0
const CROSSFADE_SEC: float = 2.0
const COMBAT_RADIUS_PX: float = 720.0
const COMBAT_HOLD_SEC: float = 6.0
const POLL_INTERVAL_SEC: float = 0.4
const GENERATION_ORDER: Array[String] = ["menu", "hideout", "raid", "raid_combat"]

var enabled: bool = true
var _streams: Dictionary = {}
var _gen_task_id: int = -1

var _players: Array[AudioStreamPlayer] = []
var _active_idx: int = 0
var _combat_player: AudioStreamPlayer = null
var _current_track: String = ""
var _combat_level: float = 0.0
var _combat_hold: float = 0.0
var _poll_timer: float = 0.0
var _fade_tween: Tween = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# 헤드리스(테스트·서버) 실행에서는 합성 비용을 쓰지 않는다
	if DisplayServer.get_name() == "headless":
		enabled = false
		set_process(false)
		return
	if GameSettings and GameSettings.has_method("ensure_audio_buses"):
		GameSettings.ensure_audio_buses()
	for i in range(2):
		var p := AudioStreamPlayer.new()
		p.name = "MusicPlayer%d" % i
		p.bus = BUS_NAME
		p.volume_db = -80.0
		add_child(p)
		_players.append(p)
	_combat_player = AudioStreamPlayer.new()
	_combat_player.name = "CombatLayerPlayer"
	_combat_player.bus = BUS_NAME
	_combat_player.volume_db = -80.0
	add_child(_combat_player)
	_gen_task_id = WorkerThreadPool.add_task(_generate_all, false, "MusicSynth")

func _exit_tree() -> void:
	if _gen_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_gen_task_id)
		_gen_task_id = -1

func _generate_all() -> void:
	for track in GENERATION_ORDER:
		var wav: AudioStreamWAV = MusicSynth.render(track)
		_on_track_ready.call_deferred(track, wav)

func _on_track_ready(track: String, wav: AudioStreamWAV) -> void:
	if wav:
		_streams[track] = wav
	if track == GENERATION_ORDER[GENERATION_ORDER.size() - 1] and _gen_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_gen_task_id)
		_gen_task_id = -1
	# 레이드 트랙이 이미 재생 중일 때 전투 레이어가 늦게 준비되면 현재 위치에 맞춰 합류
	if track == "raid_combat" and wav and _current_track == "raid" and not _combat_player.playing:
		_combat_player.stream = wav
		_combat_player.volume_db = -80.0
		_combat_player.play(_players[_active_idx].get_playback_position())
	# 원하는 트랙이 방금 준비됐다면 다음 프레임에 바로 전환
	_poll_timer = 0.0

func is_track_ready(track: String) -> bool:
	return _streams.has(track)

func get_current_track() -> String:
	return _current_track

## 현재 상황에서 재생해야 할 트랙 이름. 무음이면 "".
func resolve_desired_track() -> String:
	if not GameManager:
		return "menu"
	var st: int = int(GameManager.current_state)
	if st == GameManager.GameState.GAME_OVER:
		return ""
	if st == GameManager.GameState.HIDEOUT:
		return "hideout"
	if get_tree() and get_tree().get_first_node_in_group("player") != null:
		return "raid"
	if st == GameManager.GameState.MAIN_MENU or st == GameManager.GameState.WORLD_CREATION:
		return "menu"
	return "raid" if st == GameManager.GameState.IN_GAME else "menu"

## 플레이어 주변에서 추적·공격 상태인 적이 있으면 true.
func detect_combat() -> bool:
	var tree := get_tree()
	if not tree:
		return false
	var player := tree.get_first_node_in_group("player") as Node2D
	if not player:
		return false
	for e in tree.get_nodes_in_group("enemies"):
		var enemy := e as Node2D
		if not enemy or not is_instance_valid(enemy) or enemy.get("current_state") == null:
			continue
		if enemy.get("hp") != null and float(enemy.hp) <= 0.0:
			continue
		var script: Script = enemy.get_script()
		var states: Dictionary = script.get_script_constant_map().get("State", {}) if script else {}
		var st: int = int(enemy.current_state)
		var chasing: bool = st == int(states.get("CHASE", -1)) or st == int(states.get("ATTACK", -1))
		if chasing and enemy.global_position.distance_to(player.global_position) <= COMBAT_RADIUS_PX:
			return true
	return false

func _process(delta: float) -> void:
	_poll_timer -= delta
	if _poll_timer <= 0.0:
		_poll_timer = POLL_INTERVAL_SEC
		var desired := resolve_desired_track()
		if desired != _current_track and (desired == "" or _streams.has(desired)):
			_switch_to(desired)
		if _current_track == "raid" and detect_combat():
			_combat_hold = COMBAT_HOLD_SEC
	_combat_hold = maxf(0.0, _combat_hold - delta)
	var target_combat: float = 1.0 if (_current_track == "raid" and _combat_hold > 0.0) else 0.0
	# 올라갈 때는 빠르게(약 1.2초), 내려갈 때는 느리게(약 4초)
	var rate: float = 0.85 if target_combat > _combat_level else 0.25
	_combat_level = move_toward(_combat_level, target_combat, rate * delta)
	if _combat_player and _combat_player.playing:
		_combat_player.volume_db = linear_to_db(maxf(_combat_level, 0.0001)) + BASE_VOLUME_DB - 2.0

func _switch_to(track: String) -> void:
	_current_track = track
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	var old_p: AudioStreamPlayer = _players[_active_idx]
	_active_idx = 1 - _active_idx
	var new_p: AudioStreamPlayer = _players[_active_idx]
	_fade_tween = create_tween().set_parallel(true)
	_fade_tween.tween_property(old_p, "volume_db", -80.0, CROSSFADE_SEC)
	if track == "":
		new_p.stop()
		_combat_player.stop()
		_fade_tween.chain().tween_callback(old_p.stop)
		return
	new_p.stream = _streams[track]
	new_p.volume_db = -40.0
	new_p.play()
	_fade_tween.tween_property(new_p, "volume_db", BASE_VOLUME_DB, CROSSFADE_SEC)
	_fade_tween.chain().tween_callback(old_p.stop)
	# 전투 레이어는 레이드 트랙과 같은 길이·템포라 동시에 시작해 박자를 맞춘다
	if track == "raid" and _streams.has("raid_combat"):
		_combat_level = 0.0
		_combat_player.stream = _streams["raid_combat"]
		_combat_player.volume_db = -80.0
		_combat_player.play()
	else:
		_combat_player.stop()
