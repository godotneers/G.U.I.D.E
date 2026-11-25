extends MarginContainer

const Timeline = preload("guide_debugger_timeline.gd")

## Whether to show a timeline of the last second next to each action.
@export var show_timelines:bool = true

@onready var _actions:Container = %Actions
@onready var _inputs:Container = %Inputs
@onready var _priorities:Container = %Priorities
@onready var _formatter:GUIDEInputFormatter = GUIDEInputFormatter.for_active_contexts()

## Action rows (HBoxContainer with timeline and label), keyed by action, so
## the timeline history stays with its action when mappings change.
var _action_rows:Dictionary = {}
## Formatted input names, keyed by input. Formatting is expensive and the
## names only change with mappings, connected controllers, locale or
## keyboard layout, so we cache them and clear the cache when one changes.
## Measured with 50 active key inputs (debug build), formatting every frame
## took ~600us per frame, with the cache it is ~110us.
var _input_text_cache:Dictionary = {}
## Keyboard layout the cached input names were formatted with. Key names
## depend on it, and there is no signal for layout changes.
var _cached_keyboard_layout:int = -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	GUIDE.input_mappings_changed.connect(_update_priorities)
	GUIDE.input_mappings_changed.connect(_clear_input_text_cache)
	# Controller names depend on which controllers are connected.
	Input.joy_connection_changed.connect(func(_device, _connected): _clear_input_text_cache())
	_update_priorities()

func _notification(what:int) -> void:
	# Input names are translated, so they change with the locale.
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_clear_input_text_cache()


func _clear_input_text_cache() -> void:
	_input_text_cache.clear()


func _process(delta) -> void:
	if not is_visible_in_tree():
		return

	var keyboard_layout:int = DisplayServer.keyboard_get_current_layout()
	if keyboard_layout != _cached_keyboard_layout:
		_cached_keyboard_layout = keyboard_layout
		_clear_input_text_cache()
		
	var now_usec:int = Time.get_ticks_usec()
	var seen:Dictionary = {}
	var index:int = 0
	for mapping in GUIDE._active_action_mappings:
		var action:GUIDEAction = mapping.action
		if seen.has(action):
			continue
		seen[action] = true

		var action_name:String = action.name
		if action_name == "":
			action_name = action._editor_name()
			
		var action_state:String = ""
		match(action._last_state):
			GUIDEAction.GUIDEActionState.COMPLETED:
				action_state = "Completed"
			GUIDEAction.GUIDEActionState.ONGOING:
				action_state = "Ongoing"
			GUIDEAction.GUIDEActionState.TRIGGERED:
				action_state = "Triggered"
				
		var action_value:String = ""
		match(action.action_value_type):
			GUIDEAction.GUIDEActionValueType.BOOL:
				action_value = str(action.value_bool)
			GUIDEAction.GUIDEActionValueType.AXIS_1D:
				action_value = str(action.value_axis_1d)
			GUIDEAction.GUIDEActionValueType.AXIS_2D:
				action_value = str(action.value_axis_2d)
			GUIDEAction.GUIDEActionValueType.AXIS_3D:
				action_value = str(action.value_axis_3d)

		var row:HBoxContainer = _get_action_row(action, index)
		var label:Label = row.get_child(1)
		label.text = "[%s] %s - %s" % [action_name, action_state, action_value]

		var timeline:Timeline = row.get_child(0)
		timeline.visible = show_timelines
		if show_timelines:
			var level:int = Timeline.LEVEL_IDLE
			match action._last_state:
				GUIDEAction.GUIDEActionState.TRIGGERED:
					level = Timeline.LEVEL_TRIGGERED
				GUIDEAction.GUIDEActionState.ONGOING:
					level = Timeline.LEVEL_ONGOING
			timeline.record(level, now_usec)

		index += 1

	# Clean out all rows we don't need anymore
	for action in _action_rows.keys():
		if not seen.has(action):
			var row:Node = _action_rows[action]
			_action_rows.erase(action)
			_actions.remove_child(row)
			row.queue_free()
	
	index = 0
	for input in GUIDE._active_inputs.values():
		var input_label:String
		if _input_text_cache.has(input):
			input_label = _input_text_cache[input]
		else:
			input_label = _formatter.input_as_text(input, false)
			_input_text_cache[input] = input_label
		var input_value:String = str(input._value)

		var label := _get_label(_inputs, index)
		label.text = "%s - %s" % [input_label, input_value]
		index += 1
		
	_cleanup(_inputs, index)


func _get_action_row(action:GUIDEAction, index:int) -> HBoxContainer:
	var row:HBoxContainer = _action_rows.get(action)
	if row == null:
		row = HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var timeline := Timeline.new()
		timeline.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(timeline)
		var label := Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(label)
		_actions.add_child(row)
		_action_rows[action] = row
	if row.get_index() != index:
		_actions.move_child(row, index)
	return row


func _get_label(container:Container, index:int) -> Label:
	var label:Label = null
	if container.get_child_count() > index:
		# reuse existing label
		label = container.get_child(index)
	else:
		# make a new one
		label = Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		container.add_child(label)
	return label
	
func _cleanup(container:Container, index:int) -> void:
	while container.get_child_count() > index:
		var to_free := container.get_child(index)
		container.remove_child(to_free)		
		to_free.queue_free()	

func _update_priorities() -> void:
	# since we don't update these per frame, we can just clear them out and 
	# rebuild them when mapping contexts change
	_cleanup(_priorities, 0)
	
	for mapping:GUIDEActionMapping in GUIDE._active_action_mappings:
		var action := mapping.action
		if GUIDE._actions_sharing_input.has(action):
			var label := Label.new()
			var names := ", ".join(GUIDE._actions_sharing_input[action].map(func(it): return it._editor_name()))
			label.text = "[%s] > [%s]" % [action._editor_name(), names]
			_priorities.add_child(label)
			
			
	if _priorities.get_child_count() == 0:
		var label := Label.new()
		label.text = "<no overlapping input>"
		_priorities.add_child(label)
