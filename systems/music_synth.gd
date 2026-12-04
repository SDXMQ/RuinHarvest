# res://systems/music_synth.gd
class_name MusicSynth
extends RefCounted

## 외부 음원 파일 없이 배경음악 루프를 절차적으로 합성한다.
## 모든 트랙은 끝부분을 시작부분에 크로스페이드해 이음매 없이 반복된다.
## "raid"와 "raid_combat"은 길이·템포가 같아 동시에 재생하면 박자가 맞는 레이어로 쓸 수 있다.

const SAMPLE_RATE: int = 22050
const LOOP_TAIL_SEC: float = 2.0

const TRACKS: Dictionary = {
	# 메인 메뉴: 느린 A 단조 패드 + 잔향 있는 벨 아르페지오
	"menu": {
		"bpm": 72.0, "bars": 8, "bars_per_chord": 2,
		"chords": [[57, 60, 64], [53, 57, 60], [48, 52, 55], [52, 55, 59]],
		"pad": 0.30, "bells": 0.16, "drone": 0.0, "wind": 0.05,
	},
	# 은신처: 따뜻한 D 단조 패드 + 낮은 드론, 차분한 벨
	"hideout": {
		"bpm": 66.0, "bars": 8, "bars_per_chord": 2,
		"chords": [[50, 53, 57], [46, 50, 53], [43, 46, 50], [45, 49, 52]],
		"pad": 0.26, "bells": 0.09, "drone": 0.10, "wind": 0.0,
	},
	# 레이드 탐색: E 단조 저음 드론과 바람, 긴장감 있는 금속성 핑
	"raid": {
		"bpm": 96.0, "bars": 8, "bars_per_chord": 4,
		"chords": [[40, 47, 52], [41, 48, 52]],
		"pad": 0.18, "bells": 0.0, "drone": 0.12, "wind": 0.10, "pings": 0.09,
	},
	# 레이드 전투 레이어: 같은 템포·길이의 타악기와 베이스 오스티나토
	"raid_combat": {
		"bpm": 96.0, "bars": 8, "bars_per_chord": 4,
		"chords": [[40, 47, 52], [41, 48, 52]],
		"drums": 0.55, "bass": 0.22,
	},
}

static func midi_hz(note: float) -> float:
	return 440.0 * pow(2.0, (note - 69.0) / 12.0)

static func get_loop_seconds(track: String) -> float:
	var spec: Dictionary = TRACKS.get(track, {})
	if spec.is_empty():
		return 0.0
	return float(spec["bars"]) * 4.0 * 60.0 / float(spec["bpm"])

## 트랙 이름으로 루프 가능한 AudioStreamWAV를 만든다. 알 수 없는 이름이면 null.
## duration_override_sec > 0이면 테스트용으로 길이를 줄여 렌더링한다(템포 구조는 유지).
static func render(track: String, duration_override_sec: float = 0.0) -> AudioStreamWAV:
	var spec: Dictionary = TRACKS.get(track, {})
	if spec.is_empty():
		return null
	var loop_sec: float = duration_override_sec if duration_override_sec > 0.0 else get_loop_seconds(track)
	var loop_len: int = int(loop_sec * SAMPLE_RATE)
	var tail_len: int = mini(int(LOOP_TAIL_SEC * SAMPLE_RATE), loop_len / 2)
	var total: int = loop_len + tail_len
	var buf := PackedFloat32Array()
	buf.resize(total)
	buf.fill(0.0)

	var beat_sec: float = 60.0 / float(spec["bpm"])
	var chord_sec: float = beat_sec * 4.0 * float(spec["bars_per_chord"])
	var chords: Array = spec["chords"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(track)

	if float(spec.get("pad", 0.0)) > 0.0:
		_add_pad(buf, chords, chord_sec, float(spec["pad"]))
	if float(spec.get("drone", 0.0)) > 0.0:
		_add_drone(buf, chords, chord_sec, float(spec["drone"]))
	if float(spec.get("wind", 0.0)) > 0.0:
		_add_wind(buf, float(spec["wind"]), rng)
	if float(spec.get("bells", 0.0)) > 0.0:
		_add_bells(buf, chords, chord_sec, beat_sec, float(spec["bells"]), rng)
	if float(spec.get("pings", 0.0)) > 0.0:
		_add_pings(buf, beat_sec, float(spec["pings"]), rng)
	if float(spec.get("drums", 0.0)) > 0.0:
		_add_drums(buf, beat_sec, float(spec["drums"]), rng)
	if float(spec.get("bass", 0.0)) > 0.0:
		_add_bass(buf, chords, chord_sec, beat_sec, float(spec["bass"]))

	# 꼬리를 앞부분에 크로스페이드 → 이음매 없는 루프
	for i in range(tail_len):
		var t: float = float(i) / float(tail_len)
		buf[i] = buf[i] * t + buf[loop_len + i] * (1.0 - t)

	return _to_wav(buf, loop_len)

# ── 레이어 ─────────────────────────────────────────────

## 디튠된 톱니파 2개씩으로 화음을 쌓고, 느리게 열리고 닫히는 저역 통과 필터를 건다.
static func _add_pad(buf: PackedFloat32Array, chords: Array, chord_sec: float, gain: float) -> void:
	var total: int = buf.size()
	var seg_len: int = int(chord_sec * SAMPLE_RATE)
	var fade: int = int(0.9 * SAMPLE_RATE)
	var seg_idx: int = 0
	var seg_start: int = 0
	while seg_start < total:
		var notes: Array = chords[seg_idx % chords.size()]
		var a: int = maxi(0, seg_start - fade)
		var b: int = mini(total, seg_start + seg_len + fade)
		var freqs := PackedFloat32Array()
		for n in notes:
			freqs.append(midi_hz(float(n)) * 0.9965)
			freqs.append(midi_hz(float(n)) * 1.0035)
		var phases := PackedFloat32Array()
		phases.resize(freqs.size())
		for k in range(phases.size()):
			phases[k] = float(k) * 0.37
		var lp: float = 0.0
		var voice_gain: float = gain / float(freqs.size())
		for i in range(a, b):
			var s: float = 0.0
			for k in range(freqs.size()):
				var p: float = phases[k] + freqs[k] / SAMPLE_RATE
				p -= floorf(p)
				phases[k] = p
				s += 2.0 * p - 1.0
			var tsec: float = float(i) / SAMPLE_RATE
			var cutoff: float = 0.035 + 0.025 * sin(tsec * 0.45)
			lp += (s - lp) * cutoff
			var env: float = 1.0
			if i < seg_start + fade:
				env = clampf(float(i - (seg_start - fade)) / float(2 * fade), 0.0, 1.0)
			elif i > seg_start + seg_len - fade:
				env = clampf(float((seg_start + seg_len + fade) - i) / float(2 * fade), 0.0, 1.0)
			buf[i] += lp * voice_gain * env
		seg_start += seg_len
		seg_idx += 1

## 화음 근음의 사인 드론 + 한 옥타브 아래 서브, 느린 스웰. (노트북 스피커에서도 들리도록 근음 위주)
static func _add_drone(buf: PackedFloat32Array, chords: Array, chord_sec: float, gain: float) -> void:
	var total: int = buf.size()
	var seg_len: int = int(chord_sec * SAMPLE_RATE)
	var p1: float = 0.0
	var p2: float = 0.0
	var cur_f: float = midi_hz(float(chords[0][0]))
	for i in range(total):
		var seg: int = i / maxi(1, seg_len)
		var target_f: float = midi_hz(float(chords[seg % chords.size()][0]))
		cur_f += (target_f - cur_f) * 0.0004
		p1 = fmod(p1 + cur_f / SAMPLE_RATE, 1.0)
		p2 = fmod(p2 + cur_f * 0.5 / SAMPLE_RATE, 1.0)
		var tsec: float = float(i) / SAMPLE_RATE
		var swell: float = 0.75 + 0.25 * sin(tsec * 0.6)
		buf[i] += (sin(p1 * TAU) * 0.7 + sin(p2 * TAU) * 0.3 + sin(p1 * 2.0 * TAU) * 0.12) * gain * swell

## 저역 통과된 노이즈를 천천히 변조해 바람·환경음을 만든다.
static func _add_wind(buf: PackedFloat32Array, gain: float, rng: RandomNumberGenerator) -> void:
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i in range(buf.size()):
		var tsec: float = float(i) / SAMPLE_RATE
		var gust: float = 0.55 + 0.45 * sin(tsec * 0.31) * sin(tsec * 0.13 + 1.3)
		var n: float = rng.randf_range(-1.0, 1.0)
		lp1 += (n - lp1) * 0.02
		lp2 += (lp1 - lp2) * 0.05
		buf[i] += lp2 * 6.0 * gain * gust

## 화음 구성음을 순회하는 사인 벨 + 점음표 딜레이 잔향.
static func _add_bells(buf: PackedFloat32Array, chords: Array, chord_sec: float, beat_sec: float, gain: float, rng: RandomNumberGenerator) -> void:
	var dry := PackedFloat32Array()
	dry.resize(buf.size())
	dry.fill(0.0)
	var step_sec: float = beat_sec
	var step: int = 0
	var t: float = 0.0
	var pattern: Array = [0, 2, 1, 2, 0, 1, 2, -1]
	while t < float(buf.size()) / SAMPLE_RATE:
		var idx: int = pattern[step % pattern.size()]
		if idx >= 0 and rng.randf() < 0.85:
			var chord: Array = chords[int(t / chord_sec) % chords.size()]
			var note: float = float(chord[idx % chord.size()]) + 12.0
			_add_bell_note(dry, int(t * SAMPLE_RATE), midi_hz(note), 2.2, gain * rng.randf_range(0.7, 1.0))
		t += step_sec
		step += 1
	var delay: int = int(beat_sec * 0.75 * SAMPLE_RATE)
	for i in range(dry.size()):
		var wet: float = dry[i]
		if i >= delay:
			wet += dry[i - delay] * 0.35
			dry[i] += dry[i - delay] * 0.35
		buf[i] += wet

static func _add_bell_note(buf: PackedFloat32Array, start: int, freq: float, decay_sec: float, gain: float) -> void:
	var length: int = mini(int(decay_sec * SAMPLE_RATE), buf.size() - start)
	for i in range(maxi(0, length)):
		var tsec: float = float(i) / SAMPLE_RATE
		var env: float = exp(-tsec * 3.2 / decay_sec) * minf(1.0, tsec * 400.0)
		var s: float = sin(TAU * freq * tsec) + 0.35 * sin(TAU * freq * 2.76 * tsec) * exp(-tsec * 6.0)
		buf[start + i] += s * env * gain

## 드문드문 울리는 비화성 금속음 (철골 구조물이 삐걱이는 느낌).
static func _add_pings(buf: PackedFloat32Array, beat_sec: float, gain: float, rng: RandomNumberGenerator) -> void:
	var t: float = beat_sec * 2.0
	var total_sec: float = float(buf.size()) / SAMPLE_RATE
	while t < total_sec:
		var f: float = rng.randf_range(900.0, 1700.0)
		var start: int = int(t * SAMPLE_RATE)
		var length: int = mini(int(1.6 * SAMPLE_RATE), buf.size() - start)
		for i in range(maxi(0, length)):
			var tsec: float = float(i) / SAMPLE_RATE
			var env: float = exp(-tsec * 2.6) * minf(1.0, tsec * 300.0)
			buf[start + i] += (sin(TAU * f * tsec) + 0.6 * sin(TAU * f * 1.414 * tsec)) * env * gain * 0.5
		t += beat_sec * float(rng.randi_range(5, 11))

## 킥(1·3박), 스네어(2·4박), 8분 하이햇.
static func _add_drums(buf: PackedFloat32Array, beat_sec: float, gain: float, rng: RandomNumberGenerator) -> void:
	var total_sec: float = float(buf.size()) / SAMPLE_RATE
	var eighth: float = beat_sec * 0.5
	var step: int = 0
	var t: float = 0.0
	while t < total_sec:
		var start: int = int(t * SAMPLE_RATE)
		var pos_in_bar: int = step % 8
		if pos_in_bar == 0 or pos_in_bar == 4 or pos_in_bar == 5:
			_add_kick(buf, start, gain * (1.0 if pos_in_bar != 5 else 0.6))
		if pos_in_bar == 2 or pos_in_bar == 6:
			_add_noise_hit(buf, start, 0.16, 0.25, gain * 0.55, rng)
		_add_noise_hit(buf, start, 0.035, 0.85, gain * (0.16 if step % 2 == 0 else 0.10), rng)
		t += eighth
		step += 1

static func _add_kick(buf: PackedFloat32Array, start: int, gain: float) -> void:
	var length: int = mini(int(0.32 * SAMPLE_RATE), buf.size() - start)
	var phase: float = 0.0
	for i in range(maxi(0, length)):
		var tsec: float = float(i) / SAMPLE_RATE
		var f: float = 42.0 + 95.0 * exp(-tsec * 28.0)
		phase += f / SAMPLE_RATE
		buf[start + i] += sin(phase * TAU) * exp(-tsec * 9.0) * gain

## brightness: 0이면 둔탁, 1에 가까울수록 고역(하이햇) 성향.
static func _add_noise_hit(buf: PackedFloat32Array, start: int, decay_sec: float, brightness: float, gain: float, rng: RandomNumberGenerator) -> void:
	var length: int = mini(int(decay_sec * 3.0 * SAMPLE_RATE), buf.size() - start)
	var lp: float = 0.0
	for i in range(maxi(0, length)):
		var tsec: float = float(i) / SAMPLE_RATE
		var n: float = rng.randf_range(-1.0, 1.0)
		lp += (n - lp) * 0.3
		var s: float = lerpf(lp, n - lp, brightness)
		buf[start + i] += s * exp(-tsec / decay_sec) * gain

## 16분음표 근음 오스티나토(옥타브·단2도 긴장음 섞음), 필터된 톱니파.
static func _add_bass(buf: PackedFloat32Array, chords: Array, chord_sec: float, beat_sec: float, gain: float) -> void:
	var sixteenth: float = beat_sec * 0.25
	var pattern: Array = [0, 0, 12, 0, 0, 1, 0, 12]
	var total_sec: float = float(buf.size()) / SAMPLE_RATE
	var step: int = 0
	var t: float = 0.0
	while t < total_sec:
		var root: float = float(chords[int(t / chord_sec) % chords.size()][0]) - 12.0
		var note: float = root + float(pattern[step % pattern.size()])
		var f: float = midi_hz(note)
		var start: int = int(t * SAMPLE_RATE)
		var length: int = mini(int(sixteenth * 0.9 * SAMPLE_RATE), buf.size() - start)
		var phase: float = 0.0
		var lp: float = 0.0
		for i in range(maxi(0, length)):
			var tsec: float = float(i) / SAMPLE_RATE
			phase = fmod(phase + f / SAMPLE_RATE, 1.0)
			lp += ((2.0 * phase - 1.0) - lp) * (0.05 + 0.12 * exp(-tsec * 30.0))
			buf[start + i] += lp * exp(-tsec * 10.0) * gain
		t += sixteenth
		step += 1

# ── 출력 ──────────────────────────────────────────────

static func _to_wav(buf: PackedFloat32Array, loop_len: int) -> AudioStreamWAV:
	var peak: float = 0.0001
	for i in range(loop_len):
		peak = maxf(peak, absf(buf[i]))
	var norm: float = 0.85 / peak
	var data := PackedByteArray()
	data.resize(loop_len * 2)
	for i in range(loop_len):
		var v: float = tanh(buf[i] * norm * 1.1) / tanh(1.1)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = loop_len
	return wav
