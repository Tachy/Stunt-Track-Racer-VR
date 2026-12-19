class_name InputMath
## Normalisation of raw joypad axes using calibration values.


## Pedal: 0 at rest value, 1 at full value (works for inverted and combined axes).
static func pedal_norm(v: float, rest: float, full: float) -> float:
	if absf(full - rest) < 0.05:
		return 0.0
	return clampf((v - rest) / (full - rest), 0.0, 1.0)


## Raw end-stop value of a steering axis. A wheel reports the full axis value
## (-1 / +1) at its end stop, so the calibration only decides the direction:
## the value where the wheel was held there is often short of the stop.
static func steer_stop(ext: float, center: float) -> float:
	return 1.0 if ext > center else -1.0


## Steering: -1 at full left, +1 at full right. vmin / vmax are the raw
## values reached at the left / right stop (vmin may be the larger one on an
## inverted axis), center is the raw value of the straight wheel. Each side is
## scaled on its own (centre -> 0, its end stop -> -1 / +1), so the straight
## wheel reads 0 and both end stops give full lock even when the centre is not
## halfway between the raw end values.
static func axis_norm(v: float, vmin: float, vmax: float, center := 0.0) -> float:
	if absf(vmax - vmin) < 0.1:
		return 0.0
	var dir := signf(vmax - vmin)
	var d := (v - center) * dir
	var side := absf(vmax - center) if d >= 0.0 else absf(vmin - center)
	if side < 0.05:
		return 0.0
	return clampf(d / side, -1.0, 1.0)


## Shift lever on an axis: +1 pushed to the side for shifting up, -1 to the
## other, 0 between. It lets go later than it takes (was: the last result),
## so a lever held near the threshold shifts only once.
static func lever_dir(v: float, rest: float, up: float, down: float, was: int) -> int:
	if pedal_norm(v, rest, up) > (0.35 if was == 1 else 0.6):
		return 1
	if pedal_norm(v, rest, down) > (0.35 if was == -1 else 0.6):
		return -1
	return 0


## Gearbox mode (Drivetrain.Mode) that can be driven: without paddles or
## a shift lever a wheel stays on automatic, without a clutch on manual.
static func usable_shift_mode(wanted: int, keyboard: bool, shifter: bool, clutch: bool) -> int:
	if keyboard or wanted == 0:
		return wanted
	if not shifter:
		return 0
	return wanted if clutch else 1
