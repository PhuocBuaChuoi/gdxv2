extends Node

## T8.06 — SFX + Nhạc nền đa track 16-bit PCM (Menu Synthwave + Gameplay Chiptune)
## Hỗ trợ tự động nạp file nhạc AI ngoài (.ogg / .wav) nếu đặt trong res://assets/audio/ (bgm_menu.ogg, bgm_game.ogg).

const RATE := 22050
const MUTE_THRESHOLD_DB := -23.9
const SFX_KEYS := ["click", "jump", "checkpoint", "death", "portal", "win", "door", "tether", "coin", "buy"]

var volume_db: float = 0.0
var _sfx: Dictionary = {}
var _music_stream: AudioStreamWAV = null
var _menu_music_stream: AudioStream = null
var _game_music_stream: AudioStream = null
var _music_player: AudioStreamPlayer = null
var _active_track: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Không sinh toàn bộ PCM đồng bộ lúc mở game — chỉ nạp/giải nén theo tài nguyên khi dùng.


func sfx_names() -> Array:
	_ensure_all_built()
	return _sfx.keys()


func has_sfx(sfx_name: String) -> bool:
	if _sfx.has(sfx_name):
		return true
	if SFX_KEYS.has(sfx_name):
		_ensure_sfx_item(sfx_name)
		return _sfx.has(sfx_name)
	return false


func _effective_sfx_db() -> float:
	if volume_db <= MUTE_THRESHOLD_DB:
		return -80.0
	return volume_db - 2.0


func _effective_music_db() -> float:
	if volume_db <= MUTE_THRESHOLD_DB:
		return -80.0
	return volume_db - 9.0


func play_sfx(sfx_name: String) -> bool:
	if not has_sfx(sfx_name):
		return false
	if DisplayServer.get_name() == "headless":
		return true
	var p := AudioStreamPlayer.new()
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	p.stream = _sfx[sfx_name]
	p.volume_db = _effective_sfx_db()
	p.finished.connect(p.queue_free)
	add_child(p)
	p.play()
	return true


func set_volume(db: float) -> void:
	volume_db = clampf(db, -24.0, 0.0)
	if _music_player != null and is_instance_valid(_music_player):
		_music_player.volume_db = _effective_music_db()


func _exit_tree() -> void:
	stop_music()
	for child in get_children():
		if child is AudioStreamPlayer:
			var p := child as AudioStreamPlayer
			p.stop()
			p.stream = null
			p.free()
	_sfx.clear()
	_music_stream = null
	_menu_music_stream = null
	_game_music_stream = null


func _pick_stream(track: String) -> AudioStream:
	if track == "menu":
		if _menu_music_stream == null:
			var ext_menu := _load_optional_external_track("bgm_menu")
			_menu_music_stream = ext_menu if ext_menu != null else _menu_synth_loop()
		return _menu_music_stream
	if _game_music_stream == null:
		var ext_game := _load_optional_external_track("bgm_game")
		if ext_game != null:
			_game_music_stream = ext_game
		else:
			if _music_stream == null:
				_music_stream = _chiptune_loop()
			_game_music_stream = _music_stream
	return _game_music_stream


## Hỗ trợ track = "game" (mặc định, giữ tương thích tham số rỗng) hoặc "menu".
func play_music(track: String = "game") -> bool:
	var target := "menu" if track == "menu" else "game"
	if DisplayServer.get_name() == "headless":
		_active_track = target
		return true
	if is_music_playing() and _active_track == target:
		return true
	var stream := _pick_stream(target)
	if stream == null:
		return false
	stop_music()
	_active_track = target
	_music_player = AudioStreamPlayer.new()
	_music_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_music_player.stream = stream
	_music_player.volume_db = _effective_music_db()
	add_child(_music_player)
	_music_player.play()
	return true


func stop_music() -> void:
	_active_track = ""
	if _music_player == null:
		return
	_music_player.stop()
	_music_player.stream = null
	_music_player.free()
	_music_player = null


func has_music() -> bool:
	if _music_stream == null and _game_music_stream == null:
		_pick_stream("game")
	return _music_stream != null or _game_music_stream != null


func is_music_playing() -> bool:
	return _music_player != null and is_instance_valid(_music_player) and _music_player.playing


func _load_optional_external_track(base_name: String) -> AudioStream:
	var vault := get_node_or_null("/root/AssetVault")
	if vault != null and vault.has_method("has_entry"):
		var pcm_key := "res://assets/audio/" + base_name + ".pcm16"
		if bool(vault.call("has_entry", pcm_key)):
			var raw: PackedByteArray = vault.call("get_bytes", pcm_key) as PackedByteArray
			if raw.size() > 64:
				var w := _wrap_16bit(raw)
				w.loop_mode = AudioStreamWAV.LOOP_FORWARD
				w.loop_begin = 0
				w.loop_end = raw.size() / 2
				return w
	for ext: String in [".ogg", ".wav", ".mp3"]:
		var path: String = "res://assets/audio/" + base_name + ext
		if ResourceLoader.exists(path):
			var loaded := load(path) as AudioStream
			if loaded != null:
				return loaded
	return null


func _ensure_sfx_item(sfx_name: String) -> void:
	if _sfx.has(sfx_name):
		return
	match sfx_name:
		"click":
			_sfx["click"] = _tone(1046.5, 1318.5, 0.055, 0.38)
		"jump":
			_sfx["jump"] = _tone(380.0, 760.0, 0.12, 0.42)
		"checkpoint":
			_sfx["checkpoint"] = _tone_seq([523.25, 659.25, 783.99], 0.085, 0.42)
		"death":
			_sfx["death"] = _death_sfx(0.28, 0.48)
		"portal":
			_sfx["portal"] = _tone(660.0, 330.0, 0.22, 0.42)
		"win":
			_sfx["win"] = _tone_seq([523.25, 659.25, 783.99, 1046.5], 0.095, 0.45)
		"door":
			_sfx["door"] = _tone(260.0, 520.0, 0.16, 0.40)
		"tether":
			_sfx["tether"] = _tone(220.0, 440.0, 0.16, 0.30)
		"coin":
			_sfx["coin"] = _tone_seq([987.77, 1318.51], 0.072, 0.44)
		"buy":
			_sfx["buy"] = _tone_seq([523.25, 659.25, 783.99, 1046.5, 1318.51], 0.062, 0.42)


func _ensure_all_built() -> void:
	for k in SFX_KEYS:
		_ensure_sfx_item(k)
	if _music_stream == null:
		_music_stream = _chiptune_loop()
	if _game_music_stream == null:
		var ext_game := _load_optional_external_track("bgm_game")
		_game_music_stream = ext_game if ext_game != null else _music_stream
	if _menu_music_stream == null:
		var ext_menu := _load_optional_external_track("bgm_menu")
		_menu_music_stream = ext_menu if ext_menu != null else _menu_synth_loop()


func _build_all() -> void:
	_ensure_all_built()


## 8 ô nhịp (64 bước móc đơn @ 138 BPM): A section (Am->F->C->G) + B section (Dm->Am->F->E7).
func _chiptune_loop() -> AudioStreamWAV:
	var bpm := 138.0
	var step_sec := (60.0 / bpm) * 0.5
	var step_n := int(roundf(float(RATE) * step_sec))
	var steps := 64
	var total_n := step_n * steps
	var data := PackedByteArray()
	data.resize(total_n * 2)

	var bass_notes := [
		# Bar 1-4: Am - F - C - G/E
		110.0, 110.0, 164.81, 110.0, 110.0, 130.81, 164.81, 110.0,
		87.31, 87.31, 130.81, 87.31, 87.31, 110.0, 130.81, 87.31,
		130.81, 130.81, 196.0, 130.81, 130.81, 164.81, 196.0, 130.81,
		98.0, 98.0, 146.83, 98.0, 82.41, 82.41, 123.47, 164.81,
		# Bar 5-8: Dm - Am - F - E7
		73.42, 73.42, 110.0, 73.42, 73.42, 87.31, 110.0, 73.42,
		110.0, 110.0, 164.81, 110.0, 110.0, 130.81, 164.81, 110.0,
		87.31, 87.31, 130.81, 87.31, 98.0, 98.0, 146.83, 98.0,
		82.41, 123.47, 164.81, 82.41, 103.83, 123.47, 164.81, 196.0,
	]
	var lead_notes := [
		440.0, 0.0, 523.25, 659.25, 587.33, 523.25, 440.0, 329.63,
		349.23, 0.0, 440.0, 523.25, 659.25, 587.33, 523.25, 440.0,
		523.25, 0.0, 659.25, 783.99, 880.0, 783.99, 659.25, 523.25,
		587.33, 659.25, 783.99, 659.25, 587.33, 493.88, 440.0, 392.0,
		587.33, 0.0, 698.46, 880.0, 783.99, 698.46, 587.33, 523.25,
		440.0, 0.0, 523.25, 659.25, 783.99, 659.25, 587.33, 523.25,
		523.25, 659.25, 698.46, 880.0, 783.99, 698.46, 587.33, 659.25,
		659.25, 0.0, 587.33, 659.25, 783.99, 830.61, 659.25, 440.0,
	]
	var arp_notes := [
		220.0, 261.63, 329.63, 440.0, 329.63, 261.63, 220.0, 329.63,
		174.61, 220.0, 261.63, 349.23, 261.63, 220.0, 174.61, 261.63,
		261.63, 329.63, 392.0, 523.25, 392.0, 329.63, 261.63, 392.0,
		196.0, 246.94, 293.66, 392.0, 164.81, 246.94, 329.63, 246.94,
		146.83, 220.0, 293.66, 349.23, 293.66, 220.0, 146.83, 261.63,
		220.0, 261.63, 329.63, 440.0, 329.63, 261.63, 220.0, 329.63,
		174.61, 220.0, 261.63, 349.23, 196.0, 246.94, 293.66, 392.0,
		164.81, 207.65, 246.94, 329.63, 246.94, 207.65, 164.81, 246.94,
	]

	var inv_rate := 1.0 / float(RATE)
	var bass_ph := 0.0
	var lead_ph := 0.0
	var arp_ph := 0.0
	var kick_ph := 0.0
	var snare_tone_ph := 0.0
	var rng_state: int = 1337
	var fade_edge := mini(220, step_n / 4)

	for s in range(steps):
		var bf: float = float(bass_notes[s])
		var lf: float = float(lead_notes[s])
		var af: float = float(arp_notes[s])
		var bass_inc := TAU * bf * inv_rate
		var lead_inc := TAU * lf * inv_rate
		var arp_inc := TAU * af * inv_rate
		var has_kick := (s % 4 == 0)
		var has_snare := (s % 4 == 2)
		var has_hat := (s % 2 == 1)
		if has_kick:
			kick_ph = 0.0
		if has_snare:
			snare_tone_ph = 0.0
		var base_idx := s * step_n

		for j in range(step_n):
			var local_t := float(j) * inv_rate
			var u := float(j) / float(step_n)

			bass_ph += bass_inc
			if bass_ph >= TAU:
				bass_ph -= TAU
			var b_env := minf(local_t / 0.008, 1.0) * exp(-2.3 * u)
			var bass_sig := (sin(bass_ph) * 0.76 + sin(bass_ph * 2.0) * 0.24) * b_env * 0.28

			var lead_sig := 0.0
			if lf > 0.0:
				lead_ph += lead_inc
				if lead_ph >= TAU:
					lead_ph -= TAU
				var l_env := minf(local_t / 0.010, 1.0) * minf((step_sec - local_t) / 0.016, 1.0) * exp(-1.4 * u)
				var l_wave := sin(lead_ph) * 0.68 + sin(lead_ph * 3.0) * 0.22 + sin(lead_ph * 2.0) * 0.10
				lead_sig = l_wave * l_env * 0.21

			arp_ph += arp_inc
			if arp_ph >= TAU:
				arp_ph -= TAU
			var a_env := minf(local_t / 0.006, 1.0) * exp(-3.4 * u)
			var arp_sig := (sin(arp_ph) * 0.85 + sin(arp_ph * 2.0) * 0.15) * a_env * 0.12

			var perc_sig := 0.0
			if has_kick and local_t < 0.12:
				var kf := 46.0 + 92.0 * exp(-local_t * 36.0)
				kick_ph += TAU * kf * inv_rate
				var k_env := minf(local_t / 0.003, 1.0) * exp(-local_t * 24.0)
				perc_sig += sin(kick_ph) * k_env * 0.26
			if has_snare and local_t < 0.095:
				snare_tone_ph += TAU * 185.0 * inv_rate
				rng_state = (rng_state * 1664525 + 1013904223) & 0x7fffffff
				var sn := (float(rng_state) / 1073741823.5) - 1.0
				var s_env := minf(local_t / 0.002, 1.0) * exp(-local_t * 28.0)
				perc_sig += (sin(snare_tone_ph) * 0.35 + sn * 0.65) * s_env * 0.12
			elif has_hat and local_t < 0.03:
				rng_state = (rng_state * 1664525 + 1013904223) & 0x7fffffff
				var n_val := (float(rng_state) / 1073741823.5) - 1.0
				perc_sig += n_val * exp(-local_t * 115.0) * 0.055

			var mix := bass_sig + lead_sig + arp_sig + perc_sig
			var global_idx := base_idx + j
			if global_idx < fade_edge:
				mix *= float(global_idx) / float(fade_edge)
			elif global_idx >= total_n - fade_edge:
				mix *= float(total_n - 1 - global_idx) / float(fade_edge)
			mix = clampf(mix, -0.95, 0.95)
			data.encode_s16(global_idx * 2, int(roundf(mix * 32767.0)))

	var w := _wrap_16bit(data)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = total_n
	return w


## Nhạc Menu / Shop dịu nhẹ kiểu Synthwave Twilight (8 ô nhịp @ 108 BPM): Cmaj7 -> Am7 -> Fmaj7 -> G6.
func _menu_synth_loop() -> AudioStreamWAV:
	var bpm := 108.0
	var step_sec := (60.0 / bpm) * 0.5
	var step_n := int(roundf(float(RATE) * step_sec))
	var steps := 64
	var total_n := step_n * steps
	var data := PackedByteArray()
	data.resize(total_n * 2)

	var bass_roots := [
		130.81, 130.81, 196.0, 130.81, 130.81, 164.81, 196.0, 130.81,
		110.0, 110.0, 164.81, 110.0, 110.0, 130.81, 164.81, 110.0,
		87.31, 87.31, 130.81, 87.31, 87.31, 110.0, 130.81, 87.31,
		98.0, 98.0, 146.83, 98.0, 98.0, 123.47, 146.83, 196.0,
		130.81, 130.81, 196.0, 130.81, 130.81, 164.81, 196.0, 130.81,
		110.0, 110.0, 164.81, 110.0, 110.0, 130.81, 164.81, 110.0,
		87.31, 87.31, 130.81, 87.31, 98.0, 98.0, 146.83, 98.0,
		130.81, 130.81, 164.81, 196.0, 130.81, 164.81, 196.0, 130.81,
	]
	var bell_notes := [
		523.25, 0.0, 659.25, 783.99, 987.77, 0.0, 783.99, 659.25,
		440.0, 0.0, 523.25, 659.25, 783.99, 0.0, 659.25, 523.25,
		349.23, 0.0, 440.0, 523.25, 659.25, 0.0, 523.25, 440.0,
		392.0, 0.0, 493.88, 587.33, 659.25, 587.33, 493.88, 0.0,
		523.25, 659.25, 783.99, 987.77, 1046.5, 0.0, 987.77, 783.99,
		659.25, 0.0, 783.99, 880.0, 659.25, 0.0, 523.25, 440.0,
		523.25, 659.25, 698.46, 0.0, 587.33, 659.25, 783.99, 0.0,
		659.25, 0.0, 587.33, 0.0, 523.25, 0.0, 0.0, 0.0,
	]

	var inv_rate := 1.0 / float(RATE)
	var bass_ph := 0.0
	var pad_ph := 0.0
	var bell_ph := 0.0
	var fade_edge := mini(240, step_n / 4)

	for s in range(steps):
		var bf := float(bass_roots[s])
		var lf := float(bell_notes[s])
		var bass_inc := TAU * bf * inv_rate
		var pad_inc := TAU * (bf * 2.0) * inv_rate
		var bell_inc := TAU * lf * inv_rate
		var base_idx := s * step_n

		for j in range(step_n):
			var local_t := float(j) * inv_rate
			var u := float(j) / float(step_n)

			bass_ph += bass_inc
			if bass_ph >= TAU:
				bass_ph -= TAU
			var b_env := minf(local_t / 0.015, 1.0) * exp(-1.8 * u)
			var bass_sig := sin(bass_ph) * b_env * 0.24

			pad_ph += pad_inc
			if pad_ph >= TAU:
				pad_ph -= TAU
			var pad_sig := (sin(pad_ph) * 0.65 + sin(pad_ph * 1.5) * 0.35) * 0.10

			var bell_sig := 0.0
			if lf > 0.0:
				bell_ph += bell_inc
				if bell_ph >= TAU:
					bell_ph -= TAU
				var l_env := minf(local_t / 0.008, 1.0) * exp(-3.0 * u)
				bell_sig = (sin(bell_ph) * 0.8 + sin(bell_ph * 2.0) * 0.2) * l_env * 0.18

			var mix := bass_sig + pad_sig + bell_sig
			var global_idx := base_idx + j
			if global_idx < fade_edge:
				mix *= float(global_idx) / float(fade_edge)
			elif global_idx >= total_n - fade_edge:
				mix *= float(total_n - 1 - global_idx) / float(fade_edge)
			mix = clampf(mix, -0.95, 0.95)
			data.encode_s16(global_idx * 2, int(roundf(mix * 32767.0)))

	var w := _wrap_16bit(data)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = total_n
	return w


## Blip sine mượt trượt tần số có tích phân pha liên tục (không click, 16-bit PCM).
func _tone(freq_from: float, freq_to: float, dur: float, vol: float) -> AudioStreamWAV:
	var n := maxi(1, int(float(RATE) * dur))
	var data := PackedByteArray()
	data.resize(n * 2)
	var ph := 0.0
	var inv_rate := 1.0 / float(RATE)
	var inv_dur := 1.0 / maxf(dur, 0.001)
	for i in range(n):
		var t := float(i) * inv_rate
		var u := t * inv_dur
		var f := lerpf(freq_from, freq_to, u)
		ph += TAU * f * inv_rate
		var att := minf(t / 0.004, 1.0)
		var rel := minf((dur - t) / 0.008, 1.0)
		var env := att * rel * exp(-2.8 * u)
		var sample := (sin(ph) * 0.85 + sin(ph * 2.0) * 0.15) * vol * env
		data.encode_s16(i * 2, clampi(int(roundf(sample * 32767.0)), -32768, 32767))
	return _wrap_16bit(data)


## Chuỗi nốt nối tiếp (checkpoint, win, coin, buy), 16-bit PCM có fade-in/out từng nốt.
func _tone_seq(freqs: Array, note_dur: float, vol: float) -> AudioStreamWAV:
	var note_n := maxi(1, int(float(RATE) * note_dur))
	var data := PackedByteArray()
	data.resize(note_n * freqs.size() * 2)
	var inv_rate := 1.0 / float(RATE)
	var inv_dur := 1.0 / maxf(note_dur, 0.001)
	for fi in range(freqs.size()):
		var f := float(freqs[fi])
		var ph := 0.0
		var inc := TAU * f * inv_rate
		var offset := fi * note_n
		for i in range(note_n):
			var t := float(i) * inv_rate
			ph += inc
			var att := minf(t / 0.004, 1.0)
			var rel := minf((note_dur - t) / 0.010, 1.0)
			var env := att * rel * exp(-2.6 * t * inv_dur)
			var sample := (sin(ph) * 0.82 + sin(ph * 2.0) * 0.18) * vol * env
			data.encode_s16((offset + i) * 2, clampi(int(roundf(sample * 32767.0)), -32768, 32767))
	return _wrap_16bit(data)


## Tiếng nổ + tụt âm trầm cho hiệu ứng chết (êm tai hơn white noise gắt).
func _death_sfx(dur: float, vol: float) -> AudioStreamWAV:
	var n := maxi(1, int(float(RATE) * dur))
	var data := PackedByteArray()
	data.resize(n * 2)
	var inv_rate := 1.0 / float(RATE)
	var inv_dur := 1.0 / maxf(dur, 0.001)
	var ph := 0.0
	var lp := 0.0
	var rng_state: int = 9001
	for i in range(n):
		var t := float(i) * inv_rate
		var u := t * inv_dur
		var f := lerpf(240.0, 55.0, u)
		ph += TAU * f * inv_rate
		rng_state = (rng_state * 1664525 + 1013904223) & 0x7fffffff
		var white := (float(rng_state) / 1073741823.5) - 1.0
		lp = lerpf(lp, white, 0.22)
		var att := minf(t / 0.004, 1.0)
		var env := att * exp(-4.2 * u)
		var sample := (sin(ph) * 0.55 + lp * 0.45) * vol * env
		data.encode_s16(i * 2, clampi(int(roundf(sample * 32767.0)), -32768, 32767))
	return _wrap_16bit(data)


func _wrap_16bit(data: PackedByteArray) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
