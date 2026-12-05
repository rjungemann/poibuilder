## The overlay split (v0.9.192+sketchy.3): Grid Settings and Display Settings
## are popovers on the toolbar, and the creation hint is the viewport banner.
##
## User feedback: "the modal combines instead of showing more than one split
## modal" — with a shape armed, a mesh selected and Grid Settings open, the
## overlay stacked the creation hint, Edit Properties and the grid settings
## into one box under one title.
extends GutTest

# ==============================================================================
# Grid Settings popover
# ==============================================================================

func _make_grid_popup() -> PBGridPopup:
	var popup := PBGridPopup.new()
	add_child_autofree(popup)
	return popup

func test_rows_pair_each_label_with_its_value():
	var popup := _make_grid_popup()
	var rows: GridContainer = popup.find_child("GridRows", true, false)
	assert_not_null(rows, "the label/value grid")
	assert_eq(rows.get_child_count() % 2, 0, "every row is label + value")
	var labels: Array = []
	for i in range(0, rows.get_child_count(), 2):
		assert_true(rows.get_child(i) is Label, "column 1 holds a label: %s" % rows.get_child(i))
		assert_true(rows.get_child(i + 1) is SpinBox, "column 2 holds its spin box: %s" % rows.get_child(i + 1))
		labels.append((rows.get_child(i) as Label).text)
	assert_eq(labels, ["Unit", "Subdivisions", "Rotate step", "Elevation"])
	for key in [&"enabled", &"draw_on_grid", &"show_grid"]:
		assert_false(rows.is_ancestor_of(popup.controls[key]),
			"the %s toggle sits outside the label/value grid (its odd count shifted the pairs)" % key)

func test_no_second_pair_of_elevation_arrows():
	var popup := _make_grid_popup()
	for b in popup.find_children("*", "Button", true, false):
		assert_false((b as Button).text in ["▼", "▲"], "no raise/lower buttons beside the spin box's own arrows")

## A Range snaps to min + k * step: Rotate step (min 1, step 5) showed 15 as 16.
func test_rotate_step_shows_the_grid_value():
	var popup := _make_grid_popup()
	var g := PBGrid.new()
	g.rotate_step_deg = 15.0
	popup.sync_grid(g)
	assert_eq(popup.controls[&"rotate_step_deg"].value, 15.0, "15 degrees shows as 15")
	assert_eq(popup.controls[&"rotate_step_deg"].custom_arrow_step, 5.0, "the arrows still step by 5")

## v0.9.192+sketchy.10: the same Range snapping put Elevation off the grid:
## step 3 (unit 3, 1 subdivision) above a minimum of -1000 showed 0 as -1.
func test_elevation_shows_the_grid_value():
	var popup := _make_grid_popup()
	var g := PBGrid.new()
	g.unit = 3.0
	g.subdivisions = 1
	popup.sync_grid(g)
	var spin: SpinBox = popup.controls[&"elevation"]
	assert_eq(spin.value, 0.0, "elevation 0 shows as 0")
	assert_eq(spin.custom_arrow_step, 3.0, "the arrows step by one snap step")
	spin.value = 0.0
	assert_eq(spin.value, 0.0, "typing 0 keeps 0")

func test_sync_is_silent_and_edits_emit_their_key():
	var popup := _make_grid_popup()
	var got: Array = []
	popup.grid_setting_changed.connect(func(key: StringName, value: float): got.append([key, value]))
	var g := PBGrid.new()
	g.subdivisions = 4
	g.enabled = false
	popup.sync_grid(g)
	assert_eq(got, [], "syncing from PBGrid does not echo back")
	assert_false(popup.controls[&"enabled"].button_pressed, "Snap mirrors the grid")
	assert_eq(popup.controls[&"subdivisions"].value, 4.0)
	popup.controls[&"enabled"].button_pressed = true
	popup.controls[&"unit"].value = 2.0
	assert_eq(got, [[&"enabled", 1.0], [&"unit", 2.0]], "each edit applies at once, keyed by setting")

# ==============================================================================
# Display Settings popover
# ==============================================================================

func test_display_popup_syncs_and_emits():
	var popup := PBDisplayPopup.new()
	add_child_autofree(popup)
	var got: Array = []
	popup.display_setting_changed.connect(func(key: StringName, value: float): got.append([key, value]))
	popup.sync_display_settings(0.5, 0.6, 0.3, 0.2)
	assert_eq(got, [], "syncing does not echo back")
	assert_almost_eq(popup.controls[&"wireframe_opacity"].value, 0.6, 0.001)
	popup.controls[&"hover_opacity"].value = 0.4
	assert_eq(got, [[&"hover_opacity", 0.4]])
	var presets: Array = []
	popup.env_preset_requested.connect(func(p: String): presets.append(p))
	popup.env_buttons["dusk"].pressed.emit()
	assert_eq(presets, ["dusk"], "Time of Day buttons request their preset")

# ==============================================================================
# Toolbar hosting
# ==============================================================================

func test_toolbar_hosts_the_popovers_and_releases_the_button_when_one_closes():
	var tb := PBToolbar.new()
	add_child_autofree(tb)
	assert_true(tb.grid_popup is PBGridPopup and tb.grid_popup.get_parent() == tb, "Grid Settings popover")
	assert_true(tb.display_popup is PBDisplayPopup and tb.display_popup.get_parent() == tb, "Display Settings popover")
	var states: Array = []
	tb.grid_panel_toggled.connect(func(open: bool): states.append(open))
	tb._btn_grid_panel.set_pressed_no_signal(true)
	tb.grid_popup.popup_hide.emit()
	assert_false(tb._btn_grid_panel.button_pressed, "a click away or Esc releases the button")
	assert_eq(states, [false], "and reports the popover closed")
	tb._btn_grid_panel.button_pressed = true
	assert_false(tb._btn_grid_panel.button_pressed, "the click that closed it by clicking away does not reopen it")

# ==============================================================================
# Viewport banner
# ==============================================================================

func test_banner_shows_hints_on_a_pill_and_hides_when_empty():
	var host := Control.new()
	host.size = Vector2(1200, 800)
	add_child_autofree(host)
	var banner := PBModeBanner.new()
	host.add_child(banner)
	banner.set_hint("Cube — drag a base on any surface\n2.0 x 1.0 x 3.0 m")
	assert_true(banner.visible, "a hint shows")
	assert_true(banner.has_theme_stylebox_override("normal"), "on a pill, readable over any scene")
	banner.set_hint("")
	assert_false(banner.visible, "no hint, no banner")
