## PBToolbar — PoiBuilder's persistent toolbar row.
##
## One row directly BELOW the 3D scene toolbar (not inside it), visible at all
## times; it wraps onto a second line only when the viewport is too narrow.
## Until v0.9.192+sketchy.4 it was four rows of 62 controls, most of them
## greyed out at any moment.
##
## Groups, left to right (icon-driven; simple SVG glyphs, see icons/):
## - PoiBuilder menu (the logo): the dock, the UV editor, the overlay panel and
##   its reset, Display Settings, Time of Day, Export, Documentation. Its first
##   line is the version.
## - Mode (Object/Vertex/Edge/Face/Texture): element selection mode. OBJECT is
##   a real mode: whole-object transforms happen only there; clicking between
##   objects in an element mode auto-picks the element under the cursor.
## - Space: cycles the gizmo orientation space (same as X); icon only, the
##   tooltip names the current space.
## - New Shape menu (every factory shape, then Trim Walls; always enabled) and
##   Edit Params, shown while the selected mesh is a pristine factory shape.
## - Operations for the current mode (MODE_OPS), enabled per selection
##   context: up to MAX_VISIBLE_OPS buttons, the rest under a ⋮ menu. Object
##   mode adds the CSG and Shading (Lit / Cast Shadows) menus. ProBuilder's
##   toolbar works the same way.
## - Select menu: the nine selection tools.
## - Snap: the grid step readout; opens Grid Settings (PBGridPopup), which also
##   holds vertex snapping and soft selection.
##
## Move/Rotate/Scale are the engine's own buttons in the row above: the tool
## bridge (PBToolBridge) keeps PoiBuilder's tool in step with them and W/E/R.
## Every operation keeps its Button in _op_buttons, also the ones that only
## appear in a menu (hidden): their `disabled` state is what the menus show.
@tool
class_name PBToolbar
extends VBoxContainer
# ==============================================================================
# Signals
# ==============================================================================

## Emitted when the user clicks a mode button.
signal mode_button_pressed(mode: PBEditor.SelectMode)

## Emitted when the user picks a shape from the New Shape menu. Works with
## NOTHING selected — shape creation is the toolbar's always-on entry point.
signal shape_requested(shape_id: StringName)

## Emitted when the user clicks a mesh operation (button or menu item). The
## plugin performs the op — selection reading and undo live there.
signal operation_requested(op_name: String)

## Emitted when the user asks to re-edit the selected mesh's shape params.
signal edit_params_requested
signal trim_walls_requested

## Emitted when the user toggles the overlay panel pin (PoiBuilder menu).
signal overlay_toggled(pinned: bool)

## Emitted when the user picks Reset Panel Position (PoiBuilder menu).
signal reset_panel_requested

## Grid Settings opened or closed (the grid draws while it is open).
signal grid_panel_toggled(open: bool)
## Grid Settings' float button, and a click on the grid button while they
## float (it closes the floating panel). The plugin owns the panel.
signal grid_float_requested
signal grid_float_close_requested

## The PoiBuilder dock and the UV editor (PoiBuilder menu; UV also in Texture mode).
signal materials_dock_requested
signal uv_editor_requested

## Export… and Documentation (PoiBuilder menu).
signal export_requested
signal docs_requested
## A Time of Day preset was picked (PoiBuilder menu).
signal env_preset_requested(preset_name: String)

## Lit / Cast Shadows picked in the Shading menu (Object mode). They apply to
## the whole current scene selection.
signal object_lit_toggled(pressed: bool)
signal object_shadow_toggled(pressed: bool)

## Vertex snapping and soft selection (Grid Settings).
signal vertex_snap_toggled(pressed: bool)
signal proportional_toggled(pressed: bool)
signal proportional_radius_changed(radius: float)

# ==============================================================================
# Layout
# ==============================================================================

## The operations each selection mode shows, in order. With more than
## MAX_VISIBLE_OPS, the first MAX_VISIBLE_OPS - 1 are buttons and the rest go
## under the ⋮ menu. "csg", "shading" and "uv_editor" are the Object mode menus
## and the UV editor button. The sets follow when each op is enabled
## (_on_selection_info_changed), so nothing that works in a mode leaves it.
const MODE_OPS := {
	PBEditor.SelectMode.OBJECT: ["merge_objects", "mirror_object", "center_pivot", "freeze_transform",
		"smooth_auto", "csg", "poibuilderize", "shading"],
	PBEditor.SelectMode.VERTEX: ["weld_vertices", "merge_by_distance", "connect_edges", "collapse_elements",
		"fill_hole", "knife_tool"],
	PBEditor.SelectMode.EDGE: ["extrude_faces", "bevel_edges", "bridge_edges", "insert_edge_loop",
		"connect_edges", "collapse_elements", "fill_hole", "knife_tool"],
	PBEditor.SelectMode.FACE: ["extrude_faces", "inset_faces", "bevel_edges", "merge_faces",
		"subdivide_faces", "detach_faces", "delete_faces", "connect_edges", "collapse_elements",
		"fill_hole", "knife_tool"],
	PBEditor.SelectMode.TEXTURE: ["uv_editor"],
}
const MAX_VISIBLE_OPS := 8

## The Select menu: op name and caption; [] is a separator.
const SELECT_OPS := [
	["select_all", "Select All"], ["invert_selection", "Invert Selection"],
	["grow_selection", "Grow"], ["shrink_selection", "Shrink"], [],
	["select_coplanar", "Coplanar Faces"], ["select_similar", "Faces with the Same Material"],
	["select_boundary", "Open Boundary Edges"], [],
	["select_face_loop", "Face Loop"], ["select_face_ring", "Face Ring"],
]
const CSG_OPS := [["csg_union", "Union"], ["csg_subtract", "Subtract"], ["csg_intersect", "Intersect"]]

## PoiBuilder menu ids.
enum MenuId { DOCK, UV, OVERLAY, RESET_PANEL, DISPLAY, EXPORT, DOCS }
## The New Shape menu's Trim Walls item (shape items use their factory index).
const TRIM_WALLS_ID := 1000

var _row: HFlowContainer
var _op_box: HBoxContainer
var _btn_menu: MenuButton
var _env_menu: PopupMenu
var _btn_object: Button
var _btn_vertex: Button
var _btn_edge: Button
var _btn_face: Button
var _btn_texture: Button
var _btn_space: Button
var _btn_new_shape: MenuButton
var _btn_edit_params: Button
var _btn_uv_editor: Button
var _btn_csg: MenuButton
var _btn_shading: MenuButton
var _btn_more: MenuButton
var _btn_select: MenuButton
var _btn_grid_panel: Button
## Op name -> its Button (visible in its modes, hidden otherwise).
var _op_buttons: Dictionary = {}
## The ops under the ⋮ menu in the current mode.
var _overflow_ops: Array = []
var _mode_group: ButtonGroup = ButtonGroup.new()

## The Grid Settings and Display Settings popovers. They used to be sections
## of the in-viewport overlay.
var grid_popup: PBGridPopup
var display_popup: PBDisplayPopup
## Popover -> when it last closed (ms). A click on its own button that closed
## it by clicking away must not open it again.
var _popup_closed_at: Dictionary = {}
## Grid Settings float in the viewport (the grid button stays pressed, and a
## click on it closes them).
var grid_floating := false

var editor: PBEditor = null:
	set = set_editor

# ==============================================================================
# Lifecycle
# ==============================================================================

func _init() -> void:
	name = "PBToolbar"
	size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_FILL
	add_theme_constant_override("separation", 2)
	_build_ui()

func _build_ui() -> void:
	_row = HFlowContainer.new()
	_row.name = "Row"
	_row.size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_FILL
	_row.add_theme_constant_override("h_separation", 4)
	_row.add_theme_constant_override("v_separation", 2)
	add_child(_row)

	_build_menu()
	_row.add_child(_btn_menu)
	_row.add_child(_make_sep())

	# Selection modes
	_btn_object = _create_mode_button("Object", PBEditor.SelectMode.OBJECT, "icon_object.svg")
	_btn_vertex = _create_mode_button("Vertex", PBEditor.SelectMode.VERTEX, "icon_vertex.svg")
	_btn_edge = _create_mode_button("Edge", PBEditor.SelectMode.EDGE, "icon_edge.svg")
	_btn_face = _create_mode_button("Face", PBEditor.SelectMode.FACE, "icon_face.svg")
	_btn_texture = _create_mode_button("Texture", PBEditor.SelectMode.TEXTURE, "icon_texture_mode.svg")
	_btn_texture.tooltip_text = "Texture / Material Mode (6) — transform UVs directly on 3D geometry"
	for b in [_btn_object, _btn_vertex, _btn_edge, _btn_face, _btn_texture]:
		_row.add_child(b)
	_row.add_child(_make_sep())

	# Orientation space: icon only, the tooltip names the current space.
	_btn_space = Button.new()
	_btn_space.name = "SpaceButton"
	_btn_space.icon = _load_icon("icon_space.svg")
	if _btn_space.icon == null:
		_btn_space.text = "Space"
	_btn_space.flat = true
	_btn_space.pressed.connect(_on_space_button_pressed)
	_row.add_child(_btn_space)
	_on_space_changed(PBEditor.OrientationSpace.ELEMENT)
	_row.add_child(_make_sep())

	# Shapes: the New Shape menu, then Edit Params when it applies.
	_btn_new_shape = MenuButton.new()
	_btn_new_shape.name = "NewShape"
	_btn_new_shape.icon = _load_icon("icon_new_shape.svg")
	if _btn_new_shape.icon == null:
		_btn_new_shape.text = "New Shape"
	_btn_new_shape.flat = true
	_btn_new_shape.tooltip_text = "New Shape: Create a new primitive 3D shape (drag base on any surface, set height), an N-Gon, or Trim Walls"
	var shape_popup: PopupMenu = _btn_new_shape.get_popup()
	for shape_id in PBShapeFactory.get_shape_ids():
		shape_popup.add_item(String(shape_id).capitalize(), shape_popup.item_count)
	shape_popup.add_separator()
	shape_popup.add_icon_item(_load_icon("icon_trim_walls.svg"), "Trim Walls", TRIM_WALLS_ID)
	shape_popup.set_item_tooltip(shape_popup.get_item_index(TRIM_WALLS_ID),
		"Click wall faces to sweep mitred trim along them (teal hover, amber chosen; Enter / double-click applies, Esc cancels)")
	shape_popup.id_pressed.connect(_on_shape_menu_pressed)
	_row.add_child(_btn_new_shape)

	_btn_edit_params = Button.new()
	_btn_edit_params.name = "EditParams"
	_btn_edit_params.icon = _load_icon("icon_edit_params.svg")
	if _btn_edit_params.icon == null:
		_btn_edit_params.text = "Edit Params"
	_btn_edit_params.flat = true
	_btn_edit_params.tooltip_text = "Edit Params: Re-edit creation parameters for the selected shape"
	_btn_edit_params.disabled = true
	_btn_edit_params.visible = false
	_btn_edit_params.pressed.connect(func(): edit_params_requested.emit())
	_row.add_child(_btn_edit_params)
	_row.add_child(_make_sep())

	# Operations: every op has a button in _op_box; the mode decides which
	# show (_apply_mode_ops). The selection and CSG ops only appear in menus.
	_op_box = HBoxContainer.new()
	_op_box.name = "Operations"
	_op_box.add_theme_constant_override("separation", 4)
	_row.add_child(_op_box)
	_make_op_button("Extrude", "extrude_faces", "Extrude selected faces/edges along their normal (Shift+Move does this live)", "icon_extrude.svg")
	_make_op_button("Inset", "inset_faces", "Inset selected faces (Shift+Scale does this live)", "icon_inset.svg")
	_make_op_button("Bevel", "bevel_edges", "Bevel selected edges or faces (Chamfer or fillet rounding)", "icon_bevel.svg")
	_make_op_button("Bridge", "bridge_edges", "Connect two open boundary edges with a face (Alt+B)", "icon_bridge.svg")
	_make_op_button("Connect", "connect_edges", "Insert edge connecting edge midpoints or vertices (Alt+E)", "icon_connect.svg")
	_make_op_button("Collapse", "collapse_elements", "Collapse selected vertices, edges, or faces to a single point", "icon_collapse.svg")
	_make_op_button("Fill Hole", "fill_hole", "Cap open boundary loops with a new face", "icon_fill_hole.svg")
	_make_op_button("Knife", "knife_tool", "Cut faces by placing vertices (Enter to complete cut)", "icon_knife.svg")
	_make_op_button("Loop Cut", "insert_edge_loop", "Insert an edge loop through the ring of quads crossed by the selected edge", "icon_loop_cut.svg")
	_make_op_button("Merge", "merge_faces", "Merge edge-adjacent selected faces into one n-gon", "icon_merge.svg")
	_make_op_button("Subdiv", "subdivide_faces", "Subdivide the selected quads into 4", "icon_subdivide.svg")
	_make_op_button("Weld", "weld_vertices", "Weld the selected vertices together at their centroid", "icon_weld.svg")
	_make_op_button("Merge by Distance", "merge_by_distance", "Merge vertices closer together than a distance (the selected vertices, or the whole mesh); set the distance in its panel", "icon_merge_distance.svg")
	_make_op_button("Detach", "detach_faces", "Detach the selected faces into a new PBMesh node", "icon_detach.svg")
	_make_op_button("Del", "delete_faces", "Delete the selected faces", "icon_delete.svg")

	# Selection tools (the Select menu)
	_make_op_button("All", "select_all", "Select All elements of current mode", "icon_select_all.svg")
	_make_op_button("Invert", "invert_selection", "Invert element selection", "icon_invert_selection.svg")
	_make_op_button("Grow", "grow_selection", "Grow selection by 1 ring", "icon_grow_selection.svg")
	_make_op_button("Shrink", "shrink_selection", "Shrink selection by boundary elements", "icon_shrink_selection.svg")
	_make_op_button("Coplanar", "select_coplanar", "Select adjacent coplanar faces", "icon_select_coplanar.svg")
	_make_op_button("Similar", "select_similar", "Select faces with matching material", "icon_select_similar.svg")
	_make_op_button("Boundary", "select_boundary", "Select open boundary edges", "icon_select_boundary.svg")
	_make_op_button("Loop", "select_face_loop", "Select quad strip face loop", "icon_face_loop.svg")
	_make_op_button("Ring", "select_face_ring", "Select perpendicular quad face ring", "icon_face_ring.svg")

	_make_op_button("Merge Objs", "merge_objects", "Merge selected PBMesh nodes into one", "icon_merge_objects.svg")
	_make_op_button("Mirror", "mirror_object", "Mirror object geometry across X", "icon_mirror.svg")
	_make_op_button("Center Pivot", "center_pivot", "Center pivot to bounding box", "icon_center_pivot.svg")
	_make_op_button("Freeze Xform", "freeze_transform", "Freeze transform into vertex positions", "icon_freeze_transform.svg")
	var p_btn := _make_op_button("Poibuilderize", "poibuilderize", "Convert selected MeshInstance3D or CSG to editable PBMesh", "icon_poibuilderize.svg")
	_op_buttons["probuilderize"] = p_btn

	_make_op_button("CSG Union", "csg_union", "Solid union of the selected meshes (select target first, cutter last)", "icon_csg_union.svg")
	_make_op_button("CSG Subtract", "csg_subtract", "Subtract the LAST-selected mesh from the FIRST-selected mesh", "icon_csg_subtract.svg")
	_make_op_button("CSG Intersect", "csg_intersect", "Solid intersection of the selected meshes (select target first, cutter last)", "icon_csg_intersect.svg")

	_make_op_button("Auto Smooth", "smooth_auto", "Smooth faces that meet at less than an angle; set the angle in its panel", "icon_auto_smooth.svg")

	_btn_uv_editor = Button.new()
	_btn_uv_editor.name = "UvEditorButton"
	_btn_uv_editor.text = "UV"
	_btn_uv_editor.flat = true
	_btn_uv_editor.tooltip_text = "UV Editor: Open the 2D UV canvas panel in the bottom dock"
	_btn_uv_editor.pressed.connect(func(): uv_editor_requested.emit())
	_op_box.add_child(_btn_uv_editor)

	_btn_csg = _make_menu_button("CsgMenu", "icon_csg_union.svg", "CSG",
		"CSG booleans on the selected meshes (select target first, cutter last)")
	for i in CSG_OPS.size():
		_btn_csg.get_popup().add_icon_item(_load_icon("icon_%s.svg" % CSG_OPS[i][0]), CSG_OPS[i][1], i)
	_btn_csg.get_popup().id_pressed.connect(func(id: int): operation_requested.emit(CSG_OPS[id][0]))
	_op_box.add_child(_btn_csg)

	_btn_shading = _make_menu_button("ShadingMenu", "icon_lit.svg", "Shading",
		"Shading: Lit and Cast Shadows for every selected object (PBMesh, MeshInstance3D, CSG). Checked = all on; checking synchronizes the whole selection.")
	var shading: PopupMenu = _btn_shading.get_popup()
	shading.add_icon_check_item(_load_icon("icon_lit.svg"), "Lit", 0)
	shading.add_icon_check_item(_load_icon("icon_shadow.svg"), "Cast Shadows", 1)
	shading.hide_on_checkable_item_selection = false
	shading.id_pressed.connect(_on_shading_pressed)
	_btn_shading.disabled = true
	_op_box.add_child(_btn_shading)

	_btn_more = _make_menu_button("MoreOps", "", "⋯", "More operations for this mode")
	var dots := _editor_icon("GuiTabMenuHl")
	if dots != null:
		_btn_more.icon = dots
		_btn_more.text = ""
	_btn_more.get_popup().about_to_popup.connect(_fill_more_menu)
	_btn_more.get_popup().id_pressed.connect(func(id: int):
		if id >= 0 and id < _overflow_ops.size():
			operation_requested.emit(_overflow_ops[id]))
	_op_box.add_child(_btn_more)

	_btn_select = _make_menu_button("SelectMenu", "icon_select_all.svg", "Select",
		"Select: All, Invert, Grow, Shrink, Coplanar, Similar, Boundary, Face Loop, Face Ring")
	var select_popup: PopupMenu = _btn_select.get_popup()
	for i in SELECT_OPS.size():
		var entry: Array = SELECT_OPS[i]
		if entry.is_empty():
			select_popup.add_separator()
			continue
		select_popup.add_icon_item(_load_icon(_op_icon(entry[0])), entry[1], i)
		select_popup.set_item_tooltip(select_popup.get_item_index(i), _op_buttons[entry[0]].tooltip_text)
	select_popup.about_to_popup.connect(func(): _sync_menu_items(select_popup, SELECT_OPS))
	select_popup.id_pressed.connect(func(id: int): operation_requested.emit(SELECT_OPS[id][0]))
	_row.add_child(_btn_select)
	_row.add_child(_make_sep())

	# Snap: the step readout opens Grid Settings.
	_btn_grid_panel = Button.new()
	_btn_grid_panel.name = "GridPanelToggle"
	_btn_grid_panel.icon = _load_icon("icon_grid.svg")
	_btn_grid_panel.text = "0.2m"
	_btn_grid_panel.toggle_mode = true
	_btn_grid_panel.flat = true
	_btn_grid_panel.focus_mode = Control.FOCUS_NONE
	_btn_grid_panel.tooltip_text = "Grid Settings and the snap step (unit / subdivisions; elevation when nonzero). Keys: =/- subdivisions, Shift+=/- unit, [/] elevation, \\ reset, Y snap, G draw-on-grid, hold V vertex snap"
	_row.add_child(_btn_grid_panel)
	grid_popup = PBGridPopup.new()
	add_child(grid_popup)
	_wire_popup(grid_popup, _btn_grid_panel, grid_panel_toggled)
	grid_popup.vertex_snap_toggled.connect(func(on: bool): vertex_snap_toggled.emit(on))
	grid_popup.proportional_toggled.connect(func(on: bool): proportional_toggled.emit(on))
	grid_popup.proportional_radius_changed.connect(func(r: float): proportional_radius_changed.emit(r))
	grid_popup.float_requested.connect(func(): grid_float_requested.emit())

	display_popup = PBDisplayPopup.new()
	add_child(display_popup)

	_refresh_mode_ops()

## The PoiBuilder menu: everything that is not an editing tool.
func _build_menu() -> void:
	_btn_menu = MenuButton.new()
	_btn_menu.name = "PoiBuilderMenu"
	_btn_menu.icon = _load_icon("pb_logo.svg")
	if _btn_menu.icon == null:
		_btn_menu.text = "PoiBuilder"
	_btn_menu.flat = true
	_btn_menu.tooltip_text = "PoiBuilder v%s" % PBEditor.PLUGIN_VERSION
	var m: PopupMenu = _btn_menu.get_popup()
	m.add_separator("PoiBuilder v%s" % PBEditor.PLUGIN_VERSION)
	m.add_icon_item(_load_icon("icon_materials.svg"), "PoiBuilder Dock", MenuId.DOCK)
	m.add_item("UV Editor", MenuId.UV)
	m.add_separator()
	m.add_icon_check_item(_load_icon("icon_panel.svg"), "Overlay Panel", MenuId.OVERLAY)
	m.add_icon_item(_load_icon("icon_panel_reset.svg"), "Reset Panel Position", MenuId.RESET_PANEL)
	m.add_icon_item(_load_icon("icon_settings.svg"), "Display Settings…", MenuId.DISPLAY)
	_env_menu = PopupMenu.new()
	_env_menu.name = "TimeOfDay"
	var names := PBEnvironment.get_preset_names()
	for i in names.size():
		var p: Dictionary = PBEnvironment.get_preset(names[i])
		_env_menu.add_radio_check_item(str(p.get("label", names[i].capitalize())), i)
	_env_menu.id_pressed.connect(_on_env_menu_pressed)
	m.add_submenu_node_item("Time of Day", _env_menu)
	m.set_item_icon(m.item_count - 1, _load_icon("icon_env.svg"))
	m.add_separator()
	m.add_icon_item(_load_icon("icon_export.svg"), "Export…", MenuId.EXPORT)
	m.add_icon_item(_load_icon("icon_docs.svg"), "Documentation", MenuId.DOCS)
	m.set_item_tooltip(m.get_item_index(MenuId.EXPORT), "Open the export dialog (PBM default; GLB modern bake or retro vertex-lit, bake options)")
	m.set_item_tooltip(m.get_item_index(MenuId.OVERLAY), "Show the viewport overlay panel (selection and drag readouts, tool parameters), pinned open. Unchecked, it's hidden")
	m.id_pressed.connect(_on_menu_id_pressed)

func _on_menu_id_pressed(id: int) -> void:
	var m: PopupMenu = _btn_menu.get_popup()
	match id:
		MenuId.DOCK:
			materials_dock_requested.emit()
		MenuId.UV:
			uv_editor_requested.emit()
		MenuId.OVERLAY:
			var idx := m.get_item_index(MenuId.OVERLAY)
			m.set_item_checked(idx, not m.is_item_checked(idx))
			overlay_toggled.emit(m.is_item_checked(idx))
		MenuId.RESET_PANEL:
			reset_panel_requested.emit()
		MenuId.DISPLAY:
			_open_under(display_popup, _btn_menu)
		MenuId.EXPORT:
			export_requested.emit()
		MenuId.DOCS:
			docs_requested.emit()

func _make_sep() -> VSeparator:
	return VSeparator.new()

func _make_menu_button(node_name: String, icon_name: String, fallback_text: String, tip: String) -> MenuButton:
	var mb := MenuButton.new()
	mb.name = node_name
	if not icon_name.is_empty():
		mb.icon = _load_icon(icon_name)
	if mb.icon == null:
		mb.text = fallback_text
	mb.flat = true
	mb.tooltip_text = tip
	return mb

## The icon file of an op button (for its menu item).
func _op_icon(op_name: String) -> String:
	return {
		"select_all": "icon_select_all.svg", "invert_selection": "icon_invert_selection.svg",
		"grow_selection": "icon_grow_selection.svg", "shrink_selection": "icon_shrink_selection.svg",
		"select_coplanar": "icon_select_coplanar.svg", "select_similar": "icon_select_similar.svg",
		"select_boundary": "icon_select_boundary.svg", "select_face_loop": "icon_face_loop.svg",
		"select_face_ring": "icon_face_ring.svg", "connect_edges": "icon_connect.svg",
		"collapse_elements": "icon_collapse.svg", "fill_hole": "icon_fill_hole.svg",
		"knife_tool": "icon_knife.svg", "extrude_faces": "icon_extrude.svg",
		"inset_faces": "icon_inset.svg", "bevel_edges": "icon_bevel.svg",
		"bridge_edges": "icon_bridge.svg", "insert_edge_loop": "icon_loop_cut.svg",
		"merge_faces": "icon_merge.svg", "subdivide_faces": "icon_subdivide.svg",
		"weld_vertices": "icon_weld.svg", "detach_faces": "icon_detach.svg",
		"delete_faces": "icon_delete.svg", "merge_by_distance": "icon_merge_distance.svg",
	}.get(op_name, "")

## First of the editor theme's icons by name (null outside the editor).
func _editor_icon(icon_name: String) -> Texture2D:
	if not Engine.is_editor_hint():
		return null
	var theme := EditorInterface.get_editor_theme()
	if theme == null or not theme.has_icon(icon_name, "EditorIcons"):
		return null
	return theme.get_icon(icon_name, "EditorIcons")

## The mode whose operations the row shows (_refresh_mode_ops).
var _ops_mode: int = -1

## Shows the current mode's operations in order (MODE_OPS) and hides the rest.
func _apply_mode_ops(mode: PBEditor.SelectMode) -> void:
	var wanted: Array = MODE_OPS.get(mode, [])
	var shown: Array = wanted
	_overflow_ops = []
	if wanted.size() > MAX_VISIBLE_OPS:
		shown = wanted.slice(0, MAX_VISIBLE_OPS - 1)
		_overflow_ops = wanted.slice(MAX_VISIBLE_OPS - 1)
	for child in _op_box.get_children():
		(child as Control).visible = false
	var order := 0
	for key in shown:
		var node := _op_node(key)
		if node == null:
			continue
		_op_box.move_child(node, order)
		node.visible = true
		order += 1
	_btn_more.visible = not _overflow_ops.is_empty()
	_op_box.move_child(_btn_more, order)

func _op_node(key: String) -> Control:
	match key:
		"csg":
			return _btn_csg
		"shading":
			return _btn_shading
		"uv_editor":
			return _btn_uv_editor
	return _op_buttons.get(key, null)

## Rebuilds the ⋮ menu for this mode, each item enabled like its button.
func _fill_more_menu() -> void:
	var popup: PopupMenu = _btn_more.get_popup()
	popup.clear()
	for i in _overflow_ops.size():
		var op_name: String = _overflow_ops[i]
		var btn: Button = _op_buttons[op_name]
		popup.add_icon_item(_load_icon(_op_icon(op_name)), btn.tooltip_text.get_slice(":", 0), i)
		popup.set_item_tooltip(i, btn.tooltip_text)
		popup.set_item_disabled(i, btn.disabled)

## Mirrors the op buttons' enabled state onto a menu's items.
func _sync_menu_items(popup: PopupMenu, entries: Array) -> void:
	for i in entries.size():
		if entries[i].is_empty():
			continue
		popup.set_item_disabled(popup.get_item_index(i), _op_buttons[entries[i][0]].disabled)

## Number of visible controls in the toolbar row (separators not counted).
func get_item_count() -> int:
	var n := 0
	for c in _row.get_children() + _op_box.get_children():
		if (c as Control).visible and not c is Separator and c != _op_box:
			n += 1
	return n

static func _load_icon(icon_name: String) -> Texture2D:
	return PBIcons.load_icon(icon_name)

func _create_mode_button(text: String, mode: PBEditor.SelectMode, icon_name: String) -> Button:
	var btn := Button.new()
	btn.name = "Mode" + text
	btn.icon = _load_icon(icon_name)
	if btn.icon == null:
		btn.text = text
	btn.toggle_mode = true
	btn.flat = true
	btn.button_group = _mode_group
	var key: String = ["", "H", "J", "K", "6"][mode]
	btn.tooltip_text = "%s select mode" % text + (" (%s)" % key if not key.is_empty() else "")
	btn.pressed.connect(_on_mode_button_pressed.bind(mode))
	return btn

func _make_op_button(text: String, op_name: String, tooltip: String, icon_name: String = "") -> Button:
	var btn := Button.new()
	btn.name = "Op" + text
	btn.flat = true
	btn.tooltip_text = "%s: %s" % [text, tooltip]
	btn.disabled = true
	btn.focus_mode = Control.FOCUS_NONE
	if icon_name != "":
		var ico := _load_icon(icon_name)
		if ico != null:
			btn.icon = ico
		else:
			btn.text = text
	else:
		btn.text = text
	btn.pressed.connect(func(): operation_requested.emit(op_name))
	_op_buttons[op_name] = btn
	_op_box.add_child(btn)
	return btn

# ==============================================================================
# Editor Binding
# ==============================================================================

func set_editor(value: PBEditor) -> void:
	if editor != null:
		if editor.select_mode_changed.is_connected(_on_mode_changed):
			editor.select_mode_changed.disconnect(_on_mode_changed)
		if editor.orientation_space_changed.is_connected(_on_space_changed):
			editor.orientation_space_changed.disconnect(_on_space_changed)
		if editor.element_selection_changed.is_connected(_on_selection_info_changed):
			editor.element_selection_changed.disconnect(_on_selection_info_changed)
		if editor.active_mesh_changed.is_connected(_on_selection_info_changed):
			editor.active_mesh_changed.disconnect(_on_selection_info_changed)
	editor = value
	if editor != null:
		editor.select_mode_changed.connect(_on_mode_changed)
		editor.orientation_space_changed.connect(_on_space_changed)
		editor.element_selection_changed.connect(_on_selection_info_changed)
		editor.active_mesh_changed.connect(_on_selection_info_changed)
		_on_mode_changed(editor.select_mode)
		_on_space_changed(editor.orientation_space)
		_on_selection_info_changed()

# ==============================================================================
# Button State Sync
# ==============================================================================

func _on_mode_changed(mode: PBEditor.SelectMode) -> void:
	_btn_object.set_pressed_no_signal(mode == PBEditor.SelectMode.OBJECT)
	_btn_vertex.set_pressed_no_signal(mode == PBEditor.SelectMode.VERTEX)
	_btn_edge.set_pressed_no_signal(mode == PBEditor.SelectMode.EDGE)
	_btn_face.set_pressed_no_signal(mode == PBEditor.SelectMode.FACE)
	_btn_texture.set_pressed_no_signal(mode == PBEditor.SelectMode.TEXTURE)
	_refresh_mode_ops()

## The operations row follows the mode while a PBMesh is being edited, and
## shows Object mode's otherwise: with no PBMesh active the editor keeps the
## element mode it remembers (for coming back to a mesh), and Poibuilderize,
## CSG and Shading, which act on plain MeshInstance3D and CSG nodes, only live
## in Object mode's row. They were unreachable after any element editing.
func _refresh_mode_ops() -> void:
	var mode: PBEditor.SelectMode = PBEditor.SelectMode.OBJECT
	if editor != null and editor.active_mesh != null:
		mode = editor.select_mode
	if mode != _ops_mode:
		_ops_mode = mode
		_apply_mode_ops(mode)

func _on_space_changed(space: PBEditor.OrientationSpace) -> void:
	var space_name: String = PBEditor.OrientationSpace.keys()[space].capitalize()
	_btn_space.tooltip_text = "Gizmo space: %s (X cycles Element, Object, World)" % space_name
	if _btn_space.icon == null:
		_btn_space.text = space_name

## Op buttons enable per selection context (mode + counts); Edit Params
## enables when the selected mesh is a pristine factory shape. Refreshed on
## every selection/mode/active-mesh change.
func _on_selection_info_changed(_arg = null) -> void:
	_refresh_mode_ops()
	var sel := editor.selection if editor != null else null
	var faces_selected: bool = sel != null and sel.selected_face_count() > 0
	var edges_selected: bool = sel != null and sel.selected_edge_count() > 0
	var verts_selected: bool = sel != null and sel.selected_vertex_count() > 1
	var mode: PBEditor.SelectMode = editor.select_mode if editor != null else PBEditor.SelectMode.OBJECT
	var in_face: bool = mode == PBEditor.SelectMode.FACE
	var in_edge: bool = mode == PBEditor.SelectMode.EDGE
	var in_vertex: bool = mode == PBEditor.SelectMode.VERTEX

	if _op_buttons.has("extrude_faces"):
		# Face mode extrudes faces; edge mode extrudes fins — same button and
		# the same key action (the plugin routes by mode).
		_op_buttons["extrude_faces"].disabled = not (in_face and faces_selected) \
			and not (in_edge and edges_selected)
	if _op_buttons.has("inset_faces"):
		_op_buttons["inset_faces"].disabled = not (in_face and faces_selected)
	if _op_buttons.has("bevel_edges"):
		_op_buttons["bevel_edges"].disabled = not (in_edge and edges_selected) \
			and not (in_face and faces_selected)
	if _op_buttons.has("bridge_edges"):
		_op_buttons["bridge_edges"].disabled = not (in_edge and edges_selected)
	if _op_buttons.has("connect_edges"):
		_op_buttons["connect_edges"].disabled = not (in_edge and edges_selected) \
			and not (in_vertex and verts_selected) \
			and not (in_face and faces_selected)
	if _op_buttons.has("collapse_elements"):
		_op_buttons["collapse_elements"].disabled = not (in_vertex and verts_selected) \
			and not (in_edge and edges_selected) \
			and not (in_face and faces_selected)
	if _op_buttons.has("fill_hole"):
		_op_buttons["fill_hole"].disabled = editor == null or editor.active_mesh == null
	if _op_buttons.has("knife_tool"):
		_op_buttons["knife_tool"].disabled = editor == null or editor.active_mesh == null
	if _op_buttons.has("insert_edge_loop"):
		_op_buttons["insert_edge_loop"].disabled = not (in_edge and edges_selected)
		_op_buttons["merge_faces"].disabled = not (in_face and faces_selected)
	if _op_buttons.has("subdivide_faces"):
		_op_buttons["subdivide_faces"].disabled = not (in_face and faces_selected)
	if _op_buttons.has("weld_vertices"):
		_op_buttons["weld_vertices"].disabled = not (in_vertex and verts_selected)
	if _op_buttons.has("detach_faces"):
		_op_buttons["detach_faces"].disabled = not (in_face and faces_selected)
	if _op_buttons.has("delete_faces"):
		_op_buttons["delete_faces"].disabled = not (in_face and faces_selected)
	# Extended Tools (Row 3)
	var has_mesh := editor != null and editor.active_mesh != null
	var any_elem_selected := faces_selected or edges_selected or (sel != null and sel.selected_vertex_count() > 0)

	if _op_buttons.has("select_all"):
		_op_buttons["select_all"].disabled = not has_mesh or mode == PBEditor.SelectMode.OBJECT
	if _op_buttons.has("invert_selection"):
		_op_buttons["invert_selection"].disabled = not has_mesh or mode == PBEditor.SelectMode.OBJECT
	if _op_buttons.has("grow_selection"):
		_op_buttons["grow_selection"].disabled = not any_elem_selected
	if _op_buttons.has("shrink_selection"):
		_op_buttons["shrink_selection"].disabled = not any_elem_selected
	if _op_buttons.has("select_coplanar"):
		_op_buttons["select_coplanar"].disabled = not (in_face and faces_selected)
	if _op_buttons.has("select_similar"):
		_op_buttons["select_similar"].disabled = not (in_face and faces_selected)
	if _op_buttons.has("select_boundary"):
		_op_buttons["select_boundary"].disabled = not has_mesh
	if _op_buttons.has("select_face_loop"):
		_op_buttons["select_face_loop"].disabled = not (in_face and faces_selected)
	if _op_buttons.has("select_face_ring"):
		_op_buttons["select_face_ring"].disabled = not (in_face and faces_selected)

	if _op_buttons.has("merge_objects"):
		_op_buttons["merge_objects"].disabled = not has_mesh
	if _op_buttons.has("mirror_object"):
		_op_buttons["mirror_object"].disabled = not has_mesh
	if _op_buttons.has("center_pivot"):
		_op_buttons["center_pivot"].disabled = not has_mesh
	if _op_buttons.has("freeze_transform"):
		_op_buttons["freeze_transform"].disabled = not has_mesh
	if _op_buttons.has("poibuilderize"):
		_op_buttons["poibuilderize"].disabled = false
	if _op_buttons.has("probuilderize"):
		_op_buttons["probuilderize"].disabled = false

	# CSG booleans are object-level ops on the scene selection (PBMesh,
	# MeshInstance3D, or CSG nodes) — they never need an active element edit.
	if _op_buttons.has("csg_union"):
		_op_buttons["csg_union"].disabled = false
	if _op_buttons.has("csg_subtract"):
		_op_buttons["csg_subtract"].disabled = false
	if _op_buttons.has("csg_intersect"):
		_op_buttons["csg_intersect"].disabled = false
	if _op_buttons.has("smooth_auto"):
		_op_buttons["smooth_auto"].disabled = not has_mesh
	if _op_buttons.has("merge_by_distance"):
		_op_buttons["merge_by_distance"].disabled = not (in_vertex and has_mesh)
	_btn_edit_params.disabled = not _active_mesh_editable()
	_btn_edit_params.visible = not _btn_edit_params.disabled

## Mirrors vertex snapping and soft selection into Grid Settings WITHOUT
## emitting (the plugin owns the state).
func sync_snapping(v_snap: bool, prop: bool, radius: float) -> void:
	grid_popup.sync_snapping(v_snap, prop, radius)

## Mirrors the selection's combined Lit / Cast Shadows state onto the Shading
## menu WITHOUT emitting. `lit_state`/`shadow_state` are PBObjectState
## tri-states: 1 all on, 0 all off, -1 mixed (renders unchecked, like a mixed
## checkbox; checking it synchronizes every selected object).
func sync_object_state(lit_state: int, shadow_state: int, enabled: bool) -> void:
	var shading: PopupMenu = _btn_shading.get_popup()
	_btn_shading.disabled = not enabled
	shading.set_item_checked(shading.get_item_index(0), lit_state == 1)
	shading.set_item_checked(shading.get_item_index(1), shadow_state == 1)

func _on_shading_pressed(id: int) -> void:
	var shading: PopupMenu = _btn_shading.get_popup()
	var idx := shading.get_item_index(id)
	var on := not shading.is_item_checked(idx)
	shading.set_item_checked(idx, on)
	if id == 0:
		object_lit_toggled.emit(on)
	else:
		object_shadow_toggled.emit(on)

## A mesh can re-open its params while it is still the pristine factory shape
## it was created as (no element drags, no mesh ops).
func _active_mesh_editable() -> bool:
	if editor == null or editor.active_mesh == null:
		return false
	var data: PBMeshData = editor.active_mesh.pb_mesh_data
	return data != null and data.shape_id != &"" and not data.shape_edited

func _on_mode_button_pressed(mode: PBEditor.SelectMode) -> void:
	if editor != null:
		editor.select_mode = mode
		# Re-clicking the active button toggles it off visually while the
		# editor state is unchanged — restore the pressed look.
		_on_mode_changed(editor.select_mode)
	mode_button_pressed.emit(mode)

func _on_space_button_pressed() -> void:
	if editor != null:
		editor.cycle_orientation_space()

func _on_shape_menu_pressed(id: int) -> void:
	if id == TRIM_WALLS_ID:
		trim_walls_requested.emit()
		return
	var ids := PBShapeFactory.get_shape_ids()
	if id >= 0 and id < ids.size():
		shape_requested.emit(ids[id])

# ==============================================================================
# Editing Context
# ==============================================================================

## The toolbar row is persistent: it is ALWAYS visible. Context buttons are
## enabled whenever a PBMesh is selected — including OBJECT mode (Object is
## its own mode; switching back to an element mode must always be possible).
func set_editing_active(active: bool) -> void:
	for btn: Button in [_btn_space, _btn_object, _btn_vertex, _btn_edge, _btn_face, _btn_texture, _btn_uv_editor]:
		btn.disabled = not active
	# New Shape stays enabled: creation needs no editing context.
	_on_selection_info_changed()

## Reflects the overlay pin on the PoiBuilder menu's Overlay Panel item.
func set_overlay_pinned(pinned: bool) -> void:
	var m: PopupMenu = _btn_menu.get_popup()
	m.set_item_checked(m.get_item_index(MenuId.OVERLAY), pinned)

## Mirrors PBGrid into the snap button's readout WITHOUT emitting (the plugin
## owns the state; Grid Settings is the control surface).
func sync_grid(g: PBGrid) -> void:
	if g == null:
		return
	var text: String = "%sm" % str(snappedf(g.step(), 0.0001))
	var elev := g.elevation_summary()
	if elev != "":
		text += "  " + elev
	if not g.enabled:
		text += " (snap off)"
	_btn_grid_panel.text = text

## A toggle button that opens `popup` under itself: pressed while it is open,
## released when it closes (by the button, a click away or Esc). `open_signal`
## reports both.
func _wire_popup(popup: Popup, button: BaseButton, open_signal: Signal) -> void:
	button.toggled.connect(func(on: bool):
		if popup == grid_popup and grid_floating:
			if not on:
				grid_float_close_requested.emit()
			return
		if on and Time.get_ticks_msec() - int(_popup_closed_at.get(popup, -100000)) < 250:
			button.set_pressed_no_signal(false)
			return
		if on:
			_open_under(popup, button)
		elif popup.visible:
			popup.hide()
		open_signal.emit(on))
	popup.popup_hide.connect(func():
		_popup_closed_at[popup] = Time.get_ticks_msec()
		if popup == grid_popup and grid_floating:
			return  # it closed to float: the button stays pressed
		if button.button_pressed:
			button.set_pressed_no_signal(false)
			open_signal.emit(false))

## Opens `popup` just below `anchor` (MenuButton's placement).
func _open_under(popup: Popup, anchor: Control) -> void:
	if not anchor.is_inside_tree():
		return
	var below := anchor.get_screen_position() + Vector2(0, anchor.size.y * anchor.get_global_transform().get_scale().y)
	popup.reset_size()
	popup.position = Vector2i(below)
	popup.popup()

## Floats Grid Settings (or docks them back into the popover): the grid
## button shows them open while they float.
func set_grid_floating(on: bool) -> void:
	grid_floating = on
	_btn_grid_panel.set_pressed_no_signal(on)
	if on and grid_popup.visible:
		grid_popup.hide()

## An op's toolbar button (null when there is none). Visible or in the ⋮
## menu, it is where the op's floating panel lines up.
func op_button(op_name: String) -> Button:
	var b: Button = _op_buttons.get(op_name)
	return b if b != null and b.is_visible_in_tree() else null

func grid_button() -> Button:
	return _btn_grid_panel

func new_shape_button() -> MenuButton:
	return _btn_new_shape

func _on_env_menu_pressed(id: int) -> void:
	var names := PBEnvironment.get_preset_names()
	if id >= 0 and id < names.size():
		# The plugin checks it once the preset is applied (set_env_preset):
		# checking it here marked presets that never applied (no 3D scene).
		env_preset_requested.emit(names[id])

## Checks the active preset in the Time of Day submenu.
func set_env_preset(preset_name: String) -> void:
	var names := PBEnvironment.get_preset_names()
	for i in names.size():
		_env_menu.set_item_checked(_env_menu.get_item_index(i), names[i] == preset_name.to_lower())

## The PoiBuilder menu button (its Time of Day submenu: env_menu()).
func menu_button() -> MenuButton:
	return _btn_menu

func env_menu() -> PopupMenu:
	return _env_menu
