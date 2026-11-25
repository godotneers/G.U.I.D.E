extends Control
## Renders the state history of a single action over the last second as a
## small step graph (like a logic analyzer trace).
##
## History is stored in fixed time buckets rather than per frame, so the cost
## is independent of the frame rate and short (single frame) triggers are not
## lost at high frame rates: each bucket keeps the highest level seen while it
## was current.

## Number of buckets shown in the timeline.
const BUCKET_COUNT:int = 100
## Duration of a single bucket in microseconds (100 x 10ms = 1 second).
const BUCKET_USEC:int = 10_000
## Minimum time between two redraws (~30 Hz), so drawing cost does not
## scale with the bucket resolution or the frame rate. Measured with 50
## constantly active actions (debug build), a redraw costs ~16us, so this
## limits drawing to ~25ms of CPU time per second at any frame rate.
## Redrawing on every bucket change (up to 100 Hz) was about 3x as expensive.
const REDRAW_INTERVAL_USEC:int = 33_333

const LEVEL_IDLE:int = 0
const LEVEL_ONGOING:int = 1
const LEVEL_TRIGGERED:int = 2

var triggered_color:Color = Color(1.0, 0.35, 0.35)

var _buckets:PackedByteArray = PackedByteArray()
var _head:int = 0
var _bucket_end_usec:int = 0
## Last time a non-idle level was recorded. If the whole window is idle
## the graph is a flat line and does not need to be redrawn.
var _last_active_usec:int = -1_000_000_000
var _points:PackedVector2Array = PackedVector2Array()
var _needs_redraw:bool = true
var _last_redraw_usec:int = 0


func _init() -> void:
	_buckets.resize(BUCKET_COUNT)
	_buckets.fill(LEVEL_IDLE)
	custom_minimum_size = Vector2(100, 14)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Records the given level for the current point in time.
func record(level:int, now_usec:int) -> void:
	var changed:bool = false

	if _bucket_end_usec == 0:
		_bucket_end_usec = now_usec + BUCKET_USEC

	if now_usec >= _bucket_end_usec:
		var elapsed_buckets:int = (now_usec - _bucket_end_usec) / BUCKET_USEC + 1
		_bucket_end_usec += elapsed_buckets * BUCKET_USEC
		# Buckets skipped during a long frame get the newly observed level.
		for i in mini(elapsed_buckets, BUCKET_COUNT):
			_head = (_head + 1) % BUCKET_COUNT
			_buckets[_head] = level
		changed = true
	elif level > _buckets[_head]:
		_buckets[_head] = level
		changed = true

	if level != LEVEL_IDLE:
		_last_active_usec = now_usec

	# Only redraw while there is something non-flat inside the window.
	if changed and now_usec - _last_active_usec <= (BUCKET_COUNT + 1) * BUCKET_USEC:
		_needs_redraw = true

	if _needs_redraw and now_usec - _last_redraw_usec >= REDRAW_INTERVAL_USEC:
		_needs_redraw = false
		_last_redraw_usec = now_usec
		queue_redraw()


func _draw() -> void:
	var w:float = size.x
	var h:float = size.y
	var step:float = w / BUCKET_COUNT
	var line_color:Color = get_theme_color(&"font_color", &"Label")

	draw_rect(Rect2(Vector2.ZERO, size), Color(line_color, 0.08))

	_points.clear()
	var previous:int = -1
	var trigger_start:float = -1.0
	for i in BUCKET_COUNT:
		# oldest bucket first
		var level:int = _buckets[(_head + 1 + i) % BUCKET_COUNT]
		var x:float = i * step

		if level == LEVEL_TRIGGERED and trigger_start < 0:
			trigger_start = x
		elif level != LEVEL_TRIGGERED and trigger_start >= 0:
			draw_rect(Rect2(trigger_start, 0, x - trigger_start, h), Color(triggered_color, 0.35))
			trigger_start = -1.0

		if level != previous:
			var y:float = _level_y(level, h)
			if previous >= 0:
				_points.append(Vector2(x, _level_y(previous, h)))
			_points.append(Vector2(x, y))
			previous = level

	if trigger_start >= 0:
		draw_rect(Rect2(trigger_start, 0, w - trigger_start, h), Color(triggered_color, 0.35))
	_points.append(Vector2(w, _level_y(previous, h)))

	draw_polyline(_points, line_color, 1.0)


func _level_y(level:int, h:float) -> float:
	return (h - 1.0) - level * (h - 2.0) / 2.0
