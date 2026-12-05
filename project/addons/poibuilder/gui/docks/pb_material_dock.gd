## PBMaterialDock — the PoiBuilder dock: material picker, UV mapping, texture
## splatting & stamping, sprite, shape and particle placement. Its tab reads
## "PoiBuilder" (it was "Material & UV"; the saved layout key is unchanged).
##
## A native EditorDock (where the engine provides one): it opens below the
## Inspector by default and can be moved to any dock slot, floated, or put in
## the bottom panel (where the palette and the tools sit side by side). The
## editor remembers where the user put it. Toggleable from the toolbar.
##
## Size (user feedback: "too wide, takes too much room"): nothing in the dock
## may set a hard minimum width. The mode row is icons only (the tooltip names
## the mode), button captions clip with an ellipsis (the tooltip has the full
## text), and the palettes zoom (pinch or Ctrl+wheel) and filter, so they take
## as much or as little room as the user wants. Below the mode row and the
## palette bar, the palette and the tools scroll together in ONE scroll.
##
## The palettes (sketchy.16) are PBPaletteLists: native item lists like the
## FileSystem dock's and Lost Histories' Materials dock, with a list view.
## test_pb_material_dock_layout.gd holds the size budget.
##
## Modes:
## - Material & UV:
##   - Material Picker: Click a material card -> applies to selected face(s) (or whole mesh in Object mode).
##   - UV Tiling & Mapping: x2, /2, Reset (1m), 45° Diagonal, manual tiling, offset, angle, flips.
##   - Face Tint: ColorPickerButton setting vertex color tint.
## - Texture Paint (Splatting):
##   - Select any texture/material from the palette to paint with.
##   - Adjustable Brush Radius, Softness, Opacity, Erase mode.
##   - Layer management (up to 8 blend layers over face's base texture).
## - Stamp:
##   - Select any texture/image to stamp on mesh.
##   - Live preview on geometry, click to paste, mouse wheel to rotate, Ctrl+wheel to scale.
@tool
class_name PBMaterialDock
extends PanelContainer

enum DockMode { MATERIAL, PAINT, STAMP, SPRITE, SHAPE, PARTICLE }
const DEFAULT_MATERIAL_PATH := "res://addons/poibuilder/materials/pb_default_material.tres"
const SETTING_DEFAULT_MATERIAL := "poibuilder/materials/default_material_path"

## Per-project editor metadata section (EditorSettings.set_project_metadata —
## the same store the engine's own docks keep their per-project state in).
const META_SECTION := "poibuilder_dock"

## How each placement mode works. These were paragraphs under each mode's
## controls; they are the second part of the mode tab's tooltip now (Shapes'
## depends on the placement style: _refresh_shape_hint).
const MODE_HELP := {
	DockMode.PAINT: "Drag in the viewport to paint. Splat layers blend the selected palette texture into a layer's mask (the Brush picker does not apply there). Decal layer paints pixels 1:1 with the surface: the palette image, or a flat colour from the picker. Erase rubs either back out.",
	DockMode.STAMP: "Click to paste the image as a decal (no dragging). It paints across every face it touches, overhanging an edge or wrapping a corner.",
	DockMode.SPRITE: "Placement (always armed with the selected sprite):\n• Click a surface — places the selected sprite.\n• Drag horizontally (or wheel) — opens the texture carousel; release confirms.\n• Move the mouse up/down to raise, then click — then left/right to scale, click to finish.\n• Esc cancels the current placement. Click the Material tab to leave sprite mode.",
	DockMode.PARTICLE: "Placement (always armed with the selected emitter):\n• Click a surface — a live emitter appears; mouse up/down lifts it off the surface, click locks.\n• Mouse left/right adjusts the particle count; wheel adjusts the particle size; click commits.\n• Fine tuning (speed, spread, additive, flipbook…): select the emitter and use Edit Emitter Properties in the overlay.\n• Flipbook (Sheet Columns/Rows) is for sprite sheets — a grid over a single-frame image samples it in slices.\n• Esc cancels the current placement. Click the Material tab to leave particle mode.",
}

## Emitted when the mode row switches tabs. The plugin owns what each mode
## ARMS in the viewport (sprite placement, shape placement) and drives the
## in-scene mode banner; the dock only reflects and reports.
signal dock_mode_changed(new_mode: DockMode)

## Reference to the main PoiBuilder plugin.
var plugin: EditorPlugin = null
var editor: PBEditor = null:
	set = set_editor

var paint_controller: PBPaintController = null:
	set = set_paint_controller
var sprite_placer: PBSpritePlacer = null
var particle_placer: PBParticlePlacer = null

var dock_mode: DockMode = DockMode.MATERIAL

var _selected_material: Material = null
var _default_material_path: String = DEFAULT_MATERIAL_PATH
var _project_materials: Array[Material] = []

# UI Nodes - Mode Row
var _btn_mode_mat: Button
var _btn_mode_paint: Button
var _btn_mode_stamp: Button
var _btn_mode_sprite: Button
var _btn_mode_shape: Button
var _btn_mode_particle: Button
var _mode_row: HFlowContainer
## The palette column beside the tools in the bottom panel (side by side);
## empty and hidden in a side dock, where the palette's fold heads each tab's
## accordion instead (_place_palette).
var _palette_box: VBoxContainer
# UI Nodes - Layout
## The one scroll below the mode row: the palette and the tools scroll together.
var _body_scroll: ScrollContainer
## Palette above / tools below (vertical), or side by side in the bottom panel.
var _body: BoxContainer
var _filter_edit: LineEdit
## The palette bar's list-view toggle (for the palette showing).
var _view_toggle: Button
var _btn_add_material: Button
var _btn_rescan: Button
var _horizontal_layout: bool = false
# UI Nodes - Materials Section
## The material palette (every mode but Shapes, each seeing its own set), and
## what each of its items stands for: a Material, or (All Materials, All
## Favorites) a material file's path, loaded when it is used.
var _material_list: PBPaletteList
var _palette_materials: Array = []

## Which materials the Material tab's palette shows (the source menu in the
## palette bar): PoiBuilder's own palette (its project scan) or the items
## favorited in it, or every 3D material file in the project or the Materials
## dock's favorites, listed as that dock lists them (Lost Histories'
## material_palette addon; with no such dock, All Favorites is empty).
enum PaletteSource { POIBUILDER, POIBUILDER_FAVORITES, ALL, ALL_FAVORITES }
const PALETTE_SOURCE_LABELS := ["PoiBuilder Materials", "PoiBuilder Favorites", "All Materials", "All Favorites"]
## Where the Materials dock keeps its favorites (EditorSettings project metadata).
const MATERIALS_DOCK_SECTION := "material_palette"
const MATERIALS_DOCK_FAVORITES := "favorites"
var _palette_source: PaletteSource = PaletteSource.POIBUILDER
var _source_button: MenuButton
## PoiBuilder's favorites: material and texture paths, kept per project.
var _favorites: Array = []
## Material file previews for the All sources, by path (null while coming).
var _previews: Dictionary = {}
## Flat-colour materials' swatches (they have no texture to show).
var _swatches: Dictionary = {}
## The bottom line: what the active mode uses (the brush, the stamp, the armed
## shape, the emitter and the map budget) over the selection. Each mode's
## section had its own label for the first part.
var _status_label: Label
var _mode_status := ""
var _selection_status := ""
var _particle_budget_text := ""
var _particle_over_budget := false
## Mode button -> its tooltip without the how-to (MODE_HELP is appended).
var _mode_tooltips: Dictionary = {}
var _file_dialog: EditorFileDialog

# UI Nodes - Sections Container
var _uv_and_tint_section: VBoxContainer
var _paint_tool_section: VBoxContainer
var _stamp_tool_section: VBoxContainer
var _opt_brush_source: OptionButton
var _btn_brush_color: ColorPickerButton
var _sprite_tool_section: VBoxContainer
var _shape_tool_section: VBoxContainer
var _particle_tool_section: VBoxContainer

# Sprite Tool Controls
var _active_sprite_drop_box: PanelContainer
var _active_sprite_icon: TextureRect
var _active_sprite_label: Label


# Shape Tool Controls
var _shape_list: PBPaletteList
## The palette as the first section of the tab's accordion: its bar and its
## list (the materials, or in Shapes the shapes). One fold, moved to the top
## of the tab showing (or the palette column in the bottom panel), titled for
## the tab, and folded or not per tab.
var _palette_fold: FoldableContainer
const PALETTE_FOLD_TITLES := {
	DockMode.MATERIAL: "Materials", DockMode.PAINT: "Textures", DockMode.STAMP: "Stamps",
	DockMode.SPRITE: "Sprites", DockMode.SHAPE: "Shapes", DockMode.PARTICLE: "Emitters",
}
var _opt_placement_style: OptionButton
var _selected_shape_id: StringName = &"cube"
static var _shape_preview_cache: Dictionary = {}  # StringName shape_id -> ImageTexture

# Particle Tool Controls
# UV Controls
var _btn_x2: Button
var _btn_half: Button
var _btn_reset_uv: Button
var _btn_diagonal: Button
var _spin_tiling_u: Range
var _spin_tiling_v: Range
var _spin_offset_u: Range
var _spin_offset_v: Range
var _spin_angle: Range
var _chk_flip_u: Button
var _chk_flip_v: Button

# Tint Controls
var _color_picker: ColorPickerButton
var _btn_reset_tint: Button
var _spin_face_opacity: Range
var _btn_reset_opacity: Button

# Scrolling Texture (animated UV) Controls
var _spin_scroll_u: Range
var _spin_scroll_v: Range
var _btn_scroll_apply: Button
var _btn_scroll_clear: Button
var _lbl_scroll_speed: Label
var _chk_animate_in_editor: CheckBox

# Paint Tool Controls
var _spin_brush_radius: Range
var _spin_brush_softness: Range
var _spin_brush_opacity: Range
var _chk_erase: Button
var _spin_paint_layer: Range
var _btn_clear_layer: Button
var _btn_optimize_paint: Button = null
var _lbl_optimize_result: Label = null

# Stamp Tool Controls
var _opt_paint_target: OptionButton
var _spin_stamp_scale: Range
var _spin_stamp_rotation: Range
var _spin_stamp_opacity: Range
# Context Menu
var _context_menu: PopupMenu
var _context_material: Material = null

# Flag to prevent recursive updates while syncing from selection
var _syncing: bool = false

# ==============================================================================
# Lifecycle
# ==============================================================================

func _init() -> void:
	name = "PoiBuilder"
	# No hard floor: the content decides (see the size notes at the top).
	custom_minimum_size = Vector2.ZERO
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_load_default_material_setting()

func _ready() -> void:
	_favorites = Array(_load_meta("favorites", []))
	_palette_source = clampi(int(_load_meta("palette_source", PaletteSource.POIBUILDER)), 0, 3) as PaletteSource
	if Engine.is_editor_hint() and EditorInterface.get_resource_filesystem() != null:
		EditorInterface.get_resource_filesystem().filesystem_changed.connect(_on_filesystem_changed)
	visibility_changed.connect(_on_filesystem_changed)
	_build_ui()
	_view_toggle.set_pressed_no_signal(_active_palette().as_list)
	refresh_materials()
	sync_selection()
	_ensure_shape_previews.call_deferred()

func set_editor(val: PBEditor) -> void:
	if editor == val:
		return
	if editor != null and editor.selection != null:
		if editor.selection.selection_changed.is_connected(sync_selection):
			editor.selection.selection_changed.disconnect(sync_selection)
	editor = val
	if editor != null and editor.selection != null:
		if not editor.selection.selection_changed.is_connected(sync_selection):
			editor.selection.selection_changed.connect(sync_selection)
	sync_selection()

func set_paint_controller(val: PBPaintController) -> void:
	if paint_controller == val:
		return
	if paint_controller != null:
		if paint_controller.brush_changed.is_connected(_on_paint_controller_changed):
			paint_controller.brush_changed.disconnect(_on_paint_controller_changed)
		if paint_controller.stamp_changed.is_connected(_on_paint_controller_changed):
			paint_controller.stamp_changed.disconnect(_on_paint_controller_changed)
	paint_controller = val
	if paint_controller != null:
		if not paint_controller.brush_changed.is_connected(_on_paint_controller_changed):
			paint_controller.brush_changed.connect(_on_paint_controller_changed)
		if not paint_controller.stamp_changed.is_connected(_on_paint_controller_changed):
			paint_controller.stamp_changed.connect(_on_paint_controller_changed)
	sync_selection()

func _on_paint_controller_changed() -> void:
	if _syncing or paint_controller == null:
		return
	_syncing = true
	_refresh_paint_widgets()
	_syncing = false

## Mirrors the controller into the panel's widgets. Deliberately NOT inlined in
## the handler: a runtime error here (a widget property that does not exist, a
## null inside a lambda) aborts the enclosing function, so `_syncing` was left
## true forever — and every control in the panel checks that guard, so the whole
## paint panel went silently dead while looking connected.
func _refresh_paint_widgets() -> void:
	if paint_controller == null:
		return
	if _spin_brush_radius != null:
		_spin_brush_radius.value = paint_controller.brush_radius
	if _spin_brush_softness != null:
		_spin_brush_softness.value = paint_controller.brush_softness
	if _spin_brush_opacity != null:
		_spin_brush_opacity.value = paint_controller.brush_opacity
	if _chk_erase != null:
		_chk_erase.button_pressed = paint_controller.erase_mode
	if _spin_paint_layer != null:
		_spin_paint_layer.value = paint_controller.active_layer_idx
		var layer_spin := _spin_paint_layer as EditorSpinSlider
		if layer_spin != null:
			# EditorSpinSlider has no `editable` (that assignment threw, which
			# is what left the paint panel's guard stuck) — it is `read_only`.
			layer_spin.read_only = paint_controller.paint_target != PBPaintController.PaintTarget.SPLAT
	if _opt_paint_target != null:
		_opt_paint_target.selected = int(paint_controller.paint_target)
	# The splat brush writes the palette texture into a layer's mask by
	# definition; the source/colour pickers only drive the DECAL brush. They are
	# disabled (with a tooltip saying why) while "Paint into" is Splat layers —
	# a control that silently does nothing is what made the panel look dead.
	var decal_brush := paint_controller.paint_target == PBPaintController.PaintTarget.DECAL
	if _opt_brush_source != null:
		_opt_brush_source.selected = int(paint_controller.brush_source)
		_opt_brush_source.disabled = not decal_brush
		_opt_brush_source.tooltip_text = "What the decal brush paints: a flat colour (with the picker beside it) or the palette image's pixels." \
				if decal_brush else "Splat layers always paint the palette texture. Set \"Into\" to Decal layer to paint a flat colour or dab the palette image as pixels."
	if _btn_brush_color != null:
		_btn_brush_color.color = paint_controller.brush_color
		_btn_brush_color.disabled = not decal_brush
	if _spin_stamp_scale != null:
		_spin_stamp_scale.value = paint_controller.stamp_scale
	if _spin_stamp_rotation != null:
		_spin_stamp_rotation.value = paint_controller.stamp_rotation
	if _spin_stamp_opacity != null:
		_spin_stamp_opacity.value = paint_controller.stamp_opacity
	_update_tool_labels()

# ==============================================================================
# Settings
# ==============================================================================

func _load_default_material_setting() -> void:
	var settings = EditorInterface.get_editor_settings() if Engine.is_editor_hint() else null
	if settings != null and settings.has_setting(SETTING_DEFAULT_MATERIAL):
		_default_material_path = String(settings.get_setting(SETTING_DEFAULT_MATERIAL))
	else:
		_default_material_path = DEFAULT_MATERIAL_PATH

func _get_material_or_texture_path(mat: Material) -> String:
	if mat == null:
		return ""
	if mat.has_meta("source_texture_path"):
		return str(mat.get_meta("source_texture_path"))
	if mat is StandardMaterial3D and mat.albedo_texture != null and not mat.albedo_texture.resource_path.is_empty():
		return mat.albedo_texture.resource_path
	return mat.resource_path

func _save_default_material_setting(path: String) -> void:
	_default_material_path = path
	var settings = EditorInterface.get_editor_settings() if Engine.is_editor_hint() else null
	if settings != null:
		settings.set_setting(SETTING_DEFAULT_MATERIAL, path)
	PBMeshData.invalidate_default_material()

func get_default_material() -> Material:
	_load_default_material_setting()
	return PBMeshData.load_material_or_texture(_default_material_path)
# ==============================================================================
# UI Construction
# ==============================================================================

func _build_ui() -> void:
	for c in get_children():
		c.queue_free()

	var root_vbox := VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(root_vbox)

	# 1. Mode Selector Segmented Row — a flow (wraps instead of forcing the
	# dock wide) of flat icon-only toggles in one ButtonGroup, like tabs. The
	# tooltip leads with the mode's name.
	var mode_row := HFlowContainer.new()
	mode_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_row = mode_row

	_btn_mode_mat = Button.new()
	_btn_mode_mat.text = "Material & UV"
	_btn_mode_mat.tooltip_text = "Standard material assignment and UV mapping"
	_btn_mode_mat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mode_mat.toggle_mode = true
	_btn_mode_mat.button_pressed = (dock_mode == DockMode.MATERIAL)
	_btn_mode_mat.pressed.connect(func(): _set_dock_mode(DockMode.MATERIAL))
	mode_row.add_child(_btn_mode_mat)

	_btn_mode_paint = Button.new()
	_btn_mode_paint.text = "Texture Paint"
	_btn_mode_paint.tooltip_text = "Paint with brush and alpha masks over splat layers"
	_btn_mode_paint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mode_paint.toggle_mode = true
	_btn_mode_paint.button_pressed = (dock_mode == DockMode.PAINT)
	_btn_mode_paint.pressed.connect(func(): _set_dock_mode(DockMode.PAINT))
	mode_row.add_child(_btn_mode_paint)

	_btn_mode_stamp = Button.new()
	_btn_mode_stamp.text = "Stamp"
	_btn_mode_stamp.tooltip_text = "Paste textures/images anywhere on geometry with live preview, wheel rotate, and ctrl+wheel scale"
	_btn_mode_stamp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mode_stamp.toggle_mode = true
	_btn_mode_stamp.button_pressed = (dock_mode == DockMode.STAMP)
	_btn_mode_stamp.pressed.connect(func(): _set_dock_mode(DockMode.STAMP))
	mode_row.add_child(_btn_mode_stamp)

	_btn_mode_sprite = Button.new()
	_btn_mode_sprite.text = "Sprite"
	_btn_mode_sprite.tooltip_text = "Billboard Sprites: always-armed sprite placement — pick a sprite, then click any surface to place it"
	_btn_mode_sprite.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mode_sprite.toggle_mode = true
	_btn_mode_sprite.button_pressed = (dock_mode == DockMode.SPRITE)
	_btn_mode_sprite.pressed.connect(func(): _set_dock_mode(DockMode.SPRITE))
	mode_row.add_child(_btn_mode_sprite)

	_btn_mode_shape = Button.new()
	_btn_mode_shape.text = "Shapes"
	_btn_mode_shape.tooltip_text = "Shape Placement: always-armed primitive creation — pick a shape, then drag on any surface to draw it"
	_btn_mode_shape.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mode_shape.toggle_mode = true
	_btn_mode_shape.button_pressed = (dock_mode == DockMode.SHAPE)
	_btn_mode_shape.pressed.connect(func(): _set_dock_mode(DockMode.SHAPE))
	mode_row.add_child(_btn_mode_shape)

	_btn_mode_particle = Button.new()
	_btn_mode_particle.text = "Particles"
	_btn_mode_particle.tooltip_text = "Particle Placement: always-armed emitter placement — pick a particle texture, then click any surface to place an emitter (PSP-budget aware)"
	_btn_mode_particle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_mode_particle.toggle_mode = true
	_btn_mode_particle.button_pressed = (dock_mode == DockMode.PARTICLE)
	_btn_mode_particle.pressed.connect(func(): _set_dock_mode(DockMode.PARTICLE))
	mode_row.add_child(_btn_mode_particle)

	# Shapes sits next to Material: both build the level's geometry, the other
	# four decorate it. (The DockMode values keep their order.)
	mode_row.move_child(_btn_mode_shape, 1)

	var mode_group := ButtonGroup.new()
	for entry in [[_btn_mode_mat, "Material", ["StandardMaterial3D", "Material"]],
			[_btn_mode_paint, "Paint", ["Paint", "Edit", "CanvasItem"]],
			[_btn_mode_stamp, "Stamp", ["Decal"]],
			[_btn_mode_sprite, "Sprite", ["Sprite3D"]],
			[_btn_mode_shape, "Shapes", ["BoxMesh", "MeshInstance3D"]],
			[_btn_mode_particle, "Particles", ["GPUParticles3D", "CPUParticles3D"]]]:
		var b: Button = entry[0]
		# The editor's toolbar-button style: flat, but the pressed button keeps
		# a background, which an icon-only tab needs to show it is the current
		# mode (flat = true draws no background, only tints the icon).
		b.theme_type_variation = &"FlatButton"
		b.button_group = mode_group
		b.size_flags_horizontal = Control.SIZE_FILL
		b.icon = _editor_icon(entry[2])
		# The tooltip's first line names the mode. Without editor icons
		# (headless) the caption stays.
		b.text = "" if b.icon != null else String(entry[1])
		b.tooltip_text = "%s\n%s" % [entry[1], b.tooltip_text]
		_mode_tooltips[b] = b.tooltip_text
	_set_mode_help(_btn_mode_paint, MODE_HELP[DockMode.PAINT])
	_set_mode_help(_btn_mode_stamp, MODE_HELP[DockMode.STAMP])
	_set_mode_help(_btn_mode_sprite, MODE_HELP[DockMode.SPRITE])
	_set_mode_help(_btn_mode_particle, MODE_HELP[DockMode.PARTICLE])
	root_vbox.add_child(mode_row)
	root_vbox.add_child(HSeparator.new())

	# 2. The palette bar: filter, source, list view, add, rescan. It heads the
	# palette in the palette's fold (built below).
	var mat_header := HBoxContainer.new()
	mat_header.name = "PaletteHeader"
	_filter_edit = LineEdit.new()
	_filter_edit.name = "PaletteFilter"
	_filter_edit.placeholder_text = "Filter"
	_filter_edit.clear_button_enabled = true
	_filter_edit.right_icon = _editor_icon(["Search"])
	_filter_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter_edit.custom_minimum_size = Vector2(40, 0)
	_filter_edit.tooltip_text = "Show only what has each of these words in its name"
	_filter_edit.text_changed.connect(func(_t: String): _apply_palette_filter())
	mat_header.add_child(_filter_edit)

	_source_button = MenuButton.new()
	_source_button.name = "PaletteSource"
	_source_button.flat = true
	_source_button.focus_mode = Control.FOCUS_NONE
	var source_menu := _source_button.get_popup()
	for i in PALETTE_SOURCE_LABELS.size():
		source_menu.add_radio_check_item(PALETTE_SOURCE_LABELS[i], i)
		if i == PaletteSource.ALL - 1:
			source_menu.add_separator()
	source_menu.id_pressed.connect(func(id: int): set_palette_source(id as PaletteSource))
	mat_header.add_child(_source_button)
	_sync_source_button()

	_view_toggle = _icon_toggle("ListView", ["FileList"], "List", "Show the palette as a list")
	_view_toggle.theme_type_variation = &"FlatButton"
	_view_toggle.focus_mode = Control.FOCUS_NONE
	_view_toggle.toggled.connect(func(on: bool): _active_palette().set_as_list(on))
	mat_header.add_child(_view_toggle)

	_btn_add_material = Button.new()
	_btn_add_material.name = "AddMaterialButton"
	_btn_add_material.flat = true
	_btn_add_material.icon = _editor_icon(["Add"])
	if _btn_add_material.icon == null:
		_btn_add_material.text = "+"
	_btn_add_material.tooltip_text = "Add material or texture from project..."
	_btn_add_material.pressed.connect(_on_add_material_pressed)
	mat_header.add_child(_btn_add_material)

	_btn_rescan = Button.new()
	_btn_rescan.name = "RescanButton"
	_btn_rescan.flat = true
	_btn_rescan.icon = _editor_icon(["Reload"])
	if _btn_rescan.icon == null:
		_btn_rescan.text = "↺"
	_btn_rescan.tooltip_text = "Scan project for materials and textures"
	_btn_rescan.pressed.connect(refresh_materials)
	mat_header.add_child(_btn_rescan)

	# Everything below the mode row scrolls in ONE scroll (user feedback: the
	# material grid and the tools, with the shape palette, each scrolling on
	# their own was "split in a weird way"). The body stacks the palette above
	# the tools in a side dock and puts them side by side in the bottom panel
	# (set_horizontal_layout).
	_body_scroll = ScrollContainer.new()
	_body_scroll.name = "BodyScroll"
	_body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_vbox.add_child(_body_scroll)
	_body = BoxContainer.new()
	_body.name = "Body"
	_body.vertical = not _horizontal_layout
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_scroll.add_child(_body)
	var palette_box := VBoxContainer.new()
	palette_box.name = "MaterialPalette"
	palette_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(palette_box)
	_palette_box = palette_box

	# The palette's fold: the first section of each tab's accordion.
	_palette_fold = FoldableContainer.new()
	_palette_fold.name = "PaletteSection"
	_palette_fold.title = PALETTE_FOLD_TITLES[dock_mode]
	_palette_fold.folding_changed.connect(func(is_folded: bool):
		_save_meta("fold_palette_%d" % dock_mode, is_folded))
	var palette_content := VBoxContainer.new()
	_palette_fold.add_child(palette_content)
	palette_content.add_child(mat_header)

	# The material palette — as tall as its items; the body scroll scrolls it.
	_material_list = PBPaletteList.new()
	_material_list.name = "PaletteList"
	_material_list.set_key("materials")
	_material_list.item_chosen.connect(_on_material_item_chosen)
	_material_list.item_context_requested.connect(func(i: int, at: Vector2):
		var mat := _palette_entry_material(i)
		if mat != null:
			_show_context_menu(mat, at))
	_material_list.drag_provider = _material_drag_data
	_material_list.view_changed.connect(_on_palette_view_changed)
	palette_content.add_child(_material_list)

	var tools_vbox := VBoxContainer.new()
	tools_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(tools_vbox)

	# Each mode's controls carry no heading or help paragraph: the selected tab
	# names the mode, its tooltip holds the how-to (MODE_HELP), and the status
	# line at the bottom says what is active (_refresh_status_line).

	# =========================================================================
	# Section A: Material mode — UV, Tint and Scrolling, each foldable
	# =========================================================================
	_uv_and_tint_section = VBoxContainer.new()
	_uv_and_tint_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools_vbox.add_child(_uv_and_tint_section)

	var uv := _fold(_uv_and_tint_section, "UV", "fold_uv", false)
	var tiling_row := HBoxContainer.new()
	_spin_tiling_u = _spin(0.01, 100.0, 0.01, 1.0, "", "Tiling U")
	_spin_tiling_u.value_changed.connect(func(_v): _on_uv_property_changed())
	tiling_row.add_child(_spin_tiling_u)
	_spin_tiling_v = _spin(0.01, 100.0, 0.01, 1.0, "", "V")
	_spin_tiling_v.value_changed.connect(func(_v): _on_uv_property_changed())
	tiling_row.add_child(_spin_tiling_v)
	uv.add_child(tiling_row)

	var offset_row := HBoxContainer.new()
	_spin_offset_u = _spin(-100.0, 100.0, 0.01, 0.0, "", "Offset U")
	_spin_offset_u.value_changed.connect(func(_v): _on_uv_property_changed())
	offset_row.add_child(_spin_offset_u)
	_spin_offset_v = _spin(-100.0, 100.0, 0.01, 0.0, "", "V")
	_spin_offset_v.value_changed.connect(func(_v): _on_uv_property_changed())
	offset_row.add_child(_spin_offset_v)
	uv.add_child(offset_row)

	var angle_row := HBoxContainer.new()
	_spin_angle = _spin(-360.0, 360.0, 1.0, 0.0, "°", "Angle")
	_spin_angle.value_changed.connect(func(_v): _on_uv_property_changed())
	angle_row.add_child(_spin_angle)
	_chk_flip_u = _icon_toggle("FlipU", ["MirrorX"], "Flip U", "Flip U (mirror the texture horizontally)")
	_chk_flip_u.toggled.connect(func(_b): _on_uv_property_changed())
	angle_row.add_child(_chk_flip_u)
	_chk_flip_v = _icon_toggle("FlipV", ["MirrorY"], "Flip V", "Flip V (mirror the texture vertically)")
	_chk_flip_v.toggled.connect(func(_b): _on_uv_property_changed())
	angle_row.add_child(_chk_flip_v)
	uv.add_child(angle_row)

	var quick_row := HBoxContainer.new()
	_btn_x2 = Button.new()
	_btn_x2.text = "×2"
	_btn_x2.tooltip_text = "Double tiling frequency (x2)"
	_btn_x2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_x2.pressed.connect(func(): _scale_tiling(2.0))
	quick_row.add_child(_btn_x2)
	_btn_half = Button.new()
	_btn_half.text = "÷2"
	_btn_half.tooltip_text = "Half tiling frequency (/2)"
	_btn_half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_half.pressed.connect(func(): _scale_tiling(0.5))
	quick_row.add_child(_btn_half)
	_btn_reset_uv = Button.new()
	_btn_reset_uv.text = "1 m"
	_btn_reset_uv.tooltip_text = "Reset tiling to default 1x1 meter pattern"
	_btn_reset_uv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_reset_uv.pressed.connect(_on_reset_uv_pressed)
	quick_row.add_child(_btn_reset_uv)
	_btn_diagonal = Button.new()
	_btn_diagonal.text = "45°"
	_btn_diagonal.tooltip_text = "45° Diagonal Tiling (√2m): scale texture to grid diagonal (1.414m) at 45° angle, cleanly aligned for triangulated quads"
	_btn_diagonal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_diagonal.pressed.connect(_on_diagonal_pressed)
	quick_row.add_child(_btn_diagonal)
	uv.add_child(quick_row)

	# Face tint and opacity. Opacity is the tint's alpha channel: in Godot it
	# multiplies the texture through vertex_color_use_as_albedo; on PSP the
	# same alpha byte rides the baked vertex colour and modulates the blended
	# pass — but only when the material actually blends, so an opaque material
	# is flipped to TRANSPARENCY_ALPHA (on a copy) the first time a face goes
	# below 100%.
	var tint := _fold(_uv_and_tint_section, "Tint", "fold_tint", false)
	var tint_row := HBoxContainer.new()
	_color_picker = ColorPickerButton.new()
	_color_picker.color = Color.WHITE
	_color_picker.tooltip_text = "Face tint (vertex colour)"
	_color_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color_picker.color_changed.connect(_on_tint_changed)
	tint_row.add_child(_color_picker)
	_btn_reset_tint = _icon_button("ResetTint", ["Reload"], "↺", "Reset face tint to white")
	_btn_reset_tint.pressed.connect(func():
		_color_picker.color = Color.WHITE
		_on_tint_changed(Color.WHITE)
	)
	tint_row.add_child(_btn_reset_tint)
	_spin_face_opacity = _spin(0.0, 1.0, 0.01, 1.0, "", "Opacity")
	_spin_face_opacity.tooltip_text = "Opacity of the selected faces (vertex alpha). Below 1 the face blends over what is behind it — on PSP that is a blended fill, so keep big soft surfaces deliberate."
	_spin_face_opacity.value_changed.connect(_on_face_opacity_changed)
	tint_row.add_child(_spin_face_opacity)
	_btn_reset_opacity = _icon_button("ResetOpacity", ["Reload"], "↺", "Back to fully opaque (alpha 1.0). The material keeps its blend mode.")
	_btn_reset_opacity.pressed.connect(func():
		_spin_face_opacity.set_value_no_signal(1.0)
		_on_face_opacity_changed(1.0)
	)
	tint_row.add_child(_btn_reset_opacity)
	tint.add_child(tint_row)

	# Scrolling Texture (animated UV): the animation a retro engine can play
	# without a shader or a texture flipbook. It is a MATERIAL property — the
	# unit the retro exporters split meshes by — so applying it to a face whose
	# material is shared with faces outside the selection duplicates the
	# material rather than animating them too.
	var scrolling := _fold(_uv_and_tint_section, "Scrolling", "fold_scrolling", true)
	var speed_row := HBoxContainer.new()
	_spin_scroll_u = _spin(-8.0, 8.0, 0.01, 0.0, "", "Speed U")
	_spin_scroll_u.tooltip_text = "Horizontal scroll in texture repeats per second (negative = leftwards)"
	_spin_scroll_u.value_changed.connect(func(_v): _refresh_scroll_label_from_selection())
	speed_row.add_child(_spin_scroll_u)
	_spin_scroll_v = _spin(-8.0, 8.0, 0.01, 0.0, "", "V")
	_spin_scroll_v.tooltip_text = "Vertical scroll in texture repeats per second (negative = downwards on a wall)"
	_spin_scroll_v.value_changed.connect(func(_v): _refresh_scroll_label_from_selection())
	speed_row.add_child(_spin_scroll_v)
	scrolling.add_child(speed_row)

	_lbl_scroll_speed = Label.new()
	_lbl_scroll_speed.add_theme_color_override("font_color", Color(0.6, 0.75, 0.85))
	_lbl_scroll_speed.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scrolling.add_child(_lbl_scroll_speed)

	var scroll_row := HBoxContainer.new()
	_btn_scroll_apply = Button.new()
	_btn_scroll_apply.text = "Apply"
	_btn_scroll_apply.tooltip_text = "Animate the selected faces' texture at this speed. Exported maps (and the PSP demo) scroll it live; the texture is kept out of the tile atlases so it can wrap."
	_btn_scroll_apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_scroll_apply.pressed.connect(_on_scroll_apply_pressed)
	scroll_row.add_child(_btn_scroll_apply)
	_btn_scroll_clear = Button.new()
	_btn_scroll_clear.text = "Clear"
	_btn_scroll_clear.tooltip_text = "Stop animating the selected faces' texture"
	_btn_scroll_clear.pressed.connect(_on_scroll_clear_pressed)
	scroll_row.add_child(_btn_scroll_clear)
	scrolling.add_child(scroll_row)

	_chk_animate_in_editor = CheckBox.new()
	_chk_animate_in_editor.text = "Animate in Viewport"
	_chk_animate_in_editor.tooltip_text = "When enabled, scrolling textures animate live in the 3D editor viewport while editing."
	_chk_animate_in_editor.button_pressed = plugin.animate_scrolling_textures if plugin != null else true
	_chk_animate_in_editor.toggled.connect(_on_animate_in_editor_toggled)
	scrolling.add_child(_chk_animate_in_editor)

	# =========================================================================
	# Section B: Paint mode
	# =========================================================================
	_paint_tool_section = VBoxContainer.new()
	_paint_tool_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_tool_section.visible = false
	tools_vbox.add_child(_paint_tool_section)

	var brush_box := _fold(_paint_tool_section, "Brush", "fold_brush", false)
	var into_row := HBoxContainer.new()
	into_row.add_child(_make_label("Into"))
	_opt_paint_target = OptionButton.new()
	_opt_paint_target.name = "PaintTargetSelector"
	_opt_paint_target.add_item("Splat layers", PBPaintController.PaintTarget.SPLAT)
	_opt_paint_target.add_item("Decal layer", PBPaintController.PaintTarget.DECAL)
	_opt_paint_target.tooltip_text = "Splat layers blend the palette texture into a layer's alpha mask. Decal layer paints the palette texture as pixels (1:1 with the surface), the same layer stamps paste into — erase here to rub parts of a stamp out."
	_opt_paint_target.item_selected.connect(func(idx: int):
		if paint_controller != null and not _syncing:
			paint_controller.paint_target = idx as PBPaintController.PaintTarget
	)
	into_row.add_child(_opt_paint_target)
	# (The layer spinner once went into a label/value grid with no label,
	# landing in the label column and shifting every row after it.)
	_spin_paint_layer = _spin(1, 8, 1, 1, "", "Layer")
	_spin_paint_layer.tooltip_text = "The splat layer the brush paints (1-8)"
	_spin_paint_layer.size_flags_horizontal = Control.SIZE_FILL
	_spin_paint_layer.custom_minimum_size = Vector2(90, 0) * PBIcons.editor_scale()
	_spin_paint_layer.value_changed.connect(func(v):
		if paint_controller != null and not _syncing:
			paint_controller.active_layer_idx = int(v)
	)
	into_row.add_child(_spin_paint_layer)
	brush_box.add_child(into_row)

	var brush_row := HBoxContainer.new()
	brush_row.add_child(_make_label("Brush"))
	_opt_brush_source = OptionButton.new()
	_opt_brush_source.name = "BrushSourceSelector"
	_opt_brush_source.add_item("Color", PBPaintController.BrushSource.COLOR)
	_opt_brush_source.add_item("Palette image", PBPaintController.BrushSource.IMAGE)
	_opt_brush_source.tooltip_text = "What the decal brush paints: a flat colour (with the picker beside it) or the palette image's pixels."
	_opt_brush_source.item_selected.connect(func(idx: int):
		if paint_controller != null and not _syncing:
			paint_controller.brush_source = idx as PBPaintController.BrushSource
	)
	brush_row.add_child(_opt_brush_source)
	_btn_brush_color = ColorPickerButton.new()
	_btn_brush_color.name = "BrushColorPicker"
	_btn_brush_color.edit_alpha = true
	_btn_brush_color.custom_minimum_size = Vector2(56, 0) * PBIcons.editor_scale()
	_btn_brush_color.tooltip_text = "The decal brush's colour"
	_btn_brush_color.color_changed.connect(func(c: Color):
		if paint_controller != null and not _syncing:
			paint_controller.brush_color = c
	)
	brush_row.add_child(_btn_brush_color)
	brush_box.add_child(brush_row)

	var radius_row := HBoxContainer.new()
	_spin_brush_radius = _spin(0.02, 10.0, 0.01, 0.5, "m", "Radius")
	_spin_brush_radius.value_changed.connect(func(v):
		if paint_controller != null and not _syncing:
			paint_controller.brush_radius = v
	)
	radius_row.add_child(_spin_brush_radius)
	_spin_brush_softness = _spin(0.0, 1.0, 0.005, 0.5, "", "Softness")
	_spin_brush_softness.value_changed.connect(func(v):
		if paint_controller != null and not _syncing:
			paint_controller.brush_softness = v
	)
	radius_row.add_child(_spin_brush_softness)
	brush_box.add_child(radius_row)

	var opacity_row := HBoxContainer.new()
	_spin_brush_opacity = _spin(0.01, 1.0, 0.005, 1.0, "", "Opacity")
	_spin_brush_opacity.value_changed.connect(func(v):
		if paint_controller != null and not _syncing:
			paint_controller.brush_opacity = v
	)
	opacity_row.add_child(_spin_brush_opacity)
	_chk_erase = _icon_toggle("Erase", ["Eraser", "Remove"], "Erase", "Erase (subtract): the brush removes up to the Opacity amount per stroke on the active layer mask")
	_chk_erase.toggled.connect(func(b):
		if paint_controller != null and not _syncing:
			paint_controller.erase_mode = b
	)
	opacity_row.add_child(_chk_erase)
	_btn_clear_layer = _icon_button("ClearLayer", ["Clear"], "Clear", "Clear Layer: clears the alpha mask for the current layer on the selected face")
	_btn_clear_layer.pressed.connect(_on_clear_layer_pressed)
	opacity_row.add_child(_btn_clear_layer)
	_btn_optimize_paint = _icon_button("OptimizePaint", ["Tools"], "Optimize", "Optimize Paint: shrinks the selected meshes' oversized splat masks (older versions painted them at up to 2048x2048) to the current live size: faster painting, smaller scenes. Fine detail below the new texel size is lost — undo brings it back.")
	_btn_optimize_paint.pressed.connect(_on_optimize_paint_pressed)
	opacity_row.add_child(_btn_optimize_paint)
	brush_box.add_child(opacity_row)
	# The result readout ("3 mask(s): 4.0 MB -> 0.1 MB") wraps on its own
	# line: in the button's row it set the whole dock's minimum width.
	_lbl_optimize_result = Label.new()
	_lbl_optimize_result.add_theme_color_override("font_color", Color(0.65, 0.75, 0.85))
	_lbl_optimize_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brush_box.add_child(_lbl_optimize_result)

	# =========================================================================
	# Section C: Stamp mode
	# =========================================================================
	_stamp_tool_section = VBoxContainer.new()
	_stamp_tool_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stamp_tool_section.visible = false
	tools_vbox.add_child(_stamp_tool_section)

	var stamp_box := _fold(_stamp_tool_section, "Stamp", "fold_stamp", false)
	var stamp_scale_row := HBoxContainer.new()
	var btn_scale_dn := Button.new()
	btn_scale_dn.text = "-"
	btn_scale_dn.tooltip_text = "Scale Down"
	btn_scale_dn.pressed.connect(func():
		if paint_controller != null:
			paint_controller.stamp_scale = clampf(paint_controller.stamp_scale / 1.1, 0.05, 50.0)
	)
	stamp_scale_row.add_child(btn_scale_dn)
	_spin_stamp_scale = _spin(0.05, 50.0, 0.01, 1.0, "m", "Width")
	_spin_stamp_scale.value_changed.connect(func(v):
		if paint_controller != null and not _syncing:
			paint_controller.stamp_scale = v
	)
	stamp_scale_row.add_child(_spin_stamp_scale)
	var btn_scale_up := Button.new()
	btn_scale_up.text = "+"
	btn_scale_up.tooltip_text = "Scale Up"
	btn_scale_up.pressed.connect(func():
		if paint_controller != null:
			paint_controller.stamp_scale = clampf(paint_controller.stamp_scale * 1.1, 0.05, 50.0)
	)
	stamp_scale_row.add_child(btn_scale_up)
	stamp_box.add_child(stamp_scale_row)

	var stamp_rot_row := HBoxContainer.new()
	var btn_rot_ccw := Button.new()
	btn_rot_ccw.text = "↺"
	btn_rot_ccw.tooltip_text = "Rotate CCW -15°"
	btn_rot_ccw.pressed.connect(func():
		if paint_controller != null:
			paint_controller.stamp_rotation = wrapf(paint_controller.stamp_rotation - 15.0, 0.0, 360.0)
	)
	stamp_rot_row.add_child(btn_rot_ccw)
	_spin_stamp_rotation = _spin(0.0, 360.0, 1.0, 0.0, "°", "Rotation")
	_spin_stamp_rotation.value_changed.connect(func(v):
		if paint_controller != null and not _syncing:
			paint_controller.stamp_rotation = v
	)
	stamp_rot_row.add_child(_spin_stamp_rotation)
	var btn_rot_cw := Button.new()
	btn_rot_cw.text = "↻"
	btn_rot_cw.tooltip_text = "Rotate CW +15°"
	btn_rot_cw.pressed.connect(func():
		if paint_controller != null:
			paint_controller.stamp_rotation = wrapf(paint_controller.stamp_rotation + 15.0, 0.0, 360.0)
	)
	stamp_rot_row.add_child(btn_rot_cw)
	stamp_box.add_child(stamp_rot_row)

	_spin_stamp_opacity = _spin(0.01, 1.0, 0.005, 1.0, "", "Opacity")
	_spin_stamp_opacity.value_changed.connect(func(v):
		if paint_controller != null and not _syncing:
			paint_controller.stamp_opacity = v
	)
	stamp_box.add_child(_spin_stamp_opacity)

	var stamp_actions := HBoxContainer.new()
	var btn_clear_stamps := Button.new()
	btn_clear_stamps.text = "Clear Decals"
	btn_clear_stamps.tooltip_text = "Erases every stamp and painted decal pixel on the active mesh's decal layers (undoable)"
	btn_clear_stamps.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_clear_stamps.pressed.connect(_on_clear_all_stamps_pressed)
	stamp_actions.add_child(btn_clear_stamps)
	# Stamps and the brush write into the SAME pixels, so the erase path lives
	# in the Paint tab — hand the user straight to it instead of describing it.
	var btn_erase_hint := Button.new()
	btn_erase_hint.name = "OpenDecalBrushButton"
	btn_erase_hint.text = "Decal Brush"
	btn_erase_hint.tooltip_text = "Switches to the Paint tab with the brush pointed at the Decal layer: paint the brush colour, dab the palette image, or erase parts of a stamp."
	btn_erase_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_erase_hint.pressed.connect(_on_open_decal_brush_pressed)
	stamp_actions.add_child(btn_erase_hint)
	stamp_box.add_child(stamp_actions)

	# =========================================================================
	# Section D: Sprite mode — the drop box shows the active sprite
	# =========================================================================
	_sprite_tool_section = VBoxContainer.new()
	_sprite_tool_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sprite_tool_section.visible = false
	tools_vbox.add_child(_sprite_tool_section)

	var ed_scale := PBIcons.editor_scale()
	_active_sprite_drop_box = PBSpriteDropBox.new()
	_active_sprite_drop_box.dock = self
	_active_sprite_drop_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_active_sprite_drop_box.custom_minimum_size = Vector2(0, 52) * ed_scale
	_active_sprite_drop_box.tooltip_text = "The active sprite. Drop an image here from the FileSystem dock, or click a palette item."
	var db_style := StyleBoxFlat.new()
	db_style.bg_color = Color(0.12, 0.15, 0.20, 0.95)
	db_style.set_corner_radius_all(roundi(6 * ed_scale))
	db_style.set_border_width_all(1)
	db_style.border_color = Color(0.2, 0.85, 1.0, 0.7)
	db_style.content_margin_left = 8 * ed_scale
	db_style.content_margin_right = 8 * ed_scale
	db_style.content_margin_top = 4 * ed_scale
	db_style.content_margin_bottom = 4 * ed_scale
	_active_sprite_drop_box.add_theme_stylebox_override("panel", db_style)

	var db_hbox := HBoxContainer.new()
	db_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	db_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_active_sprite_drop_box.add_child(db_hbox)

	_active_sprite_icon = TextureRect.new()
	_active_sprite_icon.custom_minimum_size = Vector2(44, 44) * ed_scale
	_active_sprite_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_active_sprite_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_active_sprite_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	db_hbox.add_child(_active_sprite_icon)

	# The editor's own text size (it was a fixed 12 px, tiny at 175 %).
	_active_sprite_label = Label.new()
	_active_sprite_label.text = "Drop an image or click a palette item"
	_active_sprite_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.2))
	_active_sprite_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_active_sprite_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_active_sprite_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_active_sprite_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	db_hbox.add_child(_active_sprite_label)

	_fold(_sprite_tool_section, "Active Sprite", "fold_active_sprite", false).add_child(_active_sprite_drop_box)

	# =========================================================================
	# Section E: Shapes mode
	# =========================================================================
	_shape_tool_section = VBoxContainer.new()
	_shape_tool_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shape_tool_section.visible = false
	tools_vbox.add_child(_shape_tool_section)

	# As tall as its items, like the material palette (no scroll of its own).
	_shape_list = PBPaletteList.new()
	_shape_list.name = "ShapeList"
	_shape_list.set_key("shapes")
	_shape_list.item_chosen.connect(func(i: int):
		var ids := _filtered_shape_ids()
		if i >= 0 and i < ids.size():
			_select_shape(ids[i]))
	_shape_list.view_changed.connect(_on_palette_view_changed)
	_shape_list.visible = false
	palette_content.add_child(_shape_list)
	_populate_shape_palette()

	# How the base is drawn — the same value as Editor Settings >
	# PoiBuilder > Creation > Placement Style (the plugin owns the setting).
	# (No "Placement" label: the section's title says it.)
	var placement_row := HBoxContainer.new()
	_opt_placement_style = OptionButton.new()
	_opt_placement_style.name = "PlacementStyleSelector"
	_opt_placement_style.add_item("Drag Base", PBShapeCreator.PlacementStyle.DRAG)
	_opt_placement_style.add_item("Edge First", PBShapeCreator.PlacementStyle.EDGE)
	_opt_placement_style.tooltip_text = "Drag Base (ProBuilder): drag the base rectangle, then move to set the height.\nEdge First (GoBuild): click a start point, click the end of the first edge (any angle — it sets the shape's rotation), pull out the depth and click, then the height and click.\nAlso in Editor Settings > PoiBuilder > Creation."
	_opt_placement_style.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_placement_style.item_selected.connect(func(idx: int):
		_refresh_shape_hint()
		if plugin != null and plugin.has_method("set_placement_style") and not _syncing:
			plugin.set_placement_style(_opt_placement_style.get_item_id(idx))
	)
	placement_row.add_child(_opt_placement_style)
	_fold(_shape_tool_section, "Placement", "fold_placement", false).add_child(placement_row)
	if plugin != null and plugin.get("shape_creator") != null:
		_opt_placement_style.select(_opt_placement_style.get_item_index(int(plugin.shape_creator.placement_style)))

	_refresh_shape_hint()

	# =========================================================================
	# Section F: Particles mode — the active emitter and the map budget are
	# in the status line
	# =========================================================================
	_particle_tool_section = VBoxContainer.new()
	_particle_tool_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_particle_tool_section.visible = false
	tools_vbox.add_child(_particle_tool_section)

	# Status / Selection feedback
	_status_label = Label.new()
	_status_label.name = "StatusLine"
	_status_label.text = "Select a face to edit UVs / Material"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	root_vbox.add_child(_status_label)

	# Context Menu for right click on materials
	_context_menu = PopupMenu.new()
	_context_menu.id_pressed.connect(_on_context_menu_id_pressed)
	add_child(_context_menu)

	# The paint panel's widgets open in the controller's state (the brush
	# source row starts disabled: Splat layers is the default target and it
	# always paints the palette texture).
	_refresh_paint_widgets()
	_make_shrinkable(tools_vbox)
	_make_shrinkable(mat_header)
	_place_palette()

# ==============================================================================
# Mode Management
# ==============================================================================

## Public entry so the plugin (hotkeys, the old toolbar path) can drive the
## tab; emits dock_mode_changed through the same path as a click.
func set_dock_mode(new_mode: DockMode) -> void:
	_set_dock_mode(new_mode)

func _set_dock_mode(new_mode: DockMode) -> void:
	dock_mode = new_mode
	_btn_mode_mat.button_pressed = (dock_mode == DockMode.MATERIAL)
	_btn_mode_paint.button_pressed = (dock_mode == DockMode.PAINT)
	_btn_mode_stamp.button_pressed = (dock_mode == DockMode.STAMP)
	_btn_mode_sprite.button_pressed = (dock_mode == DockMode.SPRITE)
	_btn_mode_shape.button_pressed = (dock_mode == DockMode.SHAPE)
	_btn_mode_particle.button_pressed = (dock_mode == DockMode.PARTICLE)

	_uv_and_tint_section.visible = (dock_mode == DockMode.MATERIAL)
	_paint_tool_section.visible = (dock_mode == DockMode.PAINT)
	_stamp_tool_section.visible = (dock_mode == DockMode.STAMP)
	_sprite_tool_section.visible = (dock_mode == DockMode.SPRITE)
	_shape_tool_section.visible = (dock_mode == DockMode.SHAPE)
	_material_list.visible = dock_mode != DockMode.SHAPE
	_shape_list.visible = dock_mode == DockMode.SHAPE
	_place_palette()
	_btn_add_material.visible = dock_mode != DockMode.SHAPE
	_source_button.visible = dock_mode == DockMode.MATERIAL
	_btn_rescan.visible = dock_mode != DockMode.SHAPE
	_view_toggle.set_pressed_no_signal(_active_palette().as_list)
	_particle_tool_section.visible = (dock_mode == DockMode.PARTICLE)

	if paint_controller != null:
		match dock_mode:
			DockMode.MATERIAL, DockMode.SHAPE, DockMode.PARTICLE:
				paint_controller.set_mode(PBPaintController.Mode.NONE)
			DockMode.PAINT:
				paint_controller.set_mode(PBPaintController.Mode.PAINT)
				if paint_controller.paint_texture == null:
					_select_first_classified("texture", _select_paint_material)
			DockMode.STAMP:
				paint_controller.set_mode(PBPaintController.Mode.STAMP)
				if paint_controller.stamp_texture == null:
					_select_first_classified("stamp", _select_stamp_material)
			DockMode.SPRITE:
				paint_controller.set_mode(PBPaintController.Mode.NONE)
				if sprite_placer != null and sprite_placer.last_texture == null:
					_select_first_classified("sprite", _select_sprite_material)
	if dock_mode == DockMode.PARTICLE and particle_placer != null and particle_placer.last_texture == null:
		_auto_select_particle()
	_rebuild_material_grid()
	_sync_shape_palette_selection()
	_update_tool_labels()
	_refresh_particle_labels()
	sync_selection()
	dock_mode_changed.emit(new_mode)

## What the active mode is using, for the status line ("Paint:
## waterfall_core.png (Layer 1)" and the like were labels in each section).
func _update_tool_labels() -> void:
	_mode_status = ""
	match dock_mode:
		DockMode.PAINT:
			if paint_controller == null:
				pass
			elif paint_controller.paint_target == PBPaintController.PaintTarget.DECAL \
					and paint_controller.brush_source == PBPaintController.BrushSource.COLOR:
				_mode_status = "Decal brush · colour #%s" % paint_controller.brush_color.to_html(false)
			elif paint_controller.paint_texture != null:
				_mode_status = "Brush · %s · layer %d" % [_file_name(paint_controller.paint_texture), paint_controller.active_layer_idx]
			else:
				_mode_status = "Pick a palette item to paint with"
		DockMode.STAMP:
			if paint_controller != null and paint_controller.stamp_texture != null:
				_mode_status = "Stamp · %s · %.2f m wide, %d°" % [_file_name(paint_controller.stamp_texture),
					paint_controller.stamp_scale, int(paint_controller.stamp_rotation)]
			else:
				_mode_status = "Pick a palette item to stamp"
		DockMode.SPRITE:
			if sprite_placer != null and sprite_placer.last_texture != null:
				var tex := sprite_placer.last_texture
				_mode_status = "Sprite · %s (%dx%d)" % [_file_name(tex), tex.get_width(), tex.get_height()]
			else:
				_mode_status = "Pick a palette item or drop an image"
		DockMode.SHAPE:
			var edge := _opt_placement_style != null \
				and _opt_placement_style.get_selected_id() == PBShapeCreator.PlacementStyle.EDGE
			_mode_status = "%s · %s" % [String(_selected_shape_id).capitalize(),
				"click a start point, then the first edge's end" if edge else "drag a base on any surface"]
		DockMode.PARTICLE:
			if particle_placer != null and particle_placer.last_texture != null:
				_mode_status = "Emitter · %s%s" % [_file_name(particle_placer.last_texture),
					" (additive)" if float(particle_placer.last_values.get("additive", 1.0)) > 0.5 else " (blended)"]
			else:
				_mode_status = "Pick a particle texture"
			if not _particle_budget_text.is_empty():
				_mode_status += "\n" + _particle_budget_text

	# The sprite drop box shows the active sprite itself.
	if _active_sprite_label != null:
		if sprite_placer != null and sprite_placer.last_texture != null:
			var tex := sprite_placer.last_texture
			_active_sprite_label.text = "%s (%dx%d)" % [tex.resource_path.get_file(), tex.get_width(), tex.get_height()]
			if _active_sprite_icon != null:
				_active_sprite_icon.texture = tex
		else:
			_active_sprite_label.text = "Drop an image or click a palette item"
	_refresh_status_line()

static func _file_name(tex: Texture2D) -> String:
	var file := tex.resource_path.get_file()
	return file if not file.is_empty() else "Texture"

## The status line: the mode's line(s), then the selection. Orange while the
## map is over its particle budget.
func _refresh_status_line() -> void:
	if _status_label == null:
		return
	var lines: PackedStringArray = []
	if not _mode_status.is_empty():
		lines.append(_mode_status)
	if not _selection_status.is_empty():
		lines.append(_selection_status)
	_status_label.text = "\n".join(lines)
	var warn := dock_mode == DockMode.PARTICLE and _particle_over_budget
	_status_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.3) if warn else Color(0.7, 0.7, 0.7))

## A mode tab's tooltip: its name and summary, then how the mode works.
func _set_mode_help(button: Button, help: String) -> void:
	if button == null or not _mode_tooltips.has(button):
		return
	button.tooltip_text = "%s\n\n%s" % [_mode_tooltips[button], help]


# ==============================================================================
# Shape palette (SHAPE tab) — always-armed primitive placement
# ==============================================================================

## Every drag-creatable primitive EXCEPT sprite (the Sprite tab owns it) and
## ngon (the toolbar's N-Gon draw tool). Order follows PBShapeFactory.
## Mirrors the placement style (Editor Settings or the plugin) into the
## Shapes tab selector without writing it back.
func sync_placement_style(style: int) -> void:
	if _opt_placement_style == null:
		return
	_syncing = true
	_opt_placement_style.select(_opt_placement_style.get_item_index(style))
	_syncing = false
	_refresh_shape_hint()

## How shape placement works, in the Shapes tab's tooltip (it was a paragraph
## under the controls); it follows the placement style.
func _refresh_shape_hint() -> void:
	var edge := _opt_placement_style != null \
		and _opt_placement_style.get_selected_id() == PBShapeCreator.PlacementStyle.EDGE
	var how := "• Click a start point, then click the end of the first edge — any angle; it sets the shape's rotation. Pull out the depth and click (Shift: square), then the height and click.\n" if edge \
		else "• Drag on any surface to draw the shape's base, move to set its height, click to confirm.\n"
	_set_mode_help(_btn_mode_shape, "Placement (always armed with the selected shape):\n" + how \
		+ "• The selected shape stays armed — keep placing, or pick another shape to switch.\n" \
		+ "• Esc cancels the current placement. Click the Material tab to leave shape mode.")
	_update_tool_labels()

static func shape_palette_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in PBShapeFactory.get_shape_ids():
		if id == &"sprite" or id == &"ngon":
			continue
		out.append(id)
	return out

## The palette ids the filter keeps, in palette order (the shape list's items).
func _filtered_shape_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for shape_id in shape_palette_ids():
		if _palette_filter_matches(String(shape_id).capitalize()):
			out.append(shape_id)
	return out

func _populate_shape_palette() -> void:
	if _shape_list == null:
		return
	_shape_list.clear()
	for shape_id in _filtered_shape_ids():
		var label := String(shape_id).capitalize()
		var preview: Texture2D = _shape_preview_cache.get(shape_id)
		var index := _shape_list.add_item(label, preview if preview != null else _editor_icon(["MeshInstance3D"]))
		_shape_list.set_item_metadata(index, shape_id)
		_shape_list.set_item_tooltip(index, "%s\nSelect, then drag on any surface to create" % label)
	_sync_shape_palette_selection()

## Each shape gets its OWN bright, high-saturation color (golden-angle hue
## walk) so their previews are distinguishable at a glance.
static func _shape_palette_color(idx: int, count: int) -> Color:
	var hue := fmod(float(idx) * 0.618, 1.0)
	return Color.from_hsv(hue, 0.85, 1.0)

func _select_shape(shape_id: StringName) -> void:
	_selected_shape_id = shape_id
	_sync_shape_palette_selection()
	_update_tool_labels()   # the status line names the armed shape
	if plugin != null and plugin.has_method("_on_shape_palette_selected"):
		plugin._on_shape_palette_selected(shape_id)

## Selects the armed shape's item (the list's own highlight marks it).
func _sync_shape_palette_selection() -> void:
	if _shape_list == null:
		return
	_shape_list.deselect_all()
	for i in _shape_list.item_count:
		if _shape_list.get_item_metadata(i) == _selected_shape_id:
			_shape_list.select(i)

## Kick off one-time preview rendering (editor session cache, shared across
## dock instances). Called deferred from _build_ui; harmless headless.
func _ensure_shape_previews() -> void:
	if not is_inside_tree() or not Engine.is_editor_hint():
		return
	var missing: Array[StringName] = []
	for shape_id in shape_palette_ids():
		if not _shape_preview_cache.has(shape_id):
			var saved := _load_shape_preview(shape_id)
			if saved != null:
				_shape_preview_cache[shape_id] = saved
			else:
				missing.append(shape_id)
	if missing.is_empty():
		_apply_shape_previews()
		return
	_render_shape_previews(missing)

## Rendered previews are kept on disk (.godot/editor) per plugin version, so
## a restart shows them without building each shape and reading it back from
## the GPU (~180 ms over the first frames of every editor start).
func _shape_preview_dir() -> String:
	var paths := EditorInterface.get_editor_paths()
	if paths == null:
		return ""
	return paths.get_project_settings_dir().path_join("poibuilder_shape_previews") \
			.path_join(PBEditor.PLUGIN_VERSION.validate_filename())

func _load_shape_preview(shape_id: StringName) -> Texture2D:
	var dir := _shape_preview_dir()
	if dir.is_empty():
		return null
	var path := dir.path_join("%s.png" % shape_id)
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)

## Saves a rendered preview; the first save of a new plugin version removes
## the previous versions' folders. Headless runs (imports, tests) render
## nothing real, and must not leave blank previews for the editor to load.
func _save_shape_preview(shape_id: StringName, img: Image) -> void:
	var dir := _shape_preview_dir()
	if dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	if not DirAccess.dir_exists_absolute(dir):
		var root := dir.get_base_dir()
		var old := DirAccess.open(root)
		if old != null:
			for version in old.get_directories():
				var old_dir := root.path_join(version)
				for f in DirAccess.get_files_at(old_dir):
					DirAccess.remove_absolute(old_dir.path_join(f))
				DirAccess.remove_absolute(old_dir)
		DirAccess.make_dir_recursive_absolute(dir)
	img.save_png(dir.path_join("%s.png" % shape_id))

## Renders each palette shape once into a small SubViewport as a flat
## silhouette in the shape's own bright color (transparent background).
func _render_shape_previews(shape_ids: Array[StringName]) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(96, 96)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.own_world_3d = true
	add_child(vp)

	var world_root := Node3D.new()
	vp.add_child(world_root)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.current = true
	world_root.add_child(cam)
	var light := DirectionalLight3D.new()
	light.basis = Basis.looking_at(Vector3(-0.5, -0.8, -0.4).normalized(), Vector3.UP)
	world_root.add_child(light)

	var ids := shape_palette_ids()
	for shape_id in shape_ids:
		# Color index must match the shape's index in the FULL palette order,
		# not the missing-subset order, or the previews' colors drift.
		var color := _shape_palette_color(ids.find(shape_id), ids.size())
		var data: PBMeshData = PBShapeFactory.create_shape(shape_id, Vector3.ONE)
		if data == null:
			continue
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.mesh = data.to_array_mesh()
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat.albedo_color = color
		mat.roughness = 0.6
		mesh_instance.material_override = mat
		world_root.add_child(mesh_instance)

		# Frame the shape: isometric-ish orbit, orthographic tight to the AABB.
		var aabb := mesh_instance.mesh.get_aabb()
		var center := aabb.get_center()
		var extent := maxf(0.001, aabb.get_longest_axis_size() * 0.72)
		var cam_pos := center + Vector3(1.0, 0.85, 1.0).normalized() * extent * 3.0
		cam.position = cam_pos
		cam.look_at(center, Vector3.UP)
		cam.size = extent * 2.0

		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		if img != null and not img.is_empty():
			var tex := ImageTexture.create_from_image(img)
			_shape_preview_cache[shape_id] = tex
			_save_shape_preview(shape_id, img)
		world_root.remove_child(mesh_instance)
		mesh_instance.queue_free()

	vp.queue_free()
	_apply_shape_previews()

func _apply_shape_previews() -> void:
	if _shape_list == null:
		return
	for i in _shape_list.item_count:
		var preview: Texture2D = _shape_preview_cache.get(_shape_list.get_item_metadata(i))
		if preview != null:
			_shape_list.set_item_icon(i, preview)

func _select_paint_material(mat: Material) -> void:
	if mat == null or paint_controller == null:
		return
	var tex := _extract_texture(mat)
	if tex != null:
		paint_controller.set_paint_texture_and_update_layer(tex)
		_update_tool_labels()
		_rebuild_material_grid()
		if plugin != null and plugin.logger != null:
			plugin.logger.info("paint", "Selected paint texture: %s" % tex.resource_path.get_file())

func _select_stamp_material(mat: Material) -> void:
	if mat == null or paint_controller == null:
		return
	var tex := _extract_texture(mat)
	if tex != null:
		paint_controller.stamp_texture = tex
		_update_tool_labels()
		_rebuild_material_grid()
		if plugin != null and plugin.logger != null:
			plugin.logger.info("stamp", "Selected stamp texture: %s" % tex.resource_path.get_file())


func set_active_sprite_texture(tex: Texture2D) -> void:
	if tex == null:
		return
	if sprite_placer != null:
		sprite_placer.last_texture = tex
		sprite_placer.selected_texture = tex

	if _active_sprite_icon != null:
		_active_sprite_icon.texture = tex
	if _active_sprite_label != null:
		var fn := tex.resource_path.get_file()
		_active_sprite_label.text = "%s (%dx%d)" % [fn, tex.get_width(), tex.get_height()]

	var dims := PBSpritePlacer.compute_texture_dimensions(tex, 1.5)
	if sprite_placer != null:
		sprite_placer.base_width = dims.x
		sprite_placer.base_height = dims.y


	_rebuild_material_grid()
	if plugin != null and plugin.logger != null:
		plugin.logger.info("sprite", "Selected billboard sprite texture: %s" % tex.resource_path.get_file())

func _select_sprite_material(mat: Material) -> void:
	if mat == null:
		return
	var tex := _extract_texture(mat)
	if tex != null:
		set_active_sprite_texture(tex)

## Picks a palette card as the emitter texture: the preset (additive fire,
## blended mist, cheap glow) derives from the texture name via
## PBParticleParams, so the card click is the whole authoring step.
func _select_particle_material(mat: Material) -> void:
	if mat == null:
		return
	var tex := _extract_texture(mat)
	if tex == null:
		return
	if particle_placer != null:
		var path := str(mat.get_meta("source_texture_path")) if mat.has_meta("source_texture_path") else tex.resource_path
		particle_placer.last_texture = tex
		particle_placer.last_values = PBParticleParams.preset_for_texture(path)
	_update_tool_labels()
	_refresh_particle_labels()
	_rebuild_material_grid()
	if plugin != null and plugin.logger != null:
		plugin.logger.info("particles", "Selected emitter texture: %s" % tex.resource_path.get_file())

## Budget line under the emitter label; refreshes after placement too.
func _refresh_particle_labels() -> void:
	_particle_budget_text = ""
	_particle_over_budget = false
	if particle_placer != null:
		var root: Node = null
		if plugin != null and plugin.has_method("get_editor_interface"):
			root = plugin.get_editor_interface().get_edited_scene_root()
		_particle_budget_text = PBParticleParams.budget_readout(root)
		_particle_over_budget = PBParticleParams.total_amount(root) > PBParticleParams.MAP_BUDGET
	_update_tool_labels()

## Auto-select on entering the tab WITHOUT the generic fallback: a
## non-particle texture (checkerboard) as an "emitter" is noise, and an empty
## palette just stays unselected.
func _auto_select_particle() -> void:
	for mat in _project_materials:
		if mat != null and mat.has_meta("source_texture_path") \
				and PBAssetCatalog.classify_path(mat.get_meta("source_texture_path")) == "particle":
			_select_particle_material(mat)
			return

## Auto-select on entering a tab: the FIRST palette material whose asset
## classification matches the tab (never the default material — a paint
## brush of checkerboard or a "sprite" of checkerboard is noise). Falls
## back to the first material so the picker is never stuck empty.
func _select_first_classified(category: String, select_fn: Callable) -> void:
	if _project_materials.is_empty():
		return
	for mat in _project_materials:
		if not mat.has_meta("source_texture_path"):
			continue
		if PBAssetCatalog.classify_path(mat.get_meta("source_texture_path")) == category:
			select_fn.call(mat)
			return
	select_fn.call(_project_materials[0])
func _extract_texture(mat: Material) -> Texture2D:
	if mat is StandardMaterial3D and mat.albedo_texture != null:
		return mat.albedo_texture
	elif mat is ShaderMaterial:
		var tex = (mat as ShaderMaterial).get_shader_parameter("base_texture")
		if tex is Texture2D:
			return tex
	var def := get_default_material()
	if def is StandardMaterial3D and def.albedo_texture != null:
		return def.albedo_texture
	return null

## The mesh the paint tools are pointed at: whatever the brush last touched,
## else the selection. Painting never required a selection (the brush picks the
## mesh under the cursor), so the layer buttons must not require one either.
func paint_target_mesh() -> PBMesh:
	if paint_controller != null and paint_controller.target_mesh != null \
			and is_instance_valid(paint_controller.target_mesh):
		return paint_controller.target_mesh
	return editor.active_mesh if editor != null else null


func _on_clear_layer_pressed() -> void:
	var mesh := paint_target_mesh()
	if mesh == null or mesh.pb_mesh_data == null or paint_controller == null:
		return

	var before := PBCommand.copy_mesh_data(mesh.pb_mesh_data)
	var cleared := false
	# The button clears whatever the brush is pointed at: the decal layer's
	# pixels when painting Decal (the whole layer — a decal is one image per
	# material, so a face selection has nothing to narrow), the active splat
	# mask otherwise (that one IS per face, so a face selection still applies).
	var on_decal: bool = paint_controller.paint_target == PBPaintController.PaintTarget.DECAL

	if on_decal:
		for mat in mesh.pb_mesh_data.materials:
			if PBSplat.is_splat_material(mat) and PBSplat.has_decal_layer(mat as ShaderMaterial):
				PBSplat.clear_decal_layer(mat as ShaderMaterial)
				cleared = true
	else:
		for face in _get_target_faces(mesh):
			var mat = mesh.pb_mesh_data.get_face_material(face)
			if PBSplat.is_splat_material(mat):
				PBSplat.clear_layer(mat as ShaderMaterial, paint_controller.active_layer_idx)
				cleared = true

	if cleared:
		var after := PBCommand.copy_mesh_data(mesh.pb_mesh_data)
		_commit_mesh_action(mesh, "Clear Decal Layer" if on_decal else "Clear Splat Layer",
				before, after)
## Stamp tab -> Paint tab with the decal target armed (the brush paints and
## erases the same layer stamps paste into).
func _on_open_decal_brush_pressed() -> void:
	if paint_controller != null:
		paint_controller.paint_target = PBPaintController.PaintTarget.DECAL
	_set_dock_mode(DockMode.PAINT)


## Optimize Paint: every selected PBMesh (the paint target when nothing is
## selected), one undoable action.
func _on_optimize_paint_pressed() -> void:
	if paint_controller == null:
		return
	var meshes: Array[PBMesh] = []
	var selection = EditorInterface.get_selection() if Engine.is_editor_hint() else null
	if selection != null:
		for n in selection.get_selected_nodes():
			if n is PBMesh and (n as PBMesh).pb_mesh_data != null:
				meshes.append(n as PBMesh)
	if meshes.is_empty() and paint_target_mesh() != null:
		meshes.append(paint_target_mesh())
	var entries: Dictionary = {}
	var masks := 0
	var before_b := 0
	var after_b := 0
	for mesh in meshes:
		var before := PBCommand.copy_mesh_data(mesh.pb_mesh_data)
		var res := PBSplat.optimize_mesh_paint(mesh.pb_mesh_data)
		if int(res["masks"]) == 0:
			continue
		masks += int(res["masks"])
		before_b += int(res["bytes_before"])
		after_b += int(res["bytes_after"])
		entries[mesh] = {"before": before, "after": PBCommand.copy_mesh_data(mesh.pb_mesh_data)}
	if entries.is_empty():
		_lbl_optimize_result.text = "Nothing to optimize"
		return
	paint_controller._commit_multi_mesh_action("Optimize Paint", entries)
	_lbl_optimize_result.text = "%d mask(s): %.1f MB -> %.1f MB" % [masks,
			float(before_b) / 1048576.0, float(after_b) / 1048576.0]

func _on_clear_all_stamps_pressed() -> void:
	var mesh := paint_target_mesh()
	if mesh == null or paint_controller == null:
		return
	paint_controller.clear_decal_layer(mesh)


# ==============================================================================
# Material Management & Grid Population
# ==============================================================================

func refresh_materials() -> void:
	_project_materials.clear()
	_scanned_texture_paths.clear()
	_seen_material_keys.clear()

	# 1. Always include default material first
	var def_mat := get_default_material()
	if def_mat != null:
		_project_materials.append(def_mat)
		for key in _material_keys(def_mat):
			_seen_material_keys[key] = true

	# 2. Add materials from active mesh if any
	if editor != null and editor.active_mesh != null and editor.active_mesh.pb_mesh_data != null:
		for m in editor.active_mesh.pb_mesh_data.materials:
			_append_material_once(m)

	# 3. The addon's OWN bundled textures register on EVERY project — a fresh
	# install has no res://materials yet, and the depth-limited scan below
	# never reaches addons/poibuilder/materials/textures (4 levels down). This
	# is where the water/particle/waterfall sheets and shipped stamps come
	# from on a fresh project.
	PBAlphaDetect.begin_batch()
	_scan_dir_for_materials("res://addons/poibuilder/materials/textures")

	# 4. Scan the rest of the project for materials and texture images
	_scan_dir_for_materials("res://")
	PBAlphaDetect.end_batch()

	_collapse_duplicate_materials()
	_rebuild_material_grid()
	_refresh_particle_labels()

## Collapse cross-order duplicates: a texture wrapper scanned BEFORE the
## saved material that references the same image must not survive next to
## it. Saved materials (.tres) always win over wrappers; among wrappers,
## the first occurrence wins. (Key registration during the scan is
## order-dependent — the user-visible duplicate was exactly this.)
func _collapse_duplicate_materials() -> void:
	var saved_keys := {}
	for m in _project_materials:
		if m != null and not m.resource_path.is_empty():
			for key in _material_keys(m):
				saved_keys[key] = true
	var kept: Array[Material] = []
	var wrapper_keys := {}
	for m in _project_materials:
		if m == null:
			continue
		if m.resource_path.is_empty():
			var is_dup := false
			for key in _material_keys(m):
				if saved_keys.has(key) or wrapper_keys.has(key):
					is_dup = true
					break
			if is_dup:
				continue
			for key in _material_keys(m):
				wrapper_keys[key] = true
		kept.append(m)
	_project_materials = kept

var _scanned_texture_paths: Dictionary = {}
var _seen_material_keys: Dictionary = {}

## The keys a material occupies: its resource path when saved, its source
## texture, and the path of the texture its albedo points at. Collapses the
## same stock material arriving via the default-material setting, the active
## mesh, the project scan AND plain texture wrappers of the same image into
## one card (the default material used to appear up to three times).
func _material_keys(mat: Material) -> Array[String]:
	var keys: Array[String] = []
	if mat == null:
		return keys
	if not mat.resource_path.is_empty():
		keys.append("path:" + mat.resource_path)
	if mat.has_meta("source_texture_path"):
		keys.append("src:" + str(mat.get_meta("source_texture_path")))
	if mat is StandardMaterial3D:
		var albedo := (mat as StandardMaterial3D).albedo_texture
		if albedo != null and not albedo.resource_path.is_empty():
			keys.append("src:" + albedo.resource_path)
	if keys.is_empty():
		keys.append("name:%s:%s" % [mat.get_class(), mat.resource_name])
	return keys

func _append_material_once(mat: Material) -> bool:
	if mat == null:
		return false
	var keys := _material_keys(mat)
	for key in keys:
		if _seen_material_keys.has(key):
			return false
	for key in keys:
		_seen_material_keys[key] = true
	_project_materials.append(mat)
	return true

func _scan_dir_for_materials(dir_path: String, depth: int = 0) -> void:
	if depth > 3 or _project_materials.size() > 60:
		return
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var name_str := d.get_next()
	while name_str != "":
		if not name_str.begins_with(".") and not name_str.begins_with(".godot"):
			var full_path := dir_path.path_join(name_str)
			if d.current_is_dir():
				_scan_dir_for_materials(full_path, depth + 1)
			else:
				var ext := name_str.get_extension().to_lower()
				if ext == "tres" or ext == "material":
					if ResourceLoader.exists(full_path) and _may_be_material(full_path):
						var res = ResourceLoader.load(full_path)
						if res is Material:
							_append_material_once(res)
				elif ext == "png" or ext == "jpg" or ext == "jpeg" or ext == "webp":
					# One card per texture NAME: a project copy of a bundled
					# texture must not show twice in the palette.
					var file_key := name_str.get_file()
					if not _scanned_texture_paths.has(file_key):
						_scanned_texture_paths[file_key] = true
						if ResourceLoader.exists(full_path):
							var tex = ResourceLoader.load(full_path)
							if tex is Texture2D:
								var mat := StandardMaterial3D.new()
								mat.resource_name = name_str.get_basename().capitalize()
								mat.set_meta("source_texture_path", full_path)
								mat.albedo_texture = tex
								mat.roughness = 0.8
								mat.vertex_color_use_as_albedo = true
								mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
								# The palette preview must match the retro bake:
								# alpha is taken from the texture's pixels
								# (water/waterfall sheets blend, foliage cuts),
								# never left opaque until export fixes it.
								PBAlphaDetect.ensure_transparency(mat)
								_append_material_once(mat)
		name_str = d.get_next()
	d.list_dir_end()

## False when the editor's file index says the resource is not a Material, so
## the scan skips loading it (environments, meshes and other .tres files cost
## up to 15 ms each to load just to be thrown away). Unknown means maybe.
func _may_be_material(path: String) -> bool:
	if not Engine.is_editor_hint():
		return true
	var efs := EditorInterface.get_resource_filesystem()
	if efs == null:
		return true
	var type := efs.get_file_type(path)
	return type.is_empty() or ClassDB.is_parent_class(type, &"Material")

func _rebuild_material_grid() -> void:
	if _material_list == null:
		return
	_material_list.clear()
	_palette_materials.clear()
	if dock_mode == DockMode.SHAPE:
		return  # the material palette is hidden there
	if dock_mode == DockMode.MATERIAL and _palette_source >= PaletteSource.ALL:
		_fill_all_materials(_palette_source == PaletteSource.ALL_FAVORITES)
		return

	for mat in _project_materials:
		if mat == null:
			continue
		# Pickers must not cross-populate: sprites, stamps, particles and paint
		# textures are categorized (PBAssetCatalog) and each mode sees only its
		# own set. MATERIAL's palette is real materials plus plain paint
		# textures; billboards, stamps and particles stay in their own tabs.
		if dock_mode == DockMode.PAINT or dock_mode == DockMode.STAMP or dock_mode == DockMode.SPRITE \
				or dock_mode == DockMode.PARTICLE:
			if not mat.has_meta("source_texture_path"):
				continue
			var cat: String = PBAssetCatalog.classify_path(mat.get_meta("source_texture_path"))
			match dock_mode:
				DockMode.PAINT:
					if cat != "texture":
						continue
				DockMode.STAMP:
					if cat != "stamp":
						continue
				DockMode.SPRITE:
					if cat != "sprite":
						continue
				DockMode.PARTICLE:
					if cat != "particle":
						continue
		elif dock_mode == DockMode.MATERIAL:
			if mat.has_meta("source_texture_path") \
					and PBAssetCatalog.classify_path(mat.get_meta("source_texture_path")) != "texture":
				continue
		var mat_name := _material_name(mat)
		var path := _get_material_or_texture_path(mat)
		if dock_mode == DockMode.MATERIAL and _palette_source == PaletteSource.POIBUILDER_FAVORITES \
				and not _favorites.has(path):
			continue
		if not _palette_filter_matches(mat_name + " " + path):
			continue
		_add_material_item(mat, mat_name, path)

## Shows the source and its menu: which one is checked, its icon, its name in
## the tooltip.
func _sync_source_button() -> void:
	if _source_button == null:
		return
	var menu := _source_button.get_popup()
	for i in PALETTE_SOURCE_LABELS.size():
		menu.set_item_checked(menu.get_item_index(i), i == _palette_source)
	var favorites := _palette_source == PaletteSource.POIBUILDER_FAVORITES or _palette_source == PaletteSource.ALL_FAVORITES
	var icon: Texture2D = _editor_icon(["Favorites"]) if favorites \
		else (PBIcons.load_icon("pb_logo.svg") if _palette_source == PaletteSource.POIBUILDER \
		else _editor_icon(["Filesystem", "Folder"]))
	_source_button.icon = icon
	_source_button.text = "" if icon != null else "Source"
	_source_button.tooltip_text = "Showing: %s\nPoiBuilder's palette or its favorites, or every material in the project or the Materials dock's favorites" \
		% PALETTE_SOURCE_LABELS[_palette_source]

## Switches what the Material tab's palette shows (kept per project).
func set_palette_source(source: PaletteSource) -> void:
	_palette_source = source
	_save_meta("palette_source", int(source))
	_sync_source_button()
	_rebuild_material_grid()

## Every 3D material file in the project, or only the Materials dock's
## favorites, as that dock lists them: favorites first in the accent colour,
## then by file name; their previews come from the editor's previewer.
func _fill_all_materials(only_favorites: bool) -> void:
	var efs := EditorInterface.get_resource_filesystem() if Engine.is_editor_hint() else null
	if efs == null or efs.get_filesystem() == null:
		return
	var paths := _material_file_paths(efs.get_filesystem())
	paths.sort_custom(func(a: String, b: String): return [a.get_file().to_lower(), a] < [b.get_file().to_lower(), b])
	var dock_favorites := _materials_dock_favorites()
	var ordered := paths.filter(func(path): return dock_favorites.has(path))
	if not only_favorites:
		ordered += paths.filter(func(path): return not dock_favorites.has(path))
	var accent := _accent_color()
	for path: String in ordered:
		if not _palette_filter_matches(path):
			continue
		var text := path.trim_prefix("res://") if _material_list.as_list else path.get_file().get_basename()
		var index := _material_list.add_item(text, _preview_icon(path, efs))
		_palette_materials.append(path)
		_material_list.set_item_metadata(index, path.to_lower())
		var tooltip := path
		if dock_favorites.has(path):
			_material_list.set_item_custom_fg_color(index, accent)
			tooltip += "\nFavorite (the Materials dock's)"
		if path == _default_material_path:
			tooltip += "\nThe default material for new shapes"
		_material_list.set_item_tooltip(index, tooltip + "\nLeft-click: Apply to selected face(s)\nRight-click: Set as default")

## The 3D material files under `dir` (an EditorFileSystemDirectory): the
## Materials dock's rule.
static func _material_file_paths(dir: EditorFileSystemDirectory) -> Array:
	var paths := []
	for i in dir.get_file_count():
		var type := dir.get_file_type(i)
		if ClassDB.is_parent_class(type, "BaseMaterial3D") or ClassDB.is_parent_class(type, "ShaderMaterial"):
			paths.append(dir.get_file_path(i))
	for i in dir.get_subdir_count():
		paths.append_array(_material_file_paths(dir.get_subdir(i)))
	return paths

func _materials_dock_favorites() -> Array:
	var settings := EditorInterface.get_editor_settings() if Engine.is_editor_hint() else null
	if settings == null:
		return []
	return Array(settings.get_project_metadata(MATERIALS_DOCK_SECTION, MATERIALS_DOCK_FAVORITES, []))

## A material file's preview, or while it comes, its type's icon.
func _preview_icon(path: String, efs: EditorFileSystem) -> Texture2D:
	if not _previews.has(path):
		_previews[path] = null
		EditorInterface.get_resource_previewer().queue_resource_preview(path, self, &"_on_preview", null)
	if _previews[path] != null:
		return _previews[path]
	return _editor_icon([efs.get_file_type(path)])

func _on_preview(path: String, preview: Texture2D, _thumbnail: Texture2D, _userdata: Variant) -> void:
	if preview == null:
		return
	_previews[path] = preview
	if _material_list == null:
		return
	for i in _palette_materials.size():
		if _palette_materials[i] is String and _palette_materials[i] == path:
			_material_list.set_item_icon(i, preview)

## The All sources follow the project's files (and the Materials dock's
## favorites, read again whenever the dock is shown).
func _on_filesystem_changed() -> void:
	if dock_mode == DockMode.MATERIAL and _palette_source >= PaletteSource.ALL and is_visible_in_tree():
		_rebuild_material_grid()

## The material item `index` stands for (an All source's file is loaded now).
func _palette_entry_material(index: int) -> Material:
	if index < 0 or index >= _palette_materials.size():
		return null
	var entry: Variant = _palette_materials[index]
	if entry is String:
		var res: Resource = load(entry) if ResourceLoader.exists(entry) else null
		return res as Material
	return entry as Material

## Adds the material or texture at `path` to PoiBuilder's favorites, or with
## `on` false takes it off (kept per project).
func set_favorite(path: String, on: bool = true) -> void:
	if path.is_empty() or on == _favorites.has(path):
		return
	if on:
		_favorites.append(path)
	else:
		_favorites.erase(path)
	_save_meta("favorites", _favorites)
	_rebuild_material_grid()

func favorites() -> Array:
	return _favorites.duplicate()

func _material_name(mat: Material) -> String:
	var mat_name := mat.resource_name
	if mat_name.is_empty():
		mat_name = mat.resource_path.get_file().get_basename()
	if mat_name.is_empty():
		mat_name = "Material"
	return mat_name

## One palette item: the material's texture (or a swatch of its colour), its
## name (its path in list view), what a click does, and whether it is the
## default material (the editor's accent colour, as the Materials dock shows
## favorites) or what the active tool uses (selected).
func _add_material_item(mat: Material, mat_name: String, path: String) -> void:
	var tex := _extract_texture(mat)
	var icon: Texture2D = tex if tex != null else _swatch(mat)
	var text := mat_name
	if _material_list.as_list and not path.is_empty():
		text = path.trim_prefix("res://")
	var index := _material_list.add_item(text, icon)
	_palette_materials.append(mat)
	_material_list.set_item_metadata(index, mat_name.to_lower() + " " + path.get_file().to_lower())

	var tooltip := mat_name
	if not path.is_empty():
		tooltip += "\n" + path
	if dock_mode == DockMode.MATERIAL and _favorites.has(path):
		tooltip += "\nFavorite"
	match dock_mode:
		DockMode.MATERIAL:
			tooltip += "\nLeft-click: Apply to selected face(s)\nRight-click: Set as default"
		DockMode.PAINT:
			tooltip += "\nLeft-click: Select as active paint brush texture"
		DockMode.STAMP:
			tooltip += "\nLeft-click: Select as active stamp texture"
		DockMode.SPRITE:
			tooltip += "\nLeft-click: Select as active billboard sprite"
		DockMode.PARTICLE:
			tooltip += "\nLeft-click: Select as the emitter texture"

	var def_path := _default_material_path
	if (not def_path.is_empty() and not path.is_empty() and path == def_path) or mat == get_default_material():
		_material_list.set_item_custom_fg_color(index, _accent_color())
		tooltip += "\nThe default material for new shapes"

	var active_role := ""
	if tex != null:
		if dock_mode == DockMode.PAINT and paint_controller != null and paint_controller.paint_texture == tex:
			active_role = "The active paint brush texture"
		elif dock_mode == DockMode.STAMP and paint_controller != null and paint_controller.stamp_texture == tex:
			active_role = "The active stamp texture"
		elif dock_mode == DockMode.SPRITE and sprite_placer != null and sprite_placer.last_texture == tex:
			active_role = "The active sprite"
		elif dock_mode == DockMode.PARTICLE and particle_placer != null and particle_placer.last_texture == tex:
			active_role = "The active emitter texture"
	if not active_role.is_empty():
		tooltip += "\n" + active_role
		_material_list.select(index)
	_material_list.set_item_tooltip(index, tooltip)

## A flat-colour material's palette icon: a square of its albedo colour.
func _swatch(mat: Material) -> Texture2D:
	var color := Color(0.5, 0.5, 0.5)
	if mat is BaseMaterial3D:
		color = (mat as BaseMaterial3D).albedo_color
	if not _swatches.has(color):
		var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		img.fill(color)
		_swatches[color] = ImageTexture.create_from_image(img)
	return _swatches[color]

func _accent_color() -> Color:
	var theme := EditorInterface.get_editor_theme() if Engine.is_editor_hint() else null
	return theme.get_color("accent_color", "Editor") if theme != null else Color(0.44, 0.73, 0.98)

## A left click on a material item does what the active mode does with it.
func _on_material_item_chosen(index: int) -> void:
	var mat := _palette_entry_material(index)
	if mat == null:
		return
	match dock_mode:
		DockMode.MATERIAL:
			_apply_material_to_selection(mat)
		DockMode.PAINT:
			_select_paint_material(mat)
		DockMode.STAMP:
			_select_stamp_material(mat)
		DockMode.SPRITE:
			_select_sprite_material(mat)
		DockMode.PARTICLE:
			_select_particle_material(mat)

## What dragging a material item carries (the 3D viewport's material drop
## takes it; its file path lets the Inspector take it too).
func _material_drag_data(index: int) -> Variant:
	var mat := _palette_entry_material(index)
	if mat == null:
		return null
	var path := mat.resource_path
	return {
		"type": "poibuilder_material",
		"material": mat,
		"files": PackedStringArray([path]) if not path.is_empty() else PackedStringArray()
	}

func _show_context_menu(mat: Material, pos: Vector2) -> void:
	_context_material = mat
	_context_menu.clear()
	var is_def := (mat.resource_path == _default_material_path)
	_context_menu.add_item("★ Set as Default for New Shapes", 1)
	if is_def:
		_context_menu.set_item_disabled(0, true)
	_context_menu.add_item("Apply to Selection", 2)
	_context_menu.add_item("Set as Paint Texture", 4)
	_context_menu.add_item("Set as Stamp Texture", 5)
	_context_menu.add_item("Set as Sprite Texture", 6)
	_context_menu.add_item("Set as Particle Texture", 7)
	# PoiBuilder's favorites; the All sources show the Materials dock's, which
	# that dock owns.
	if dock_mode == DockMode.MATERIAL and _palette_source < PaletteSource.ALL:
		var fav_path := _get_material_or_texture_path(mat)
		_context_menu.add_separator()
		_context_menu.add_item("Remove from Favorites" if _favorites.has(fav_path) else "Add to Favorites", 8)
		_context_menu.set_item_disabled(_context_menu.get_item_index(8), fav_path.is_empty())
	_context_menu.add_separator()
	_context_menu.add_item("Copy Path", 3)
	_context_menu.popup(Rect2i(Vector2i(pos), Vector2i(190, 130)))

func _on_context_menu_id_pressed(id: int) -> void:
	if _context_material == null:
		return
	match id:
		1: # Set as default
			var mat_path := _get_material_or_texture_path(_context_material)
			if not mat_path.is_empty():
				_save_default_material_setting(mat_path)
				_rebuild_material_grid()
				if plugin != null and plugin.logger != null:
					plugin.logger.info("materials", "Set default shape material to %s" % _default_material_path)
		2: # Apply
			_apply_material_to_selection(_context_material)
		3: # Copy path
			DisplayServer.clipboard_set(_context_material.resource_path)
		4: # Paint
			_select_paint_material(_context_material)
			_set_dock_mode(DockMode.PAINT)
		5: # Stamp
			_select_stamp_material(_context_material)
			_set_dock_mode(DockMode.STAMP)
		6: # Sprite
			_select_sprite_material(_context_material)
			_set_dock_mode(DockMode.SPRITE)
		7: # Particle
			_select_particle_material(_context_material)
			_set_dock_mode(DockMode.PARTICLE)
		8: # Favorite
			var fav_path := _get_material_or_texture_path(_context_material)
			set_favorite(fav_path, not _favorites.has(fav_path))

func _on_add_material_pressed() -> void:
	if _file_dialog == null:
		_file_dialog = EditorFileDialog.new()
		_file_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.add_filter("*.tres, *.material, *.png, *.jpg, *.webp", "Materials & Textures")
		_file_dialog.file_selected.connect(_on_file_dialog_selected)
		add_child(_file_dialog)
	_file_dialog.popup_file_dialog()

func _on_file_dialog_selected(path: String) -> void:
	if ResourceLoader.exists(path):
		var res = ResourceLoader.load(path)
		if res is Material:
			if not _project_materials.has(res):
				_project_materials.append(res)
				_rebuild_material_grid()
		elif res is Texture2D:
			var mat := StandardMaterial3D.new()
			mat.resource_name = path.get_file().get_basename().capitalize()
			mat.albedo_texture = res
			mat.roughness = 0.8
			PBAlphaDetect.ensure_transparency(mat)
			_project_materials.append(mat)
			_rebuild_material_grid()

# ==============================================================================
# Selection Synchronization & UI State
# ==============================================================================

func sync_selection() -> void:
	if _syncing:
		return
	_syncing = true
	if _status_label == null:
		_syncing = false
		return

	var mesh: PBMesh = editor.active_mesh if editor != null else null
	var has_selection: bool = false
	var first_face: PBFace = null

	if mesh != null and mesh.pb_mesh_data != null and editor != null and editor.selection != null:
		var sel_faces: PackedInt32Array = editor.selection.selected_faces
		if not sel_faces.is_empty():
			has_selection = true
			var fi: int = sel_faces[0]
			if fi >= 0 and fi < mesh.pb_mesh_data.faces.size():
				first_face = mesh.pb_mesh_data.faces[fi]
			_selection_status = "%d face(s) selected on %s" % [sel_faces.size(), mesh.name]
		elif editor.select_mode == PBEditor.SelectMode.OBJECT:   # was tool_mode (Move = 0 = OBJECT)
			has_selection = true
			_selection_status = "Object %s selected (materials apply to all faces)" % mesh.name
		else:
			_selection_status = "No faces selected on %s" % mesh.name
	else:
		_selection_status = "No PBMesh selected"
	_refresh_status_line()

	# Enable / disable UV controls
	_btn_x2.disabled = not has_selection
	_btn_half.disabled = not has_selection
	_btn_reset_uv.disabled = not has_selection
	_btn_diagonal.disabled = not has_selection
	_set_slider_enabled(_spin_tiling_u, has_selection)
	_set_slider_enabled(_spin_tiling_v, has_selection)
	_set_slider_enabled(_spin_offset_u, has_selection)
	_set_slider_enabled(_spin_offset_v, has_selection)
	_set_slider_enabled(_spin_angle, has_selection)
	_chk_flip_u.disabled = not has_selection
	_chk_flip_v.disabled = not has_selection
	_color_picker.disabled = not has_selection
	_btn_reset_tint.disabled = not has_selection
	_set_slider_enabled(_spin_face_opacity, has_selection)
	_btn_reset_opacity.disabled = not has_selection
	_set_slider_enabled(_spin_scroll_u, has_selection)
	_set_slider_enabled(_spin_scroll_v, has_selection)
	_btn_scroll_apply.disabled = not has_selection
	_btn_scroll_clear.disabled = not has_selection

	if first_face != null:
		_spin_tiling_u.value = first_face.uv_scale.x
		_spin_tiling_v.value = first_face.uv_scale.y
		_spin_offset_u.value = first_face.uv_offset.x
		_spin_offset_v.value = first_face.uv_offset.y
		_spin_angle.value = first_face.uv_rotation
		_chk_flip_u.button_pressed = first_face.uv_flip_u
		_chk_flip_v.button_pressed = first_face.uv_flip_v

		# Scrolling texture: the speed lives on the face's material.
		var scroll := PBUv.get_scroll_speed(mesh.pb_mesh_data.get_face_material(first_face))
		_spin_scroll_u.value = scroll.x
		_spin_scroll_v.value = scroll.y
		_update_scroll_speed_label(scroll, first_face)

		# Read vertex color tint if available
		var data: PBMeshData = mesh.pb_mesh_data
		var idxs := first_face.get_distinct_indexes()
		if not idxs.is_empty() and idxs[0] < data.colors.size():
			_color_picker.color = data.colors[idxs[0]]
			_spin_face_opacity.set_value_no_signal(data.colors[idxs[0]].a)
		else:
			_color_picker.color = Color.WHITE
			_spin_face_opacity.set_value_no_signal(1.0)
	else:
		_update_scroll_speed_label(Vector2.ZERO, null)
	if _chk_animate_in_editor != null and plugin != null:
		_chk_animate_in_editor.set_pressed_no_signal(plugin.animate_scrolling_textures)

	_syncing = false

## Second line under the scroll spins: the same speed in metres per second.
## "Repeats per second" is the format's unit (it survives any tiling change),
## but what an author is actually choosing is how fast the surface appears to
## move — and that depends on how many metres one repeat covers, i.e. the
## face's tiling. Both are shown so the number in the file stays honest.
## Recomputed from the spins as they are typed, so the metres/second figure
## tracks the edit before it is applied.
func _refresh_scroll_label_from_selection() -> void:
	if _syncing or _lbl_scroll_speed == null:
		return
	var face: PBFace = null
	var mesh: PBMesh = editor.active_mesh if editor != null else null
	if mesh != null and editor != null and editor.selection != null and not editor.selection.selected_faces.is_empty():
		var fi: int = editor.selection.selected_faces[0]
		if fi >= 0 and fi < mesh.pb_mesh_data.faces.size():
			face = mesh.pb_mesh_data.faces[fi]
	_update_scroll_speed_label(Vector2(_spin_scroll_u.value, _spin_scroll_v.value), face)

func _update_scroll_speed_label(speed: Vector2, face: PBFace) -> void:
	if _lbl_scroll_speed == null:
		return
	if face == null or speed == Vector2.ZERO:
		_lbl_scroll_speed.text = "static" if face != null else ""
		return
	var mps := Vector2(
		speed.x / maxf(face.uv_scale.x, 0.0001),
		speed.y / maxf(face.uv_scale.y, 0.0001))
	_lbl_scroll_speed.text = "≈ %.2f, %.2f m/s on this face" % [mps.x, mps.y]

# ==============================================================================
# UV & Material Actions
# ==============================================================================

func _apply_material_to_selection(mat: Material) -> void:
	var mesh: PBMesh = editor.active_mesh if editor != null else null
	if mesh == null or mesh.pb_mesh_data == null:
		return

	var target_faces: Array[PBFace] = []
	var sel_faces: PackedInt32Array = editor.selection.selected_faces if editor != null and editor.selection != null else PackedInt32Array()

	if not sel_faces.is_empty():
		for fi in sel_faces:
			if fi >= 0 and fi < mesh.pb_mesh_data.faces.size():
				target_faces.append(mesh.pb_mesh_data.faces[fi])
	else:
		# Object mode or all faces
		for f in mesh.pb_mesh_data.faces:
			if f != null:
				target_faces.append(f)

	if target_faces.is_empty():
		return

	if plugin != null and plugin.has_method("apply_faces_material"):
		plugin.apply_faces_material(mesh, target_faces, mat)
	else:
		mesh.pb_mesh_data.set_faces_material(target_faces, mat)
		mesh.rebuild()
		mesh.update_gizmos()

func _scale_tiling(factor: float) -> void:
	var mesh: PBMesh = editor.active_mesh if editor != null else null
	if mesh == null or mesh.pb_mesh_data == null:
		return
	var sel_faces := _get_target_faces(mesh)
	if sel_faces.is_empty():
		return

	var before := PBCommand.copy_mesh_data(mesh.pb_mesh_data)
	for face in sel_faces:
		PBUv.scale_face_tiling(face, factor)
	PBUv.refresh_mesh_uvs(mesh.pb_mesh_data)
	var after := PBCommand.copy_mesh_data(mesh.pb_mesh_data)

	_commit_mesh_action(mesh, "Scale Face Tiling", before, after)
	sync_selection()

func _on_reset_uv_pressed() -> void:
	var mesh: PBMesh = editor.active_mesh if editor != null else null
	if mesh == null or mesh.pb_mesh_data == null:
		return
	var sel_faces := _get_target_faces(mesh)
	if sel_faces.is_empty():
		return

	var before := PBCommand.copy_mesh_data(mesh.pb_mesh_data)
	for face in sel_faces:
		face.uv_scale = Vector2.ONE
		face.uv_offset = Vector2.ZERO
		face.uv_rotation = 0.0
		face.uv_flip_u = false
		face.uv_flip_v = false
	PBUv.refresh_mesh_uvs(mesh.pb_mesh_data)
	var after := PBCommand.copy_mesh_data(mesh.pb_mesh_data)

	_commit_mesh_action(mesh, "Reset Face UVs", before, after)
	sync_selection()

func _on_diagonal_pressed() -> void:
	var mesh: PBMesh = editor.active_mesh if editor != null else null
	if mesh == null or mesh.pb_mesh_data == null:
		return
	var sel_faces := _get_target_faces(mesh)
	if sel_faces.is_empty():
		return

	var before := PBCommand.copy_mesh_data(mesh.pb_mesh_data)
	for face in sel_faces:
		PBUv.set_face_45_degree_diagonal(face)
	PBUv.refresh_mesh_uvs(mesh.pb_mesh_data)
	var after := PBCommand.copy_mesh_data(mesh.pb_mesh_data)

	_commit_mesh_action(mesh, "45° Diagonal UV Tiling", before, after)
	sync_selection()

## Applies the scroll speed currently in the spins to every target face.
## The speed is written to a COPY of each face's material: the scroll lives on
## the material (that is the granularity the retro exporters split meshes by),
## so editing a shared material in place would silently animate every other
## face that happens to use the same texture. Copying also gives undo a clean
## handle — the snapshots then differ by which material a slot points at.
func _on_scroll_apply_pressed() -> void:
	var speed := Vector2(_spin_scroll_u.value, _spin_scroll_v.value)
	if speed == Vector2.ZERO:
		# "0,0" is the encoding for static — treat it as the Clear button so an
		# apply can never silently do nothing.
		_on_scroll_clear_pressed()
		return
	_apply_scroll_to_selection(speed, "Set Scrolling Texture")

func _on_scroll_clear_pressed() -> void:
	_apply_scroll_to_selection(Vector2.ZERO, "Clear Scrolling Texture")
func _on_animate_in_editor_toggled(pressed: bool) -> void:
	if plugin != null:
		plugin.set_animate_scrolling_textures(pressed)


func _apply_scroll_to_selection(speed: Vector2, action_name: String) -> void:
	var mesh: PBMesh = editor.active_mesh if editor != null else null
	if mesh == null or mesh.pb_mesh_data == null:
		return
	var target_faces := _get_target_faces(mesh)
	if target_faces.is_empty():
		return

	var before := PBCommand.copy_mesh_data(mesh.pb_mesh_data)
	# The copies below must take the AUTHORED offset, not the animation's phase.
	if plugin != null and plugin.has_method("restore_scrolling_base_offsets"):
		plugin.restore_scrolling_base_offsets()
	var changed := 0
	for face in target_faces:
		var mat: Material = mesh.pb_mesh_data.get_face_material(face)
		if mat == null:
			continue
		if PBUv.get_scroll_speed(mat) == speed:
			continue
		var copy: Material = mat.duplicate()
		copy.resource_name = mat.resource_name
		PBUv.set_scroll_speed(copy, speed)
		mesh.pb_mesh_data.set_faces_material([face], copy)
		changed += 1
	if changed == 0:
		return
	var after := PBCommand.copy_mesh_data(mesh.pb_mesh_data)

	if plugin != null:
		plugin.scan_scrolling_materials()
	_commit_mesh_action(mesh, action_name, before, after)
	sync_selection()
	if plugin != null and plugin.get("logger") != null:
		plugin.logger.info("uv", "%s on %d face(s): %.2f, %.2f repeats/sec"
			% [action_name, changed, speed.x, speed.y])

func _on_uv_property_changed() -> void:
	if _syncing:
		return
	var mesh: PBMesh = editor.active_mesh if editor != null else null
	if mesh == null or mesh.pb_mesh_data == null:
		return
	var sel_faces := _get_target_faces(mesh)
	if sel_faces.is_empty():
		return

	var before := PBCommand.copy_mesh_data(mesh.pb_mesh_data)

	for face in sel_faces:
		face.uv_scale = Vector2(_spin_tiling_u.value, _spin_tiling_v.value)
		face.uv_offset = Vector2(_spin_offset_u.value, _spin_offset_v.value)
		face.uv_rotation = _spin_angle.value
		face.uv_flip_u = _chk_flip_u.button_pressed
		face.uv_flip_v = _chk_flip_v.button_pressed

	PBUv.refresh_mesh_uvs(mesh.pb_mesh_data)
	var after := PBCommand.copy_mesh_data(mesh.pb_mesh_data)
	_commit_mesh_action(mesh, "Change Face UVs", before, after)

func _on_tint_changed(color: Color) -> void:
	if _syncing:
		return
	var mesh: PBMesh = editor.active_mesh if editor != null else null
	if mesh == null or mesh.pb_mesh_data == null:
		return
	var sel_faces := _get_target_faces(mesh)
	if sel_faces.is_empty():
		return

	var before := PBCommand.copy_mesh_data(mesh.pb_mesh_data)

	var data := mesh.pb_mesh_data
	var vc := data.positions.size()
	if data.colors.size() != vc:
		data.colors.resize(vc)
		data.colors.fill(Color.WHITE)

	for face in sel_faces:
		for idx in face.get_distinct_indexes():
			if idx >= 0 and idx < vc:
				data.colors[idx] = color

	var after := PBCommand.copy_mesh_data(mesh.pb_mesh_data)
	_commit_mesh_action(mesh, "Change Face Tint", before, after)
	mesh.update_gizmos()

## Writes the opacity into the selected faces' vertex colors (alpha channel,
## RGB untouched) and makes sure the result is visible everywhere: the face's
## material must use vertex colors, and below 100% it must actually blend —
## an opaque material is flipped to TRANSPARENCY_ALPHA on a detached copy
## (the PSP renderer only blends surfaces whose texture alpha mode says so;
## the exporter bakes the vertex alpha through for blended surfaces).
func _on_face_opacity_changed(value: float) -> void:
	if _syncing:
		return
	var mesh: PBMesh = editor.active_mesh if editor != null else null
	if mesh == null or mesh.pb_mesh_data == null:
		return
	var sel_faces := _get_target_faces(mesh)
	if sel_faces.is_empty():
		return

	var data := mesh.pb_mesh_data
	var before := PBCommand.copy_mesh_data(mesh.pb_mesh_data)

	var vc := data.positions.size()
	if data.colors.size() != vc:
		data.colors.resize(vc)
		data.colors.fill(Color.WHITE)

	for face in sel_faces:
		for idx in face.get_distinct_indexes():
			if idx >= 0 and idx < vc:
				var c := data.colors[idx]
				c.a = clampf(value, 0.0, 1.0)
				data.colors[idx] = c

	# A face below 100% needs a blending material; prepare a per-assignment
	# copy once (shared resources are never mutated in place).
	if value < 0.999:
		var mat: Material = data.get_face_material(sel_faces[0])
		if mat is StandardMaterial3D:
			var sm := mat as StandardMaterial3D
			var needs_copy := sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED \
					or not sm.vertex_color_use_as_albedo
			if needs_copy:
				if plugin != null and plugin.has_method("restore_scrolling_base_offsets"):
					plugin.restore_scrolling_base_offsets()
				var dup: StandardMaterial3D = sm.duplicate()
				dup.resource_path = ""
				dup.vertex_color_use_as_albedo = true
				if dup.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
					dup.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				data.set_faces_material(sel_faces, dup)
				if plugin != null and plugin.get("logger") != null:
					plugin.logger.info("materials", "Face opacity: material set to vertex-alpha blend (%s)" % mat.resource_name)

	var after := PBCommand.copy_mesh_data(mesh.pb_mesh_data)
	_commit_mesh_action(mesh, "Change Face Opacity", before, after)

func _get_target_faces(mesh: PBMesh) -> Array[PBFace]:
	var result: Array[PBFace] = []
	if mesh == null or mesh.pb_mesh_data == null:
		return result
	var sel_faces: PackedInt32Array = editor.selection.selected_faces if editor != null and editor.selection != null else PackedInt32Array()
	if not sel_faces.is_empty():
		for fi in sel_faces:
			if fi >= 0 and fi < mesh.pb_mesh_data.faces.size():
				result.append(mesh.pb_mesh_data.faces[fi])
	else:
		for f in mesh.pb_mesh_data.faces:
			if f != null:
				result.append(f)
	return result

func _commit_mesh_action(mesh: PBMesh, action_name: String, before: PBMeshData, after: PBMeshData) -> void:
	mesh.rebuild()
	mesh.update_gizmos()
	if plugin != null and plugin.has_method("get_undo_redo"):
		var undo = plugin.get_undo_redo()
		if undo != null:
			undo.create_action(action_name, UndoRedo.MERGE_DISABLE, mesh)
			undo.add_do_method(plugin, "_restore_mesh_snapshot", mesh.get_instance_id(), after)
			undo.add_undo_method(plugin, "_restore_mesh_snapshot", mesh.get_instance_id(), before)
			undo.commit_action()

# ==============================================================================
# UI Helpers
# ==============================================================================

## First of `names` the editor theme has as an icon (null outside the editor,
## e.g. headless tests — callers fall back to text).
func _editor_icon(names: Array) -> Texture2D:
	if not Engine.is_editor_hint():
		return null
	var theme := EditorInterface.get_editor_theme()
	if theme == null:
		return null
	for n in names:
		if theme.has_icon(n, "EditorIcons"):
			return theme.get_icon(n, "EditorIcons")
	return null

func _load_meta(key: String, default_value: Variant) -> Variant:
	var settings = EditorInterface.get_editor_settings() if Engine.is_editor_hint() else null
	if settings == null:
		return default_value
	return settings.get_project_metadata(META_SECTION, key, default_value)

func _save_meta(key: String, value: Variant) -> void:
	var settings = EditorInterface.get_editor_settings() if Engine.is_editor_hint() else null
	if settings != null:
		settings.set_project_metadata(META_SECTION, key, value)

## Lets every caption under `root` shrink: buttons/check boxes clip with an
## ellipsis and plain labels trim, so no single long caption sets the dock's
## minimum width (the tooltip keeps the full text; wrapped hints already
## shrink). A clipped control only gets its (tiny) minimum in a row unless it
## expands, so multi-character buttons in rows are set to share the row;
## one-glyph buttons (+, -, rotate arrows) and grid labels keep their size.
## The palette lists lay themselves out and are skipped.
func _make_shrinkable(root: Node) -> void:
	for child in root.get_children():
		var in_row := root is HBoxContainer
		if child is Button and not (child is OptionButton) and not (child is ColorPickerButton):
			var b := child as Button
			if b.text.length() > 2:
				b.clip_text = true
				b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				if b.tooltip_text.is_empty():
					b.tooltip_text = b.text
				if in_row:
					b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		elif child is OptionButton:
			var ob := child as OptionButton
			ob.clip_text = true
			ob.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			ob.fit_to_longest_item = false
			# A clipped control in a grid/row cell only gets its minimum
			# width unless it expands ("Spla" for "Splat layers").
			ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		elif child is Label:
			var l := child as Label
			var sizes_itself := root is VBoxContainer \
				or (l.size_flags_horizontal & Control.SIZE_EXPAND) != 0
			if l.autowrap_mode == TextServer.AUTOWRAP_OFF and sizes_itself:
				l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				l.clip_text = true
		if not (child is PBPaletteList):
			_make_shrinkable(child)

## Side-by-side layout (the bottom panel): palette left, tools right.
func set_horizontal_layout(horizontal: bool) -> void:
	_horizontal_layout = horizontal
	if _body != null:
		_body.vertical = not horizontal
	_place_palette()

## Puts the palette's fold first in the tab's accordion (or in the palette
## column, side by side in the bottom panel), titled for the tab, folded as
## the user last left it there.
func _place_palette() -> void:
	if _palette_fold == null:
		return
	var host: Control = _palette_box if _horizontal_layout else _mode_section(dock_mode)
	if _palette_fold.get_parent() != host:
		if _palette_fold.get_parent() != null:
			_palette_fold.get_parent().remove_child(_palette_fold)
		host.add_child(_palette_fold)
	host.move_child(_palette_fold, 0)
	_palette_box.visible = _horizontal_layout
	_palette_fold.title = PALETTE_FOLD_TITLES[dock_mode]
	_palette_fold.folded = bool(_load_meta("fold_palette_%d" % dock_mode, false))

## The tab's own section (its accordion).
func _mode_section(mode: DockMode) -> VBoxContainer:
	match mode:
		DockMode.PAINT:
			return _paint_tool_section
		DockMode.STAMP:
			return _stamp_tool_section
		DockMode.SPRITE:
			return _sprite_tool_section
		DockMode.SHAPE:
			return _shape_tool_section
		DockMode.PARTICLE:
			return _particle_tool_section
	return _uv_and_tint_section

## The palette showing: the shapes in Shapes mode, else the materials.
func _active_palette() -> PBPaletteList:
	return _shape_list if dock_mode == DockMode.SHAPE else _material_list

## Whether `text` has each of the filter's words (the Materials dock's rule).
func _palette_filter_matches(text: String) -> bool:
	if _filter_edit == null:
		return true
	var lowered := text.to_lower()
	for word in _filter_edit.text.to_lower().split(" ", false):
		if not lowered.contains(word):
			return false
	return true

func _apply_palette_filter() -> void:
	_rebuild_material_grid()
	_populate_shape_palette()

## List view toggled: list view shows the materials' paths.
func _on_palette_view_changed() -> void:
	_view_toggle.set_pressed_no_signal(_active_palette().as_list)
	_apply_palette_filter()

func _make_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l

## A spin slider with its name inside the field (the Inspector's style), in
## place of a label column.
func _spin(min_val: float, max_val: float, step_val: float, default_val: float, suffix_str: String, label_text: String) -> Range:
	var r := _make_spinbox(min_val, max_val, step_val, default_val, suffix_str)
	if r is EditorSpinSlider:
		(r as EditorSpinSlider).label = label_text
	elif r is SpinBox:
		(r as SpinBox).prefix = label_text
	r.tooltip_text = label_text
	return r

## A foldable section (UV, Tint, Scrolling) whose folded state is kept per
## project. Returns the box its controls go in.
func _fold(parent: Control, title: String, meta_key: String, folded_default: bool) -> VBoxContainer:
	var fold := FoldableContainer.new()
	fold.name = title + "Section"
	fold.title = title
	fold.folded = bool(_load_meta(meta_key, folded_default))
	fold.folding_changed.connect(func(is_folded: bool): _save_meta(meta_key, is_folded))
	parent.add_child(fold)
	var box := VBoxContainer.new()
	fold.add_child(box)
	return box

## An icon button (the editor's icon by name; `fallback` text without one).
func _icon_button(node_name: String, icon_names: Array, fallback: String, tip: String) -> Button:
	var b := Button.new()
	b.name = node_name
	b.icon = _editor_icon(icon_names)
	if b.icon == null:
		b.text = fallback
	b.tooltip_text = tip
	return b

func _icon_toggle(node_name: String, icon_names: Array, fallback: String, tip: String) -> Button:
	var b := _icon_button(node_name, icon_names, fallback, tip)
	b.toggle_mode = true
	return b

func _make_spinbox(min_val: float, max_val: float, step_val: float, default_val: float, suffix_str: String = "") -> Range:
	if Engine.is_editor_hint() and ClassDB.can_instantiate("EditorSpinSlider"):
		var s := EditorSpinSlider.new()
		s.min_value = min_val
		s.max_value = max_val
		s.step = step_val
		s.value = default_val
		if not suffix_str.is_empty():
			s.suffix = suffix_str
		s.flat = false
		s.hide_slider = true
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		return s
	else:
		var sb := SpinBox.new()
		sb.min_value = min_val
		sb.max_value = max_val
		sb.step = step_val
		sb.value = default_val
		if not suffix_str.is_empty():
			sb.suffix = suffix_str
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		return sb

func _set_slider_enabled(slider: Range, enabled: bool) -> void:
	if slider == null:
		return
	if slider is SpinBox:
		(slider as SpinBox).editable = enabled
	elif slider is EditorSpinSlider:
		(slider as EditorSpinSlider).read_only = not enabled

class PBSpriteDropBox extends PanelContainer:
	var dock: PBMaterialDock = null

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		if typeof(data) == TYPE_DICTIONARY:
			var dict: Dictionary = data
			if dict.get("type", "") == "files":
				var files: Array = dict.get("files", [])
				for f in files:
					var ext := str(f).get_extension().to_lower()
					if ext in ["png", "jpg", "jpeg", "webp", "tres", "material"]:
						return true
		return false

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		if typeof(data) == TYPE_DICTIONARY and dock != null:
			var dict: Dictionary = data
			if dict.get("type", "") == "files":
				var files: Array = dict.get("files", [])
				for f in files:
					var path_str := str(f)
					var ext := path_str.get_extension().to_lower()
					if ext in ["png", "jpg", "jpeg", "webp"]:
						if ResourceLoader.exists(path_str):
							var tex = ResourceLoader.load(path_str)
							if tex is Texture2D:
								dock.set_active_sprite_texture(tex)
								return
					elif ext in ["tres", "material"]:
						if ResourceLoader.exists(path_str):
							var mat = ResourceLoader.load(path_str)
							if mat is Material:
								dock._select_sprite_material(mat)
								return
