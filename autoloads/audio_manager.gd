extends Node

## T8.06 — SFX + nhạc nền synth-chiptune 16-bit PCM sinh bằng code, không cần file ngoài.
## play_music() được gọi từ menu/level_select/editor/level_controller (idempotent).

const RATE := 22050
const MUTE_THRESHOLD_DB := -23.9

var volume_db: float = 0.0
var _sfx: Dictionary = {}
var _music_stream: AudioStreamWAV = null
var _music_player: AudioStreamPlayer = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_all()


func sfx_names() -> Array:
	return _sfx.keys()


func has_sfx(sfx_name: String) -> bool:
	return _sfx.has(sfx_name)


func _effective_sfx_db() -> float:
	if volume_db <= MUTE_THRESHOLD_DB:
		return -80.0
	return volume_db - 2.0


func _effective_music_db() -> float:
	if volume_db <= MUTE_THRESHOLD_DB:
		return -80.0
	return volume_db - 9.0


func play_sfx(sfx_name: String) -> bool:
	if not _sfx.has(sfx_name):
		return false
	# Headless (test/E2E) khong co audio driver that: playback chi bi AudioServer
	# giai phong sau 1 buffer mix, nen tao playback roi thoat ngay se leak.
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
	# Slider cài đặt phải ảnh hưởng ngay tới nhạc đang phát, không chỉ SFX sau này.
	if _music_player != null and is_instance_valid(_music_player):
		_music_player.volume_db = _effective_music_db()


func _exit_tree() -> void:
	stop_music()
	# Dừng + giải phóng player đang phát trước khi thoát để AudioServer không
	# giữ playback/WAV lại (tránh "ObjectDB instances were leaked at exit").
	for child in get_children():
		if child is AudioStreamPlayer:
			var p := child as AudioStreamPlayer
			p.stop()
			p.stream = null
			p.free()
	_sfx.clear()


## T8.06 — nhạc nền synth-chiptune 16-bit PCM tự sinh (không cần file ngoài).
## Track loop mượt; headless trả về true ngay để tránh leak playback.
func play_music() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	if is_music_playing():
		return true # menu -> level -> level kế tiếp không restart track
	if _music_stream == null:
		return false
	stop_music()
	_music_player = AudioStreamPlayer.new()
	_music_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_music_player.stream = _music_stream
	_music_player.volume_db = _effective_music_db()
	add_child(_music_player)
	_music_player.play()
	return true


func stop_music() -> void:
	if _music_player == null:
		return
	_music_player.stop()
	_music_player.stream = null
	_music_player.free()
	_music_player = null


func has_music() -> bool:
	return _music_stream != null


func is_music_playing() -> bool:
	return _music_player != null and is_instance_valid(_music_player) and _music_player.playing


func _build_all() -> void:
	_sfx["click"] = _tone(1046.5, 1318.5, 0.055, 0.38)
	_sfx["jump"] = _tone(380.0, 760.0, 0.12, 0.42)
	_sfx["checkpoint"] = _tone_seq([523.25, 659.25, 783.99], 0.085, 0.42)
	_sfx["death"] = _death_sfx(0.28, 0.48)
	_sfx["portal"] = _tone(660.0, 330.0, 0.22, 0.42)
	_sfx["win"] = _tone_seq([523.25, 659.25, 783.99, 1046.5], 0.095, 0.45)
	_sfx["door"] = _tone(260.0, 520.0, 0.16, 0.40)
	_sfx["tether"] = _tone(220.0, 440.0, 0.16, 0.30)
	_music_stream = _chiptune_loop()


## 4 ô nhịp (32 bước móc đơn, ~7.06s @ 136 BPM), signed 16-bit PCM sạch không rè/click.
## Tiến trình hợp âm Am -> F -> C -> G/E mang cảm giác cyber-arcade nhịp nhàng.
func _chiptune_loop() -> AudioStreamWAV:
	var bpm := 136.0
	var step_sec := (60.0 / bpm) * 0.5
	var step_n := int(roundf(float(RATE) * step_sec))
	var steps := 32
	var total_n := step_n * steps
	var data := PackedByteArray()
	data.resize(total_n * 2)

	# 4 bar chord progression: Am (0..7), F (8..15), C (16..23), G->E (24..31)
	var bass_notes := [
		110.0, 110.0, 110.0, 164.81, 110.0, 110.0, 130.81, 164.81,
		87.31, 87.31, 87.31, 130.81, 87.31, 87.31, 110.0, 130.81,
		130.81, 130.81, 130.81, 196.0, 130.81, 130.81, 164.81, 196.0,
		98.0, 98.0, 98.0, 146.83, 82.41, 82.41, 123.47, 164.81,
	]
	var lead_notes := [
		440.0, 0.0, 523.25, 659.25, 587.33, 523.25, 440.0, 0.0,
		349.23, 0.0, 440.0, 523.25, 659.25, 587.33, 523.25, 0.0,
		523.25, 0.0, 659.25, 783.99, 659.25, 587.33, 523.25, 440.0,
		392.0, 493.88, 587.33, 659.25, 587.33, 493.88, 440.0, 329.63,
	]
	var arp_a := [
		220.0, 261.63, 329.63, 440.0, 329.63, 261.63, 220.0, 329.63,
		174.61, 220.0, 261.63, 349.23, 261.63, 220.0, 174.61, 261.63,
		261.63, 329.63, 392.0, 523.25, 392.0, 329.63, 261.63, 392.0,
		196.0, 246.94, 293.66, 392.0, 164.81, 246.94, 329.63, 246.94,
	]

	var inv_rate := 1.0 / float(RATE)
	var bass_ph := 0.0
	var lead_ph := 0.0
	var arp_ph := 0.0
	var kick_ph := 0.0
	var rng_state: int = 1337
	var fade_edge := mini(220, step_n / 4)

	for s in range(steps):
		var bf: float = float(bass_notes[s])
		var lf: float = float(lead_notes[s])
		var af: float = float(arp_a[s])
		var bass_inc := TAU * bf * inv_rate
		var lead_inc := TAU * lf * inv_rate
		var arp_inc := TAU * af * inv_rate
		var has_kick := (s % 2 == 0)
		var has_hat := (s % 2 == 1)
		if has_kick:
			kick_ph = 0.0
		var base_idx := s * step_n

		for j in range(step_n):
			var local_t := float(j) * inv_rate
			var u := float(j) / float(step_n)

			# Bass: ấm, mượt (sine + hài bậc 2 nhẹ), envelope tròn không click
			bass_ph += bass_inc
			if bass_ph >= TAU:
				bass_ph -= TAU
			var b_att := minf(local_t / 0.008, 1.0)
			var b_env := b_att * exp(-2.4 * u)
			var bass_sig := (sin(bass_ph) * 0.78 + sin(bass_ph * 2.0) * 0.22) * b_env * 0.30

			# Lead: giai điệu synth sáng (soft pulse từ 2 sóng hài lẻ)
			var lead_sig := 0.0
			if lf > 0.0:
				lead_ph += lead_inc
				if lead_ph >= TAU:
					lead_ph -= TAU
				var l_att := minf(local_t / 0.010, 1.0)
				var l_rel := minf((step_sec - local_t) / 0.018, 1.0)
				var l_env := l_att * l_rel * exp(-1.6 * u)
				var l_wave := sin(lead_ph) * 0.72 + sin(lead_ph * 3.0) * 0.20 + sin(lead_ph * 2.0) * 0.08
				lead_sig = l_wave * l_env * 0.22

			# Arpeggio: lớp nền hài hòa nhẹ (sine/triangle)
			arp_ph += arp_inc
			if arp_ph >= TAU:
				arp_ph -= TAU
			var a_att := minf(local_t / 0.006, 1.0)
			var a_env := a_att * exp(-3.5 * u)
			var arp_sig := (sin(arp_ph) * 0.85 + sin(arp_ph * 2.0) * 0.15) * a_env * 0.12

			# Kick trên phách mạnh (pitch drop 130Hz -> 44Hz)
			var perc_sig := 0.0
			if has_kick and local_t < 0.13:
				var kf := 44.0 + 88.0 * exp(-local_t * 36.0)
				kick_ph += TAU * kf * inv_rate
				var k_env := minf(local_t / 0.003, 1.0) * exp(-local_t * 24.0)
				perc_sig = sin(kick_ph) * k_env * 0.28
			elif has_hat and local_t < 0.032:
				rng_state = (rng_state * 1664525 + 1013904223) & 0x7fffffff
				var n_val := (float(rng_state) / 1073741823.5) - 1.0
				var h_env := exp(-local_t * 110.0)
				perc_sig = n_val * h_env * 0.065

			var mix := bass_sig + lead_sig + arp_sig + perc_sig
			var global_idx := base_idx + j
			if global_idx < fade_edge:
				mix *= float(global_idx) / float(fade_edge)
			elif global_idx >= total_n - fade_edge:
				mix *= float(total_n - 1 - global_idx) / float(fade_edge)
			# Soft limiter tránh clipping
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


## Chuỗi nốt nối tiếp (checkpoint, win), 16-bit PCM có fade-in/out từng nốt.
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
		lp = lerpf(lp, white, 0.22) # low-pass filter mượt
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
