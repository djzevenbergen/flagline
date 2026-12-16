class_name Mulaw
extends RefCounted
## G.711 mu-law: 16-bit audio in 8 bits per sample. A prototype voice codec
## in pure GDScript, so it works on every export. 16 kHz mono = 16 KB/s per
## speaker; swap for Opus later to cut that by ~8x.

const BIAS := 0x84
const CLIP := 32635

static var _decode_table := PackedFloat32Array()


static func encode(samples: PackedFloat32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(samples.size())
	for i in samples.size():
		out[i] = encode_sample(samples[i])
	return out


static func encode_sample(x: float) -> int:
	var s := clampi(int(x * 32767.0), -32767, 32767)
	var sign_bit := 0
	if s < 0:
		sign_bit = 0x80
		s = -s
	s = mini(s, CLIP) + BIAS
	var exponent := 7
	var mask := 0x4000
	while exponent > 0 and (s & mask) == 0:
		exponent -= 1
		mask >>= 1
	var mantissa := (s >> (exponent + 3)) & 0x0F
	return ~(sign_bit | (exponent << 4) | mantissa) & 0xFF


static func decode_sample(u: int) -> float:
	if _decode_table.is_empty():
		_decode_table.resize(256)
		for b in 256:
			var v := ~b & 0xFF
			var t := (((v & 0x0F) << 3) + BIAS) << ((v >> 4) & 0x07)
			var s := (BIAS - t) if (v & 0x80) != 0 else (t - BIAS)
			_decode_table[b] = s / 32768.0
	return _decode_table[u]
