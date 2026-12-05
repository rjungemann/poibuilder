## PBGridPopup — the Grid Settings popover, opened from the toolbar's grid
## button. Instant-apply: every control emits grid_setting_changed as it
## changes (no Apply/Cancel), Reset restores the defaults, and the popover
## closes when the user clicks away or presses Esc.
##
## User feedback (v0.9.192+sketchy.3): these settings were a section of the
## in-viewport overlay, which stacked them with the creation hint and Edit
## Properties into one box under a single title. They have a surface of their
## own now; the overlay keeps what belongs to the selected mesh.
@tool
class_name PBGridPopup
extends PopupPanel

## A grid setting changed (key matches a PBGrid property, or "elevation" for
## the grid's origin.y).
signal grid_setting_changed(key: StringName, value: float)

## Reset restores all grid defaults.
signal grid_reset_pressed

## Element snapping (moved here from the toolbar's fourth row): vertex snap,
## soft selection and its radius.
signal vertex_snap_toggled(pressed: bool)
signal proportional_toggled(pressed: bool)
signal proportional_radius_changed(radius: float)

## The title row's float button: float the settings in the viewport, where
## they stay open while the user works (user feedback: Grid Settings used to
## float as a PoiBuilder panel; the popover closes on every click away).
signal float_requested

## Setting key -> its control (CheckBox or SpinBox).
var controls: Dictionary = {}
var _step_label: Label
## The controls (a VBoxContainer), lent to a floating panel by take_content.
var content: VBoxContainer
var _title_row: HBoxContainer
var _float_btn: Button

func _init() -> void:
	name = "GridPopup"
	_build()

func _build() -> void:
	var box := VBoxContainer.new()
	box.name = "Content"
	box.add_theme_constant_override("separation", 4)
	box.custom_minimum_size = Vector2(260, 0) * PBIcons.editor_scale()
	add_child(box)
	content = box

	_title_row = HBoxContainer.new()
	_title_row.name = "TitleRow"
	box.add_child(_title_row)
	var title := Label.new()
	title.name = "Title"
	title.text = "Grid Settings"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_row.add_child(title)
	_float_btn = Button.new()
	_float_btn.name = "FloatButton"
	_float_btn.flat = true
	_float_btn.focus_mode = Control.FOCUS_NONE
	_float_btn.tooltip_text = "Float in the viewport: stays open while you work"
	_float_btn.pressed.connect(func(): float_requested.emit())
	_title_row.add_child(_float_btn)

	# The toggles, in a row of their own: in the 2-column grid below their odd
	# count pushed every label/value pair one cell over.
	var toggles := HFlowContainer.new()
	toggles.name = "GridToggles"
	toggles.add_theme_constant_override("h_separation", 12)
	box.add_child(toggles)
	_add_check(toggles, &"enabled", "GridSnap", "Snap", "Element drags and shape creation quantize to the grid step (Y)")
	_add_check(toggles, &"draw_on_grid", "GridOnGrid", "Draw On Grid", "New shapes draw on the grid plane at its elevation (G)")
	_add_check(toggles, &"show_grid", "GridShow", "Show Grid", "Draw the PoiBuilder grid while editing")

	# Numeric rows: label, value.
	var rows := GridContainer.new()
	rows.name = "GridRows"
	rows.columns = 2
	rows.add_theme_constant_override("h_separation", 8)
	rows.add_theme_constant_override("v_separation", 2)
	box.add_child(rows)

	var unit_spin := _add_spin(rows, &"unit", "GridUnit", "Unit", 0.25, 64.0, 0.25, "m",
		"Major grid unit in meters (Shift+= / Shift+- doubles/halves)")
	unit_spin.value_changed.connect(func(v: float): grid_setting_changed.emit(&"unit", v))

	var subdiv_spin := _add_spin(rows, &"subdivisions", "GridSubdiv", "Subdivisions", 1, 128, 1, "",
		"Subdivisions per unit — snap step = unit / subdivisions (= / - keys)")
	subdiv_spin.value_changed.connect(func(v: float): grid_setting_changed.emit(&"subdivisions", v))

	# A Range snaps to min + k * step: with step 5 above a minimum of 1 the
	# default 15 showed as 16. Whole degrees, arrows still stepping by 5.
	var rot_spin := _add_spin(rows, &"rotate_step_deg", "GridRotStep", "Rotate step", 1.0, 90.0, 1.0, "°",
		"Rotation snap step in degrees")
	rot_spin.custom_arrow_step = 5.0
	rot_spin.value_changed.connect(func(v: float): grid_setting_changed.emit(&"rotate_step_deg", v))

	# Elevation. Its arrows step by one snap step (sync_grid sets them); the
	# Range itself steps finely, since it snaps to min + k * step: with the
	# step at the snap step (unit 3 -> 3) and min -1000, 0 showed as -1.
	var elev_spin := _add_spin(rows, &"elevation", "GridElevation", "Elevation", -1000.0, 1000.0, 0.001, "m",
		"Grid elevation (drawing plane height when elevating the grid — the arrows or [ / ] step it by one snap step, \\ resets)")
	elev_spin.value_changed.connect(func(v: float): grid_setting_changed.emit(&"elevation", v))

	# Element snapping
	var snap_title := Label.new()
	snap_title.text = "Element snapping"
	snap_title.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	box.add_child(HSeparator.new())
	box.add_child(snap_title)
	var snap_toggles := HFlowContainer.new()
	snap_toggles.name = "SnapToggles"
	snap_toggles.add_theme_constant_override("h_separation", 12)
	box.add_child(snap_toggles)
	var v_snap := CheckBox.new()
	v_snap.name = "VertexSnapToggle"
	v_snap.text = "Vertex Snap"
	v_snap.tooltip_text = "Snap dragged elements to the nearest mesh vertex (or hold V)"
	v_snap.focus_mode = Control.FOCUS_NONE
	v_snap.toggled.connect(func(on: bool): vertex_snap_toggled.emit(on))
	snap_toggles.add_child(v_snap)
	controls[&"vertex_snap"] = v_snap
	var soft := CheckBox.new()
	soft.name = "ProportionalToggle"
	soft.text = "Soft Selection"
	soft.tooltip_text = "Proportional editing: move nearby unselected vertices with a smooth falloff"
	soft.focus_mode = Control.FOCUS_NONE
	soft.toggled.connect(func(on: bool): proportional_toggled.emit(on))
	snap_toggles.add_child(soft)
	controls[&"proportional"] = soft
	var snap_rows := GridContainer.new()
	snap_rows.name = "SnapRows"
	snap_rows.columns = 2
	snap_rows.add_theme_constant_override("h_separation", 8)
	box.add_child(snap_rows)
	var radius := _add_spin(snap_rows, &"proportional_radius", "PropRadius", "Soft radius", 0.1, 50.0, 0.1, "m",
		"Proportional influence radius")
	radius.value = 2.0
	radius.value_changed.connect(func(v: float): proportional_radius_changed.emit(v))

	# Readout + reset row
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 6)
	box.add_child(footer)
	_step_label = Label.new()
	_step_label.name = "GridStepReadout"
	_step_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	footer.add_child(_step_label)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(space)
	var reset_btn := Button.new()
	reset_btn.name = "GridReset"
	reset_btn.text = "Reset"
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.tooltip_text = "Reset all grid settings to defaults (1m unit, 5 subdivisions, 0 elevation, snapping on)"
	reset_btn.pressed.connect(func(): grid_reset_pressed.emit())
	footer.add_child(reset_btn)

func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED or what == NOTIFICATION_ENTER_TREE:
		var theme := EditorInterface.get_editor_theme() if Engine.is_editor_hint() else null
		var icon: Texture2D = theme.get_icon("MakeFloating", "EditorIcons") if theme != null else null
		_float_btn.icon = icon
		_float_btn.text = "" if icon != null else "Float"

## Hands the controls over to a floating panel (their signals keep coming
## from this popover); the title row stays behind, the panel has its own.
func take_content() -> VBoxContainer:
	_title_row.visible = false
	if content.get_parent() == self:
		remove_child(content)
	return content

## Takes the controls back from the floating panel.
func restore_content() -> void:
	if content.get_parent() != null:
		content.get_parent().remove_child(content)
	_title_row.visible = true
	add_child(content)

func is_content_lent() -> bool:
	return content.get_parent() != self

func _add_check(parent: Control, key: StringName, node_name: String, text: String, tip: String) -> CheckBox:
	var check := CheckBox.new()
	check.name = node_name
	check.text = text
	check.tooltip_text = tip
	check.focus_mode = Control.FOCUS_NONE
	check.toggled.connect(func(on: bool): grid_setting_changed.emit(key, 1.0 if on else 0.0))
	parent.add_child(check)
	controls[key] = check
	return check

func _add_spin(rows: GridContainer, key: StringName, node_name: String, caption: String,
		min_v: float, max_v: float, step: float, suffix: String, tip: String) -> SpinBox:
	var label := Label.new()
	label.text = caption
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.7))
	rows.add_child(label)
	var spin := SpinBox.new()
	spin.name = node_name
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step
	spin.suffix = suffix
	spin.tooltip_text = tip
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_child(spin)
	controls[key] = spin
	return spin

## Mirrors PBGrid into the controls WITHOUT re-emitting grid_setting_changed.
func sync_grid(g: PBGrid) -> void:
	if g == null:
		return
	controls[&"enabled"].set_pressed_no_signal(g.enabled)
	controls[&"draw_on_grid"].set_pressed_no_signal(g.draw_on_grid)
	controls[&"show_grid"].set_pressed_no_signal(g.show_grid)
	controls[&"unit"].set_value_no_signal(g.unit)
	controls[&"subdivisions"].set_value_no_signal(float(g.subdivisions))
	controls[&"rotate_step_deg"].set_value_no_signal(g.rotate_step_deg)
	var elev_spin: SpinBox = controls[&"elevation"]
	elev_spin.custom_arrow_step = g.step()
	elev_spin.set_value_no_signal(g.origin.y)
	_step_label.text = "step %sm" % str(snappedf(g.step(), 0.0001))

## Mirrors vertex snapping and soft selection WITHOUT emitting.
func sync_snapping(v_snap: bool, prop: bool, radius: float) -> void:
	controls[&"vertex_snap"].set_pressed_no_signal(v_snap)
	controls[&"proportional"].set_pressed_no_signal(prop)
	controls[&"proportional_radius"].set_value_no_signal(radius)
