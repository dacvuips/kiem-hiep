extends Node
class_name WeatherAudio
## Tiếng mưa + sấm cho WorldAmbience — TỰ TẠO bằng nhiễu lọc (bộ âm thanh gốc đã giải nén không có sound_s006..s012),
## dựng 1 lần rồi giữ trong bộ nhớ (~1 MB). Phát qua bus SFX (tắt âm hiệu ứng trong Cài đặt là tắt luôn).
##   Mưa: vòng lặp 4 giây nhiễu trắng qua lọc thông thấp + lộp độp ngẫu nhiên; mưa nhỏ nhỏ tiếng, mưa sấm to hơn.
##   Sấm: nhiễu nâu (rền) kéo dài ~3,5 giây, mở đầu tiếng nổ rắc; phát sau chớp 0,4-1,6 giây (âm đến sau ánh sáng).

const RATE := 22050
static var _rain_stream: AudioStreamWAV
static var _thunder_streams: Array[AudioStreamWAV] = []

var _rain: AudioStreamPlayer
var _thunder: AudioStreamPlayer
var _rain_vol := 0.0          ## 0..1 hiện tại (trượt tới mục tiêu)
var _rain_target := 0.0
var _last_flash := -1.0
var _thunder_at := -1.0
var _thunder_gain := 0.0

func _ready() -> void:
	var bus := &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master"
	_rain = AudioStreamPlayer.new()
	_rain.bus = bus
	_rain.volume_db = -80.0
	add_child(_rain)
	_thunder = AudioStreamPlayer.new()
	_thunder.bus = bus
	add_child(_thunder)

## Gọi mỗi khung từ WorldAmbience: rain = 0 không mưa, 0.5 mưa nhỏ, 1 mưa sấm; storm = có sấm.
func update(delta: float, rain: float, storm: bool) -> void:
	_rain_target = rain
	_rain_vol = move_toward(_rain_vol, _rain_target, delta * 0.35)
	if _rain_vol > 0.001:
		if _rain.stream == null:
			_rain.stream = _rain_loop()
		if not _rain.playing:
			_rain.play()
		_rain.volume_db = linear_to_db(_rain_vol * 0.55)
	elif _rain.playing:
		_rain.stop()
	if not storm:
		_thunder_at = -1.0
		return
	var now := WorldClock.now_unix()
	var ls := WorldClock.lightning_start(now)
	var at: float = ls[0]
	if at > 0.0 and at != _last_flash and now - at < 0.5:
		_last_flash = at
		var h: int = ls[2]
		_thunder_at = at + 0.4 + float((h >> 4) % 1200) / 1000.0
		_thunder_gain = float(ls[1])
	if _thunder_at > 0.0 and now >= _thunder_at:
		_thunder_at = -1.0
		var list := _thunders()
		_thunder.stream = list[randi() % list.size()]
		_thunder.volume_db = linear_to_db(clampf(_thunder_gain, 0.1, 1.0) * 0.9)
		_thunder.play()

static func _rain_loop() -> AudioStreamWAV:
	if _rain_stream != null:
		return _rain_stream
	var n := RATE * 4
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.35            ## lọc thông thấp: hiss mềm
		lp2 += (lp - lp2) * 0.08         ## nền rì rào trầm
		var v := lp * 0.45 + lp2 * 0.9
		if rng.randf() < 0.0025:         ## giọt lộp độp
			v += rng.randf_range(0.3, 0.6) * (1.0 if rng.randf() < 0.5 else -1.0)
		## 0,1 giây đầu / cuối hoà nhau -> vòng lặp không nghe tiếng nối
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 14000.0))
	var fade := int(RATE * 0.1)
	for i in fade:
		var a := float(i) / fade
		var head := data.decode_s16(i * 2)
		var tail := data.decode_s16((n - fade + i) * 2)
		data.encode_s16((n - fade + i) * 2, int(tail * (1.0 - a) + head * a))
	_rain_stream = _wav(data)
	_rain_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_rain_stream.loop_begin = 0
	_rain_stream.loop_end = n - 1
	return _rain_stream

static func _thunders() -> Array[AudioStreamWAV]:
	if not _thunder_streams.is_empty():
		return _thunder_streams
	for variant in 3:
		var rng := RandomNumberGenerator.new()
		rng.seed = 777 + variant * 31
		var dur := 3.0 + variant * 0.5
		var n := int(RATE * dur)
		var data := PackedByteArray()
		data.resize(n * 2)
		var brown := 0.0
		var lp := 0.0
		for i in n:
			var t := float(i) / RATE
			brown = clampf(brown + rng.randf_range(-1.0, 1.0) * 0.06, -1.0, 1.0)
			lp += (brown - lp) * 0.05
			var env := minf(t / 0.04, 1.0) * exp(-t * (1.1 - variant * 0.15))
			env *= 0.75 + 0.25 * sin(t * (5.0 + variant * 1.7))      ## rền từng đợt
			var crack := rng.randf_range(-1.0, 1.0) * exp(-t * 14.0) * 0.6   ## tiếng nổ rắc đầu
			var v := lp * 2.2 * env + crack
			data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 26000.0))
		_thunder_streams.append(_wav(data))
	return _thunder_streams

static func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = false
	s.data = data
	return s
