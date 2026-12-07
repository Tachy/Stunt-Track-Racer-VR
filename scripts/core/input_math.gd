class_name InputMath
## Normalisation of raw joypad axes using calibration values.


## Pedal: 0 at rest value, 1 at full value (works for inverted and combined axes).
static func pedal_norm(v: float, rest: float, full: float) -> float:
	if absf(full - rest) < 0.05:
		return 0.0
	return clampf((v - rest) / (full - rest), 0.0, 1.0)


## Steering: -1 at full left, +1 at full right. vmin / vmax are the raw
## values reached at the left / right stop (vmin may be the larger one on an
## inverted axis), center is the raw value of the straight wheel. The mapping
## is symmetric around the centre with the larger of the two sides as full
## lock, so the straight wheel always reads 0 even when the calibration
## stopped short of one end stop.
static func axis_norm(v: float, vmin: float, vmax: float, center := 0.0) -> float:
	var half := maxf(absf(vmin - center), absf(vmax - center))
	if half < 0.05 or absf(vmax - vmin) < 0.1:
		return 0.0
	var dir := signf(vmax - vmin)
	return clampf((v - center) * dir / half, -1.0, 1.0)
