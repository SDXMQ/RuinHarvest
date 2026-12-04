# res://tests/test_music.gd
extends SceneTree

## 절차적 BGM 합성(MusicSynth)과 트랙 선택(MusicDirector) 회귀 테스트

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
	print("=== RuinHarvest Music Tests ===")
	_run.call_deferred()

func _run() -> void:
	for track in MusicSynth.TRACKS.keys():
		var wav: AudioStreamWAV = MusicSynth.render(track, 4.0)
		_assert(wav != null, "%s renders" % track)
		if wav == null:
			continue
		_assert(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_end == 4 * MusicSynth.SAMPLE_RATE, "%s loops over exactly its length" % track)
		var peak: int = 0
		var sum_sq: float = 0.0
		var n: int = wav.data.size() / 2
		for i in range(n):
			var v: int = wav.data.decode_s16(i * 2)
			peak = maxi(peak, absi(v))
			sum_sq += float(v) * float(v)
		var rms: float = sqrt(sum_sq / float(n)) / 32768.0
		_assert(peak <= 32000 and peak > 20000, "%s is normalized without clipping (peak=%d)" % [track, peak])
		_assert(rms > 0.05, "%s is audible (rms=%.3f)" % [track, rms])

	_assert(is_equal_approx(MusicSynth.get_loop_seconds("raid"), MusicSynth.get_loop_seconds("raid_combat")), "raid and raid_combat layers share loop length")
	_assert(MusicSynth.render("does_not_exist") == null, "unknown track returns null")

	var md = root.get_node_or_null("MusicDirector")
	_assert(md != null, "MusicDirector autoload exists")
	if md:
		_assert(not md.enabled, "MusicDirector stays disabled in headless runs")
		var gm = root.get_node("GameManager")
		var saved_state = gm.current_state
		gm.current_state = gm.GameState.MAIN_MENU
		_assert(md.resolve_desired_track() == "menu", "MAIN_MENU resolves to menu track")
		gm.current_state = gm.GameState.HIDEOUT
		_assert(md.resolve_desired_track() == "hideout", "HIDEOUT resolves to hideout track")
		gm.current_state = gm.GameState.GAME_OVER
		_assert(md.resolve_desired_track() == "", "GAME_OVER resolves to silence")
		gm.current_state = gm.GameState.IN_GAME
		_assert(md.resolve_desired_track() == "raid", "IN_GAME resolves to raid track")
		_assert(not md.detect_combat(), "no combat without player/enemies")
		gm.current_state = saved_state

	print("=== Music Test Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
