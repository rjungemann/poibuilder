## PBDisplayPopup — the Display Settings popover: the grid, wireframe,
## selection and hover opacities and the Time of Day presets. Instant-apply,
## closes when the user clicks away or presses Esc.
##
## Like PBGridPopup, this was a section of the in-viewport overlay until
## v0.9.192+sketchy.3, where it stacked with whatever else the overlay showed.
@tool
class_name PBDisplayPopup
extends PopupPanel

signal display_setting_changed(setting_name: StringName, value: float)
signal display_reset_pressed
signal env_preset_requested(preset_name: String)

## Setting name -> its SpinBox.
var controls: Dictionary = {}
## Preset name -> its button.
var env_buttons: Dictionary = {}

func _init() -> void:
	name = "DisplayPopup"
	_build()

func _build() -> void:
	var box := VBoxContainer.new()
	box.name = "Content"
	box.add_theme_constant_override("separation", 4)
	box.custom_minimum_size = Vector2(260, 0) * PBIcons.editor_scale()
	add_child(box)

	var title := Label.new()
	title.name = "Title"
	title.text = "Display Settings"
	box.add_child(title)

	var rows := GridContainer.new()
	rows.name = "DisplayRows"
	rows.columns = 2
	rows.add_theme_constant_override("h_separation", 8)
	rows.add_theme_constant_override("v_separation", 2)
	box.add_child(rows)
	_add_spin(rows, &"grid_opacity", "GridOpacity", "Grid Opacity", 1.0, 0.7, "Master opacity for PoiBuilder 3D grid (default 0.7)")
	_add_spin(rows, &"wireframe_opacity", "WireframeOpacity", "Wireframe", 1.0, 0.7, "Base mesh wireframe opacity")
	_add_spin(rows, &"selection_opacity", "SelectionOpacity", "Selection", 2.0, 0.25, "Selection highlight opacity multiplier")
	_add_spin(rows, &"hover_opacity", "HoverOpacity", "Hover", 2.0, 0.25, "Cursor hover highlight opacity multiplier")

	box.add_child(HSeparator.new())
	var env_title := Label.new()
	env_title.text = "Time of Day"
	env_title.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	box.add_child(env_title)
	var tod_row := HBoxContainer.new()
	tod_row.name = "TimeOfDayRow"
	tod_row.add_theme_constant_override("separation", 4)
	box.add_child(tod_row)
	for p_name in PBEnvironment.get_preset_names():
		var p: Dictionary = PBEnvironment.get_preset(p_name)
		var btn := Button.new()
		btn.name = "BtnEnv_" + p_name.capitalize()
		btn.text = p.get("label", p_name.capitalize())
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_NONE
		btn.tooltip_text = "Apply %s environment preset" % p.get("name", p_name)
		btn.pressed.connect(func(): env_preset_requested.emit(p_name))
		tod_row.add_child(btn)
		env_buttons[p_name] = btn

	var footer := HBoxContainer.new()
	box.add_child(footer)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(space)
	var reset_btn := Button.new()
	reset_btn.name = "DisplayReset"
	reset_btn.text = "Reset"
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.tooltip_text = "Reset display settings to defaults"
	reset_btn.pressed.connect(func(): display_reset_pressed.emit())
	footer.add_child(reset_btn)

func _add_spin(rows: GridContainer, key: StringName, node_name: String, caption: String,
		max_v: float, value: float, tip: String) -> void:
	var label := Label.new()
	label.text = caption
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	rows.add_child(label)
	var spin := SpinBox.new()
	spin.name = node_name
	spin.min_value = 0.0
	spin.max_value = max_v
	spin.step = 0.05
	spin.value = value
	spin.tooltip_text = tip
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.value_changed.connect(func(v: float): display_setting_changed.emit(key, v))
	rows.add_child(spin)
	controls[key] = spin

func sync_display_settings(grid_op: float, wire_op: float, sel_op: float, hov_op: float) -> void:
	controls[&"grid_opacity"].set_value_no_signal(grid_op)
	controls[&"wireframe_opacity"].set_value_no_signal(wire_op)
	controls[&"selection_opacity"].set_value_no_signal(sel_op)
	controls[&"hover_opacity"].set_value_no_signal(hov_op)

func set_active_env_preset(preset_name: String) -> void:
	for p_name in env_buttons:
		var btn: Button = env_buttons[p_name]
		if p_name == preset_name.to_lower():
			btn.add_theme_color_override("font_color", Color(0.2, 0.9, 1.0))
		else:
			btn.remove_theme_color_override("font_color")
