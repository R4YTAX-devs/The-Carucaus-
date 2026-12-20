extends RefCounted
## Every sound in the game is synthesised from maths at start-up. No audio files needed.
## make_all() is run in a background thread while the world is loading.


static func _wav(s: PackedFloat32Array, rate: int, loop := false, gain := 1.0) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(s.size() * 2)
	for i in s.size():
		data.encode_s16(i * 2, clampi(int(s[i] * gain * 32767.0), -32768, 32767))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = s.size()
	return w


# crossfade the tail into the head so a loop has no click
static func _loopify(s: PackedFloat32Array, fade: int) -> PackedFloat32Array:
	var n := s.size() - fade
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = s[i]
	for i in fade:
		var k := float(i) / fade
		out[i] = s[i] * k + s[n + i] * (1.0 - k)
	return out


static func wind() -> AudioStreamWAV:
	var rate := 11025
	var fade := rate
	var n := rate * 7 + fade
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var out := PackedFloat32Array()
	out.resize(n)
	var y1 := 0.0
	var y2 := 0.0
	for i in n:
		var t := float(i) / rate
		var gust := 0.55 + 0.45 * sin(t * 0.9) * sin(t * 0.37 + 1.0)
		var a1 := 0.02 + 0.05 * gust
		var a2 := 0.004 + 0.012 * gust
		var x := r.randf() * 2.0 - 1.0
		y1 += (x - y1) * a1
		y2 += (x - y2) * a2
		out[i] = (y1 * 1.4 + y2 * 5.0) * (0.35 + 0.65 * gust)
	return _wav(_loopify(out, fade), rate, true, 0.9)


static func crackle() -> AudioStreamWAV:
	var rate := 22050
	var fade := rate / 2
	var n := rate * 4 + fade
	var r := RandomNumberGenerator.new()
	r.seed = 9
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var x := r.randf() * 2.0 - 1.0
		lp += (x - lp) * 0.03
		out[i] = lp * 0.55
	var pops := int(n / float(rate) * 14.0)
	for k in pops:
		var at := r.randi() % (n - 2000)
		var amp := r.randf_range(0.15, 0.9)
		var ln := r.randi_range(80, 900)
		var dec := r.randf_range(6.0, 22.0)
		var f := 0.0
		for j in ln:
			var tt := float(j) / ln
			var x := r.randf() * 2.0 - 1.0
			f += (x - f) * 0.7
			out[at + j] += f * amp * exp(-tt * dec) * 0.8
	return _wav(_loopify(out, fade), rate, true, 0.9)


static func drone() -> AudioStreamWAV:
	var rate := 8000
	var n := rate * 8
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / rate
		var m := 0.6 + 0.4 * sin(TAU * t / 8.0 * 2.0)
		var m2 := 0.6 + 0.4 * sin(TAU * t / 8.0 * 3.0 + 1.0)
		out[i] = (sin(TAU * 55.0 * t) * 0.5 + sin(TAU * 55.5 * t) * 0.4 + sin(TAU * 82.5 * t) * 0.22 * m + sin(TAU * 110.25 * t) * 0.12 * m2 + sin(TAU * 164.5 * t) * 0.04) * 0.5
	return _wav(out, rate, true, 0.8)


static func shot() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 1.6)
	var r := RandomNumberGenerator.new()
	r.seed = 21
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / rate
		var x := r.randf() * 2.0 - 1.0
		lp += (x - lp) * 0.35
		lp2 += (x - lp2) * 0.04
		var crack := x * exp(-t * 90.0) * 0.8
		var body := lp * exp(-t * 16.0) * 0.9
		var boom := sin(TAU * (45.0 + 70.0 * exp(-t * 18.0)) * t) * exp(-t * 9.0) * 1.0
		var tail := lp2 * exp(-t * 2.6) * 0.5
		var echo := lp2 * exp(-(t - 0.32) * 5.0) * 0.18 if t > 0.32 else 0.0
		out[i] = crack + body + boom + tail + echo
	return _wav(out, rate, false, 0.8)


static func click() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.12)
	var r := RandomNumberGenerator.new()
	r.seed = 3
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / rate
		out[i] = (r.randf() * 2.0 - 1.0) * exp(-t * 90.0) * 0.8 + sin(TAU * 900.0 * t) * exp(-t * 60.0) * 0.3
	return _wav(out, rate)


static func step(seed_v: int) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.32)
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var out := PackedFloat32Array()
	out.resize(n)
	var f := 0.0
	var grains: Array = []
	for g in 9:
		grains.append([r.randf() * 0.14, r.randf_range(0.4, 1.0)])
	for i in n:
		var t := float(i) / rate
		var x := r.randf() * 2.0 - 1.0
		f += (x - f) * 0.45
		var env := 0.0
		for g in grains:
			var dt: float = t - g[0]
			if dt > 0.0:
				env += g[1] * exp(-dt * 55.0)
		out[i] = f * env * 0.35 + sin(TAU * 70.0 * t) * exp(-t * 30.0) * 0.25
	return _wav(out, rate, false, 0.8)


static func chop() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.45)
	var r := RandomNumberGenerator.new()
	r.seed = 12
	var out := PackedFloat32Array()
	out.resize(n)
	var f := 0.0
	for i in n:
		var t := float(i) / rate
		var x := r.randf() * 2.0 - 1.0
		f += (x - f) * 0.3
		out[i] = sin(TAU * (150.0 - 80.0 * t) * t) * exp(-t * 14.0) * 0.9 + f * exp(-t * 35.0) * 0.6
	return _wav(out, rate, false, 0.9)


static func thud() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.3)
	var r := RandomNumberGenerator.new()
	r.seed = 14
	var out := PackedFloat32Array()
	out.resize(n)
	var f := 0.0
	for i in n:
		var t := float(i) / rate
		var x := r.randf() * 2.0 - 1.0
		f += (x - f) * 0.12
		out[i] = sin(TAU * 95.0 * t) * exp(-t * 20.0) * 0.8 + f * exp(-t * 28.0) * 0.8
	return _wav(out, rate, false, 0.9)


static func growl() -> AudioStreamWAV:
	var rate := 16000
	var n := int(rate * 1.8)
	var r := RandomNumberGenerator.new()
	r.seed = 33
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var f := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var fr := 48.0 + 18.0 * sin(t * 2.2) + 9.0 * sin(t * 13.0) + 14.0 * (t / 1.8)
		ph += fr / rate
		var saw := fmod(ph, 1.0) * 2.0 - 1.0
		var x := r.randf() * 2.0 - 1.0
		f += (x - f) * 0.18
		lp += (saw - lp) * 0.16
		var env := sin(PI * clampf(t / 1.8, 0.0, 1.0))
		out[i] = (lp * 1.2 + f * 0.45) * env * (0.7 + 0.3 * sin(t * 31.0))
	return _wav(out, rate, false, 0.9)


static func screech() -> AudioStreamWAV:
	var rate := 16000
	var n := int(rate * 1.1)
	var r := RandomNumberGenerator.new()
	r.seed = 44
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var ph2 := 0.0
	var f := 0.0
	for i in n:
		var t := float(i) / rate
		var fr := 520.0 + 420.0 * sin(t * 6.0) * exp(-t * 1.2) + 260.0 * t
		ph += fr / rate
		ph2 += fr * 1.51 / rate
		var x := r.randf() * 2.0 - 1.0
		f += (x - f) * 0.5
		var env := minf(t * 12.0, 1.0) * exp(-t * 2.2)
		out[i] = (sin(TAU * ph) * 0.45 + sin(TAU * ph2) * 0.25 + f * 0.3) * env
	return _wav(out, rate, false, 0.8)


static func heartbeat() -> AudioStreamWAV:
	var rate := 11025
	var n := rate
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / rate
		var a := sin(TAU * 58.0 * t) * exp(-t * 22.0)
		var t2 := t - 0.27
		var b := 0.0
		if t2 > 0.0:
			b = sin(TAU * 50.0 * t2) * exp(-t2 * 24.0) * 0.75
		out[i] = (a + b) * 0.9
	return _wav(out, rate, false, 0.9)


static func howl() -> AudioStreamWAV:
	var rate := 16000
	var n := rate * 5
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / rate
		var base := 330.0 + 260.0 * sin(PI * clampf(t / 3.8, 0.0, 1.0)) - 60.0 * clampf((t - 3.0) / 2.0, 0.0, 1.0)
		ph += (base + 6.0 * sin(t * 36.0)) / rate
		var env := smoothstep(0.0, 0.8, t) * (1.0 - smoothstep(3.6, 5.0, t))
		out[i] = (sin(TAU * ph) * 0.6 + sin(TAU * ph * 2.0) * 0.18 + sin(TAU * ph * 3.0) * 0.06) * env * 0.5
	return _wav(out, rate, false, 0.8)


static func pickup() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.3)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / rate
		var a := sin(TAU * 1250.0 * t) * exp(-t * 18.0)
		var t2 := t - 0.06
		var b := 0.0
		if t2 > 0.0:
			b = sin(TAU * 1760.0 * t2) * exp(-t2 * 16.0)
		out[i] = (a + b) * 0.4
	return _wav(out, rate)


static func make_all() -> Dictionary:
	return {
		"wind": wind(), "crackle": crackle(), "drone": drone(), "shot": shot(), "click": click(),
		"step0": step(1), "step1": step(2), "step2": step(3), "chop": chop(), "thud": thud(),
		"growl": growl(), "screech": screech(), "heart": heartbeat(), "howl": howl(), "pickup": pickup()}
