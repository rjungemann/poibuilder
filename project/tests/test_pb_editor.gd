## Tests for Phase 4/6: Editor Integration
##
## Tests PBEditor state management and PBToolbar, plus the PBElementEditor
## editing gate. Rendering/input itself is delegated to the native Godot
## editor via subgizmos — see test_pb_element_editor.gd for the full
## subgizmo behavior tests.
extends GutTest

# ==============================================================================
# PBEditor Tests
# ==============================================================================

func test_editor_default_mode():
	var ed := PBEditor.new()
	assert_eq(ed.select_mode, PBEditor.SelectMode.OBJECT, "Default mode should be OBJECT")
	assert_null(ed.active_mesh, "Default active_mesh should be null")
	assert_false(ed.is_editing(), "Should not be editing with no mesh")

func test_editor_mode_change_signal():
	var ed := PBEditor.new()
	var received_modes: Array = []
	ed.select_mode_changed.connect(func(mode): received_modes.append(mode))

	ed.select_mode = PBEditor.SelectMode.VERTEX
	assert_eq(received_modes.size(), 1, "Should receive one signal")
	assert_eq(received_modes[0], PBEditor.SelectMode.VERTEX)

	# Setting same mode should not emit
	ed.select_mode = PBEditor.SelectMode.VERTEX
	assert_eq(received_modes.size(), 1, "Same mode should not re-emit")

	ed.select_mode = PBEditor.SelectMode.EDGE
	assert_eq(received_modes.size(), 2)
	assert_eq(received_modes[1], PBEditor.SelectMode.EDGE)

func test_editor_active_mesh_enters_face_mode():
	var ed := PBEditor.new()
	var mesh := PBMesh.new()
	add_child_autofree(mesh)
	mesh.name = "TestMesh"

	ed.active_mesh = mesh
	assert_eq(ed.select_mode, PBEditor.SelectMode.FACE,
		"Selecting a PBMesh should enter FACE mode by default")
	assert_true(ed.is_editing(), "Should be editing")

func test_editor_active_mesh_null_reverts_to_object():
	var ed := PBEditor.new()
	var mesh := PBMesh.new()
	add_child_autofree(mesh)

	ed.active_mesh = mesh
	assert_eq(ed.select_mode, PBEditor.SelectMode.FACE)

	ed.active_mesh = null
	assert_eq(ed.select_mode, PBEditor.SelectMode.FACE,
		"Clearing active_mesh must REMEMBER the element mode (mode persistence)")
	assert_false(ed.is_editing())

	ed.select_mode = PBEditor.SelectMode.EDGE
	ed.active_mesh = null
	assert_eq(ed.select_mode, PBEditor.SelectMode.EDGE,
		"Mode stays as the user left it when deselecting")

func test_editor_mode_persists_across_deselect_and_reselect():
	var ed := PBEditor.new()
	var mesh := PBMesh.new()
	add_child_autofree(mesh)

	ed.active_mesh = mesh
	ed.select_mode = PBEditor.SelectMode.EDGE

	# Click off the object, then click back → still EDGE
	ed.active_mesh = null
	ed.active_mesh = mesh
	assert_eq(ed.select_mode, PBEditor.SelectMode.EDGE,
		"Re-entering a PBMesh must restore the last element mode")

	# Switch to another node (active_mesh = null) then a NEW mesh → still EDGE
	var mesh2 := PBMesh.new()
	add_child_autofree(mesh2)
	ed.active_mesh = null
	ed.active_mesh = mesh2
	assert_eq(ed.select_mode, PBEditor.SelectMode.EDGE)

	# FACE remembered too
	ed.select_mode = PBEditor.SelectMode.FACE
	ed.active_mesh = null
	ed.active_mesh = mesh
	assert_eq(ed.select_mode, PBEditor.SelectMode.FACE)

func test_editor_first_entry_defaults_to_face():
	var ed := PBEditor.new()
	var mesh := PBMesh.new()
	add_child_autofree(mesh)

	assert_eq(ed.select_mode, PBEditor.SelectMode.OBJECT,
		"A fresh editor starts in OBJECT (no mesh context)")
	ed.active_mesh = mesh
	assert_eq(ed.select_mode, PBEditor.SelectMode.FACE,
		"First entry defaults to FACE (ProBuilder behavior)")

func test_editor_active_mesh_preserves_mode():
	var ed := PBEditor.new()
	var mesh := PBMesh.new()
	add_child_autofree(mesh)

	ed.active_mesh = mesh
	ed.select_mode = PBEditor.SelectMode.EDGE

	# Selecting same mesh should not reset mode
	var mesh2 := PBMesh.new()
	add_child_autofree(mesh2)
	ed.active_mesh = mesh2
	assert_eq(ed.select_mode, PBEditor.SelectMode.EDGE,
		"Switching mesh should preserve current element mode")

func test_editor_active_mesh_signal():
	var ed := PBEditor.new()
	var received: Array = []
	ed.active_mesh_changed.connect(func(m): received.append(m))

	var mesh := PBMesh.new()
	add_child_autofree(mesh)
	ed.active_mesh = mesh
	assert_eq(received.size(), 1)
	assert_eq(received[0], mesh)

	ed.active_mesh = null
	assert_eq(received.size(), 2)
	assert_null(received[1])

func test_editor_mode_name():
	assert_eq(PBEditor.mode_name(PBEditor.SelectMode.OBJECT), "Object")
	assert_eq(PBEditor.mode_name(PBEditor.SelectMode.VERTEX), "Vertex")
	assert_eq(PBEditor.mode_name(PBEditor.SelectMode.EDGE), "Edge")
	assert_eq(PBEditor.mode_name(PBEditor.SelectMode.FACE), "Face")

func test_editor_orientation_space_cycles():
	var ed := PBEditor.new()
	assert_eq(ed.orientation_space, PBEditor.OrientationSpace.ELEMENT, "Default space is ELEMENT")

	ed.cycle_orientation_space()
	assert_eq(ed.orientation_space, PBEditor.OrientationSpace.OBJECT)
	ed.cycle_orientation_space()
	assert_eq(ed.orientation_space, PBEditor.OrientationSpace.WORLD)
	ed.cycle_orientation_space()
	assert_eq(ed.orientation_space, PBEditor.OrientationSpace.ELEMENT)

	var received: Array = []
	ed.orientation_space_changed.connect(func(s): received.append(s))
	ed.cycle_orientation_space()
	assert_eq(received.size(), 1)
	assert_eq(received[0], PBEditor.OrientationSpace.OBJECT)

func test_editor_tool_mode_default_and_signal():
	var ed := PBEditor.new()
	assert_eq(ed.tool_mode, PBEditor.ToolMode.MOVE, "Default tool is MOVE")

	var received: Array = []
	ed.tool_mode_changed.connect(func(t): received.append(t))

	ed.tool_mode = PBEditor.ToolMode.ROTATE
	assert_eq(received.size(), 1)
	assert_eq(received[0], PBEditor.ToolMode.ROTATE)

	# Same tool does not re-emit
	ed.tool_mode = PBEditor.ToolMode.ROTATE
	assert_eq(received.size(), 1)

func test_editor_tool_mode_is_independent_of_object_selection():
	var ed := PBEditor.new()
	var mesh := PBMesh.new()
	add_child_autofree(mesh)

	ed.active_mesh = mesh
	ed.tool_mode = PBEditor.ToolMode.SCALE
	ed.active_mesh = null
	assert_eq(ed.tool_mode, PBEditor.ToolMode.SCALE,
		"The plugin's transform tool persists across selection changes")

func test_editor_tool_mode_names():
	assert_eq(PBEditor.tool_name(PBEditor.ToolMode.MOVE), "Move")
	assert_eq(PBEditor.tool_name(PBEditor.ToolMode.ROTATE), "Rotate")
	assert_eq(PBEditor.tool_name(PBEditor.ToolMode.SCALE), "Scale")

func test_editor_hover_id_setter_emits_on_change_only():
	var ed := PBEditor.new()
	assert_eq(ed.hover_id, -1, "Default hover is -1 (nothing hovered)")

	var received: Array = []
	ed.hover_changed.connect(func(id): received.append(id))

	ed.hover_id = 4
	assert_eq(received.size(), 1)
	assert_eq(received[0], 4)
	assert_eq(ed.hover_id, 4)

	ed.hover_id = 4
	assert_eq(received.size(), 1, "Same hover id must not re-emit")

	ed.hover_id = -1
	assert_eq(received.size(), 2)
	assert_eq(received[1], -1)

# ==============================================================================
# PBToolbar Tests
# ==============================================================================

## v0.9.192+sketchy.4: one row (four rows, 62 controls before), led by the
## PoiBuilder menu; Move/Rotate/Scale are the engine's own buttons.
func test_toolbar_is_one_row_led_by_the_menu():
	var tb := PBToolbar.new()
	add_child_autofree(tb)
	assert_true(tb._row is HFlowContainer, "one row, wrapping only when the viewport is narrow")
	for gone in ["_row2", "_row3", "_row4", "_btn_split_rows", "_btn_move", "_btn_rotate", "_btn_scale",
			"_btn_export_more", "_btn_docs", "_btn_env", "_btn_settings", "_btn_overlay", "_btn_ngon", "_logo"]:
		assert_false(gone in tb, "%s is gone" % gone)
	assert_eq(tb._row.get_child(0), tb._btn_menu, "the row starts with the PoiBuilder menu")
	assert_true(tb._btn_menu is MenuButton)
	assert_true(tb._btn_menu.tooltip_text.begins_with("PoiBuilder v"), "its tooltip names the version")
	var m: PopupMenu = tb._btn_menu.get_popup()
	assert_true(m.is_item_separator(0) and m.get_item_text(0).begins_with("PoiBuilder v"), "and so does its first line")
	for op in ["bevel_edges", "bridge_edges", "connect_edges", "collapse_elements", "fill_hole"]:
		assert_not_null(tb._op_buttons.get(op), "%s keeps its button" % op)
	assert_lte(tb.get_item_count(), 19, "at most 19 controls show: %d" % tb.get_item_count())

func test_toolbar_menu_items_emit_their_actions():
	var tb := PBToolbar.new()
	add_child_autofree(tb)
	var got: Array = []
	tb.materials_dock_requested.connect(func(): got.append("dock"))
	tb.uv_editor_requested.connect(func(): got.append("uv"))
	tb.overlay_toggled.connect(func(on: bool): got.append("overlay %s" % on))
	tb.reset_panel_requested.connect(func(): got.append("reset"))
	tb.export_requested.connect(func(): got.append("export"))
	tb.docs_requested.connect(func(): got.append("docs"))
	tb.env_preset_requested.connect(func(p: String): got.append("env " + p))
	var m: PopupMenu = tb._btn_menu.get_popup()
	for id in [PBToolbar.MenuId.DOCK, PBToolbar.MenuId.UV, PBToolbar.MenuId.OVERLAY, PBToolbar.MenuId.OVERLAY,
			PBToolbar.MenuId.RESET_PANEL, PBToolbar.MenuId.EXPORT, PBToolbar.MenuId.DOCS]:
		m.id_pressed.emit(id)
	tb.env_menu().id_pressed.emit(PBEnvironment.get_preset_names().find("dusk"))
	assert_eq(got, ["dock", "uv", "overlay true", "overlay false", "reset", "export", "docs", "env dusk"])
	var env := tb.env_menu()
	var dusk := env.get_item_index(PBEnvironment.get_preset_names().find("dusk"))
	# sketchy.11: the plugin checks it once the preset applies (set_env_preset);
	# the click alone marked presets that never applied.
	assert_false(env.is_item_checked(dusk), "not checked by the click alone")
	tb.set_env_preset("dusk")
	assert_true(env.is_item_checked(dusk), "the applied preset is checked")
	tb.set_overlay_pinned(true)
	assert_true(m.is_item_checked(m.get_item_index(PBToolbar.MenuId.OVERLAY)), "the menu reflects the overlay pin")

## Each mode shows its own operations (MODE_OPS); more than eight overflow
## into the ⋮ menu.
func test_toolbar_operations_follow_the_mode():
	var tb := PBToolbar.new()
	var ed := PBEditor.new()
	add_child_autofree(tb)
	tb.editor = ed
	var shown := func() -> Array:
		var out: Array = []
		for c in tb._op_box.get_children():
			if (c as Control).visible:
				out.append(String(c.name))
		return out
	assert_eq(shown.call(), ["OpMerge Objs", "OpMirror", "OpCenter Pivot", "OpFreeze Xform", "OpAuto Smooth",
		"CsgMenu", "OpPoibuilderize", "ShadingMenu"], "Object mode")
	# The row follows the mode while a PBMesh is being edited (sketchy.8;
	# with none active it stays on Object mode's, test_pb_toolbar_mode_ops).
	var mesh := PBMesh.new()
	mesh.pb_mesh_data = PBMeshData.create_cube(1.0)
	add_child_autofree(mesh)
	ed.active_mesh = mesh
	ed.select_mode = PBEditor.SelectMode.VERTEX
	assert_eq(shown.call(), ["OpWeld", "OpMerge by Distance", "OpConnect", "OpCollapse", "OpFill Hole", "OpKnife"],
		"Vertex mode (Merge by Distance beside Weld, sketchy.16)")
	ed.select_mode = PBEditor.SelectMode.EDGE
	assert_eq(shown.call(), ["OpExtrude", "OpBevel", "OpBridge", "OpLoop Cut", "OpConnect", "OpCollapse",
		"OpFill Hole", "OpKnife"], "Edge mode: eight, no overflow")
	ed.select_mode = PBEditor.SelectMode.FACE
	assert_eq(shown.call(), ["OpExtrude", "OpInset", "OpBevel", "OpMerge", "OpSubdiv", "OpDetach", "OpDel",
		"MoreOps"], "Face mode: seven and the ⋮ menu")
	assert_eq(tb._overflow_ops, ["connect_edges", "collapse_elements", "fill_hole", "knife_tool"])
	ed.select_mode = PBEditor.SelectMode.TEXTURE
	assert_eq(shown.call(), ["UvEditorButton"], "Texture mode: the UV editor")

func test_toolbar_menus_mirror_the_buttons_enabled_state():
	var tb := PBToolbar.new()
	var ed := PBEditor.new()
	add_child_autofree(tb)
	tb.editor = ed
	var mesh := PBMesh.new()
	mesh.pb_mesh_data = PBMeshData.create_cube(1.0)
	add_child_autofree(mesh)
	ed.active_mesh = mesh
	ed.select_mode = PBEditor.SelectMode.FACE
	var got: Array = []
	tb.operation_requested.connect(func(op: String): got.append(op))
	var more: PopupMenu = tb._btn_more.get_popup()
	more.about_to_popup.emit()
	assert_eq(more.item_count, 4, "the ⋮ menu lists the mode's overflow")
	for i in more.item_count:
		assert_eq(more.is_item_disabled(i), tb._op_buttons[tb._overflow_ops[i]].disabled, "item %d mirrors its button" % i)
	more.id_pressed.emit(3)
	var select: PopupMenu = tb._btn_select.get_popup()
	select.about_to_popup.emit()
	var all_idx := select.get_item_index(0)
	assert_eq(select.is_item_disabled(all_idx), tb._op_buttons["select_all"].disabled, "Select All mirrors its button")
	select.id_pressed.emit(0)
	tb._btn_csg.get_popup().id_pressed.emit(1)
	assert_eq(got, ["knife_tool", "select_all", "csg_subtract"], "menu items request their ops")

func test_toolbar_shading_menu_mirrors_and_toggles():
	var tb := PBToolbar.new()
	add_child_autofree(tb)
	var shading: PopupMenu = tb._btn_shading.get_popup()
	tb.sync_object_state(1, -1, true)
	assert_false(tb._btn_shading.disabled)
	assert_true(shading.is_item_checked(shading.get_item_index(0)), "all lit: Lit checked")
	assert_false(shading.is_item_checked(shading.get_item_index(1)), "mixed shadows: unchecked")
	var got: Array = []
	tb.object_shadow_toggled.connect(func(on: bool): got.append(on))
	shading.id_pressed.emit(1)
	assert_eq(got, [true], "checking Cast Shadows synchronizes the selection")
	tb.sync_object_state(0, 0, false)
	assert_true(tb._btn_shading.disabled, "nothing selected: disabled")

func test_toolbar_snapping_lives_in_grid_settings():
	var tb := PBToolbar.new()
	add_child_autofree(tb)
	var got: Array = []
	tb.vertex_snap_toggled.connect(func(on: bool): got.append(["vsnap", on]))
	tb.proportional_radius_changed.connect(func(r: float): got.append(["radius", r]))
	tb.sync_snapping(true, false, 3.0)
	assert_true(tb.grid_popup.controls[&"vertex_snap"].button_pressed, "sync reaches Grid Settings")
	assert_eq(got, [], "without emitting")
	tb.grid_popup.controls[&"vertex_snap"].button_pressed = false
	tb.grid_popup.controls[&"proportional_radius"].value = 4.0
	assert_eq(got, [["vsnap", false], ["radius", 4.0]], "Grid Settings edits reach the toolbar's signals")

func test_toolbar_icons_present():
	var tb := PBToolbar.new()
	add_child_autofree(tb)

	# Icons come from imported SVGs; after an editor import run they must be
	# loaded (text fallbacks only exist for fresh checkouts).
	for btn in [tb._btn_menu, tb._btn_object, tb._btn_vertex, tb._btn_edge, tb._btn_face, tb._btn_space, tb._btn_select]:
		assert_true(btn is Button, "Toolbar buttons must exist")
		if tb._btn_menu.icon != null:
			assert_ne(btn.icon, null, "Toolbar buttons use SVG icons when icons are imported")

func test_toolbar_editor_binding_modes():
	var tb := PBToolbar.new()
	var ed := PBEditor.new()
	add_child_autofree(tb)

	tb.editor = ed

	# Default is OBJECT mode — the Object button is pressed
	assert_true(tb._btn_object.button_pressed, "Object button pressed in default OBJECT mode")
	assert_false(tb._btn_vertex.button_pressed)
	assert_false(tb._btn_edge.button_pressed)
	assert_false(tb._btn_face.button_pressed)

	# Change mode → buttons should update
	ed.select_mode = PBEditor.SelectMode.VERTEX
	assert_true(tb._btn_vertex.button_pressed, "Vertex button should be pressed in VERTEX mode")
	assert_false(tb._btn_edge.button_pressed)
	assert_false(tb._btn_face.button_pressed)

	ed.select_mode = PBEditor.SelectMode.EDGE
	assert_false(tb._btn_vertex.button_pressed)
	assert_true(tb._btn_edge.button_pressed, "Edge button should be pressed in EDGE mode")
	assert_false(tb._btn_face.button_pressed)

	ed.select_mode = PBEditor.SelectMode.FACE
	assert_false(tb._btn_vertex.button_pressed)
	assert_false(tb._btn_edge.button_pressed)
	assert_true(tb._btn_face.button_pressed, "Face button should be pressed in FACE mode")

func test_toolbar_space_button_names_the_space_in_its_tooltip():
	var tb := PBToolbar.new()
	var ed := PBEditor.new()
	add_child_autofree(tb)
	tb.editor = ed
	assert_true(tb._btn_space.tooltip_text.contains("Element"), "default space")
	ed.orientation_space = PBEditor.OrientationSpace.WORLD
	assert_true(tb._btn_space.tooltip_text.contains("World"), "Space button names the current space")

func test_toolbar_set_editing_active_disables_not_hides():
	var tb := PBToolbar.new()
	add_child_autofree(tb)

	tb.set_editing_active(false)
	assert_true(tb.visible, "The toolbar row is persistent — never hidden")
	for btn in [tb._btn_space, tb._btn_object, tb._btn_vertex, tb._btn_edge, tb._btn_face]:
		assert_true(btn.disabled, "Buttons must be disabled outside editing context")

	tb.set_editing_active(true)
	for btn in [tb._btn_space, tb._btn_object, tb._btn_vertex, tb._btn_edge, tb._btn_face]:
		assert_false(btn.disabled, "Buttons must be enabled while editing")

func test_editor_object_mode_persists_across_mesh_switch():
	# #9: OBJECT is its own mode. Switching between meshes keeps it (the
	# plugin auto-picks an element under the click instead of bouncing the
	# user back into an element mode).
	var ed := PBEditor.new()
	var mesh := PBMesh.new()
	add_child_autofree(mesh)
	var mesh2 := PBMesh.new()
	add_child_autofree(mesh2)

	ed.active_mesh = mesh           # first entry → element mode
	assert_eq(ed.select_mode, PBEditor.SelectMode.FACE)
	ed.select_mode = PBEditor.SelectMode.OBJECT
	ed.active_mesh = mesh2
	assert_eq(ed.select_mode, PBEditor.SelectMode.OBJECT,
		"Explicit object mode survives switching to another mesh")

func test_editor_explicit_object_mode_survives_deselect_and_reselect():
	# #3: clicking OFF an object in object mode and clicking back must stay
	# in object mode.
	var ed := PBEditor.new()
	var mesh := PBMesh.new()
	add_child_autofree(mesh)

	ed.active_mesh = mesh
	ed.select_mode = PBEditor.SelectMode.OBJECT   # explicit (toolbar button)
	ed.active_mesh = null
	ed.active_mesh = mesh
	assert_eq(ed.select_mode, PBEditor.SelectMode.OBJECT,
		"An explicit object mode survives deselect + reselect")

	# ...but an explicit element mode still comes back after object mode is
	# re-entered and the user switches back to it.
	ed.select_mode = PBEditor.SelectMode.EDGE
	ed.active_mesh = null
	ed.active_mesh = mesh
	assert_eq(ed.select_mode, PBEditor.SelectMode.EDGE,
		"The remembered element mode resumes when it was the last explicit choice")

func test_editor_restore_element_mode():
	var ed := PBEditor.new()
	ed.select_mode = PBEditor.SelectMode.EDGE
	ed.select_mode = PBEditor.SelectMode.OBJECT
	ed.restore_element_mode()
	assert_eq(ed.select_mode, PBEditor.SelectMode.EDGE,
		"restore_element_mode leaves OBJECT into the remembered element mode")
	ed.restore_element_mode()
	assert_eq(ed.select_mode, PBEditor.SelectMode.EDGE,
		"Calling it in an element mode is a no-op")

func test_toolbar_mode_button_signal():
	var tb := PBToolbar.new()
	var ed := PBEditor.new()
	add_child_autofree(tb)
	tb.editor = ed

	var received: Array = []
	tb.mode_button_pressed.connect(func(m): received.append(m))

	# Simulate pressing vertex button
	tb._btn_vertex.emit_signal("pressed")
	assert_eq(received.size(), 1)
	assert_eq(received[0], PBEditor.SelectMode.VERTEX)
	assert_eq(ed.select_mode, PBEditor.SelectMode.VERTEX,
		"Editor mode should update when button pressed")

func test_toolbar_space_button_cycles():
	var tb := PBToolbar.new()
	var ed := PBEditor.new()
	add_child_autofree(tb)
	tb.editor = ed

	tb._btn_space.emit_signal("pressed")
	assert_eq(ed.orientation_space, PBEditor.OrientationSpace.OBJECT,
		"Space button should cycle the orientation space")

# ==============================================================================
# PBGizmoPlugin Editing Gate Tests
# ==============================================================================

func test_element_editor_is_editing_gate():
	var ed := PBEditor.new()
	var logic := PBElementEditor.new()
	logic.editor = ed
	var mesh := PBMesh.create_cube(1.0)
	add_child_autofree(mesh)
	ed.active_mesh = mesh
	ed.select_mode = PBEditor.SelectMode.FACE

	assert_true(logic.is_editing_node(mesh), "Editing when mesh is active and mode != OBJECT")

	ed.select_mode = PBEditor.SelectMode.OBJECT
	assert_false(logic.is_editing_node(mesh), "Not editing in OBJECT mode")

	var mesh2 := PBMesh.new()
	add_child_autofree(mesh2)
	ed.select_mode = PBEditor.SelectMode.FACE
	assert_false(logic.is_editing_node(mesh2), "Not editing a different mesh")
