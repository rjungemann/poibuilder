## Material & UV dock layout: the size budget and the resize controls.
##
## User feedback (v0.9.186): "the Material & UV panel is too wide and takes
## too much room — being able to resize it, including the material grid,
## would be perfect". The dock used to need 498 px of width (a row of six
## text tabs) and 916 px of height (nothing scrolled). These tests hold the
## new budget and the controls that let the user size the palette.
##
## Later feedback: the palette and the tools (with the shape palette) each
## scrolled on their own — "there shouldn't be 2 scrolling sub-palettes" — and
## the mode row should be icons only. Both are held here too.
extends GutTest

## A dock as the editor builds it: every mode button gets an icon (headless
## has no editor theme, so the real dock's buttons have none).
class IconDock extends PBMaterialDock:
	func _editor_icon(_names: Array) -> Texture2D:
		return PlaceholderTexture2D.new()

## Generous headroom over the measured values (145-226 px wide headless,
## where SpinBox is wider than the editor's EditorSpinSlider), far below
## the old 498 px floor.
const MAX_MIN_WIDTH := 260.0
const MAX_MIN_HEIGHT := 440.0

var dock: PBMaterialDock

func before_each() -> void:
	dock = PBMaterialDock.new()
	add_child_autofree(dock)
	await wait_process_frames(2)

func test_every_mode_fits_a_narrow_short_dock():
	for mode in [PBMaterialDock.DockMode.MATERIAL, PBMaterialDock.DockMode.PAINT,
			PBMaterialDock.DockMode.STAMP, PBMaterialDock.DockMode.SPRITE,
			PBMaterialDock.DockMode.SHAPE, PBMaterialDock.DockMode.PARTICLE]:
		dock.set_dock_mode(mode)
		await wait_process_frames(1)
		var min_size := dock.get_combined_minimum_size()
		assert_lt(min_size.x, MAX_MIN_WIDTH, "mode %d: minimum width %.0f px fits a narrow dock" % [mode, min_size.x])
		assert_lt(min_size.y, MAX_MIN_HEIGHT, "mode %d: minimum height %.0f px (the body scrolls)" % [mode, min_size.y])

func test_palette_and_tools_share_one_scroll():
	var scrolls: Array = []
	_collect_scrolls(dock, scrolls)
	assert_eq(scrolls.size(), 1, "one scroll in the dock, got %s" % [scrolls])
	assert_eq(dock._body_scroll, scrolls[0] if not scrolls.is_empty() else null, "the body scroll")
	assert_true(dock._body.vertical, "side dock: palette above, tools below")
	assert_true(dock._body_scroll.is_ancestor_of(dock._material_list), "the palette scrolls with the body")
	assert_true(dock._body_scroll.is_ancestor_of(dock._uv_and_tint_section), "so do the tools")
	assert_true(dock._body_scroll.is_ancestor_of(dock._shape_list), "and the shape palette")
	assert_true(dock._material_list.auto_height, "the palette is as tall as its items (no scroll of its own)")
	assert_true(dock._shape_list.auto_height)

func test_bottom_panel_layout_puts_palette_beside_tools():
	dock.set_horizontal_layout(true)
	assert_false(dock._body.vertical, "horizontal layout: side by side")
	dock.set_horizontal_layout(false)
	assert_true(dock._body.vertical, "back to stacked")
	# Laid out before the dock is built (the editor can report the bottom
	# panel first), the body is born side by side.
	var docked := PBMaterialDock.new()
	docked.set_horizontal_layout(true)
	add_child_autofree(docked)
	assert_false(docked._body.vertical, "born side by side")

## sketchy.16: the palettes are item lists like the Materials dock's: no
## size slider; a pinch or Ctrl+wheel zooms them, within limits.
func test_palettes_are_item_lists_without_a_size_slider():
	assert_true(dock._material_list is ItemList, "the material palette is an ItemList")
	assert_true(dock._shape_list is ItemList, "so is the shape palette")
	assert_eq(dock.find_children("*", "HSlider", true, false).size(), 0, "no card size slider")
	dock.refresh_materials()
	await wait_process_frames(1)
	assert_gt(dock._material_list.item_count, 0, "fixture: the palette has items")
	assert_eq(dock._material_list.item_count, dock._palette_materials.size(), "an item per material")
	assert_eq(dock._shape_list.item_count, PBMaterialDock.shape_palette_ids().size(), "an item per shape")

func test_ctrl_wheel_zooms_the_palette_and_a_plain_wheel_scrolls():
	var list := dock._material_list
	list.set_zoom(1.0)
	var edge := list.icon_edge()
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP
	ev.pressed = true
	# Ctrl on Linux/Windows, Cmd on macOS (is_command_or_control_pressed reads
	# meta there, so ctrl_pressed alone failed this test on a Mac).
	ev.command_or_control_autoremap = true
	list._on_gui_input(ev)
	assert_gt(list.get_zoom(), 1.0, "Ctrl+wheel up zooms in")
	assert_gt(list.icon_edge(), edge, "the previews grow")
	ev.button_index = MOUSE_BUTTON_WHEEL_DOWN
	list._on_gui_input(ev)
	list._on_gui_input(ev)
	assert_lt(list.get_zoom(), 1.0, "Ctrl+wheel down zooms out")
	var zoom := list.get_zoom()
	ev.command_or_control_autoremap = false
	list._on_gui_input(ev)
	assert_eq(list.get_zoom(), zoom, "a plain wheel is left to scrolling")
	list.set_zoom(100.0)
	assert_eq(list.get_zoom(), PBPaletteList.ZOOM_MAX, "clamped to the maximum")
	list.set_zoom(0.0)
	assert_eq(list.get_zoom(), PBPaletteList.ZOOM_MIN, "clamped to the minimum")

## The list view: one item a row with small icons (the materials' paths
## as their text), and each view keeps its own zoom.
func test_list_view_toggle():
	dock.refresh_materials()
	await wait_process_frames(1)
	var list := dock._material_list
	list.set_zoom(1.5)
	dock._view_toggle.button_pressed = true
	assert_true(list.as_list, "the toggle switches the palette to a list")
	assert_eq(list.max_columns, 1, "one item a row")
	assert_eq(list.icon_mode, ItemList.ICON_MODE_LEFT, "icons beside the text")
	assert_eq(list.get_zoom(), 1.0, "the list view has its own zoom")
	var path_items := 0
	for i in list.item_count:
		if list.get_item_text(i).contains("/"):
			path_items += 1
	assert_gt(path_items, 0, "materials with a file show their path")
	dock._view_toggle.button_pressed = false
	assert_false(list.as_list)
	assert_eq(list.icon_mode, ItemList.ICON_MODE_TOP, "previews again, names under them")
	assert_eq(list.get_zoom(), 1.5, "at the grid's zoom")
	# Shapes mode: the toggle reflects (and drives) the shape palette.
	dock.set_dock_mode(PBMaterialDock.DockMode.SHAPE)
	assert_false(dock._view_toggle.button_pressed)
	dock._view_toggle.button_pressed = true
	assert_true(dock._shape_list.as_list, "the toggle acts on the palette showing")
	assert_false(list.as_list, "and only on it")

func test_filter_keeps_items_with_every_word():
	dock.refresh_materials()
	await wait_process_frames(1)
	var all := dock._material_list.item_count
	if all < 2:
		fail_test("fixture: need at least two palette items, got %d" % all)
		return
	var target: String = str(dock._material_list.get_item_metadata(0)).split(" ")[0]
	dock._filter_edit.text = target
	dock._filter_edit.text_changed.emit(target)
	assert_gt(dock._material_list.item_count, 0, "the matching item stays")
	assert_lt(dock._material_list.item_count, all, "non-matching items go")
	for i in dock._material_list.item_count:
		assert_true(str(dock._material_list.get_item_metadata(i)).contains(target.to_lower()), "a shown item matches")
	assert_eq(dock._material_list.item_count, dock._palette_materials.size(), "items and materials stay paired")
	dock._filter_edit.text = ""
	dock._filter_edit.text_changed.emit("")
	assert_eq(dock._material_list.item_count, all, "clearing the filter shows everything")

func test_mode_row_is_one_exclusive_group_of_icon_only_tabs():
	var group: ButtonGroup = dock._btn_mode_mat.button_group
	assert_not_null(group, "mode buttons share a ButtonGroup")
	for b in [dock._btn_mode_paint, dock._btn_mode_stamp, dock._btn_mode_sprite,
			dock._btn_mode_shape, dock._btn_mode_particle]:
		assert_eq(b.button_group, group, "every mode button is in the group")
	assert_true(dock._mode_row is HFlowContainer, "the mode row wraps instead of forcing width")
	assert_eq(dock._btn_mode_mat.text, "Material", "no icon (headless): the caption stays")
	var icons := IconDock.new()
	add_child_autofree(icons)
	icons.size = Vector2(500, 400)
	await wait_process_frames(1)
	var captions := ["Material", "Paint", "Stamp", "Sprite", "Shapes", "Particles"]
	var buttons := [icons._btn_mode_mat, icons._btn_mode_paint, icons._btn_mode_stamp,
			icons._btn_mode_sprite, icons._btn_mode_shape, icons._btn_mode_particle]
	for i in buttons.size():
		var b: Button = buttons[i]
		assert_eq(b.text, "", "%s: icon only, even in a wide dock" % captions[i])
		assert_true(b.tooltip_text.begins_with(captions[i] + "\n"), "%s: the tooltip names the mode first" % captions[i])

func test_long_captions_clip_instead_of_widening_the_dock():
	assert_true(dock._btn_diagonal.clip_text, "long standalone button clips")
	assert_eq(dock._btn_diagonal.text_overrun_behavior, TextServer.OVERRUN_TRIM_ELLIPSIS)
	assert_false(dock._btn_diagonal.tooltip_text.is_empty(), "full text stays in the tooltip")
	assert_eq(dock._btn_scroll_clear.size_flags_horizontal & Control.SIZE_EXPAND, Control.SIZE_EXPAND,
		"a clipped button in a row expands (else it collapses to an ellipsis)")

## Status readouts must wrap, not widen: the Optimize Paint result in the
## button's row once set the dock's minimum width to 257 px in the editor.
func test_optimize_readout_wraps_instead_of_widening():
	dock.set_dock_mode(PBMaterialDock.DockMode.PAINT)
	dock._lbl_optimize_result.text = "12 mask(s): 400.0 MB -> 0.1 MB, a long readout that must wrap"
	await wait_process_frames(1)
	assert_lt(dock.get_combined_minimum_size().x, MAX_MIN_WIDTH, "a long readout does not widen the dock")

## v0.9.192+sketchy.5: field names sit inside the fields (the Inspector's
## style) instead of a label column; the layer spinner once sat in the label
## column of a grid and shifted every row after it.
func test_paint_fields_carry_their_names_and_dropdowns_fill_their_row():
	assert_eq(_field_name(dock._spin_paint_layer), "Layer", "the layer spinner names itself")
	assert_eq(_field_name(dock._spin_brush_radius), "Radius")
	assert_eq(_field_name(dock._spin_tiling_u), "Tiling U")
	for ob in [dock._opt_paint_target, dock._opt_brush_source]:
		assert_eq(ob.size_flags_horizontal & Control.SIZE_EXPAND, Control.SIZE_EXPAND,
			"%s expands to fill its row" % ob.name)

## No help paragraph stays in any mode's controls: each moved into its mode
## tab's tooltip, after the tab's name and summary.
func test_help_text_lives_in_the_mode_tabs_tooltips():
	for mode in [PBMaterialDock.DockMode.MATERIAL, PBMaterialDock.DockMode.PAINT,
			PBMaterialDock.DockMode.STAMP, PBMaterialDock.DockMode.SPRITE,
			PBMaterialDock.DockMode.SHAPE, PBMaterialDock.DockMode.PARTICLE]:
		dock.set_dock_mode(mode)
		await wait_process_frames(1)
		for l in dock._body.find_children("*", "Label", true, false):
			if (l as Label).is_visible_in_tree():
				assert_lt((l as Label).text.length(), 100, "mode %d: no paragraph in the panel: '%s'" % [mode, (l as Label).text.left(60)])
	assert_true(dock._btn_mode_paint.tooltip_text.begins_with("Paint\n"), "the tab's name first")
	assert_true(dock._btn_mode_paint.tooltip_text.contains("Drag in the viewport to paint"), "then how Paint works")
	assert_true(dock._btn_mode_stamp.tooltip_text.contains("paste the image as a decal"))
	assert_true(dock._btn_mode_sprite.tooltip_text.contains("Placement (always armed"))
	assert_true(dock._btn_mode_particle.tooltip_text.contains("Placement (always armed"))
	assert_true(dock._btn_mode_shape.tooltip_text.contains("Drag on any surface"), "Shapes: the drag-base how-to")
	dock._opt_placement_style.select(dock._opt_placement_style.get_item_index(PBShapeCreator.PlacementStyle.EDGE))
	dock._opt_placement_style.item_selected.emit(dock._opt_placement_style.selected)
	assert_true(dock._btn_mode_shape.tooltip_text.contains("Click a start point"), "and it follows the placement style")

## The bottom line says what the mode uses, then the selection (the per-mode
## "Paint: …", "Stamp: …", "Emitter: …" labels are gone).
func test_status_line_names_the_active_item_and_the_selection():
	dock.paint_controller = PBPaintController.new()
	dock.set_dock_mode(PBMaterialDock.DockMode.PAINT)
	await wait_process_frames(1)
	var lines := dock._status_label.text.split("\n")
	assert_true(lines[0].begins_with("Brush · "), "the brush first: '%s'" % lines[0])
	assert_eq(lines[lines.size() - 1], "No PBMesh selected", "then the selection")
	dock.set_dock_mode(PBMaterialDock.DockMode.SHAPE)
	assert_true(dock._status_label.text.begins_with("Cube · drag a base"), "Shapes: the armed shape and what to do")

func test_material_sections_fold_and_remember():
	var titles: Array = []
	for f in dock._uv_and_tint_section.get_children():
		if f is FoldableContainer:
			titles.append((f as FoldableContainer).title)
	assert_eq(titles, ["Materials", "UV", "Tint", "Scrolling"], "the palette, then three foldable sections")
	var scrolling: FoldableContainer = dock._uv_and_tint_section.get_node("ScrollingSection")
	assert_true(scrolling.folded, "Scrolling starts folded")
	assert_false((dock._uv_and_tint_section.get_node("UVSection") as FoldableContainer).folded, "UV starts open")

## v0.9.192+sketchy.6: Shapes sits beside Material (both build geometry).
func test_shapes_tab_is_second():
	assert_eq(dock._mode_row.get_children(), [dock._btn_mode_mat, dock._btn_mode_shape, dock._btn_mode_paint,
		dock._btn_mode_stamp, dock._btn_mode_sprite, dock._btn_mode_particle])

## Shapes mode shows its shape palette only: the material palette belongs to
## the other tabs. The palette bar stays, without add and rescan.
func test_shapes_mode_hides_the_material_palette():
	dock.refresh_materials()
	dock.set_dock_mode(PBMaterialDock.DockMode.SHAPE)
	await wait_process_frames(1)
	assert_false(dock._material_list.is_visible_in_tree(), "no material palette in Shapes mode")
	assert_eq(dock._material_list.item_count, 0, "and no material items built for it")
	assert_true(dock._shape_list.is_visible_in_tree(), "the shapes show")
	assert_true(dock._filter_edit.is_visible_in_tree(), "the filter works on them")
	assert_false(dock._btn_add_material.visible, "no add material")
	dock.set_dock_mode(PBMaterialDock.DockMode.MATERIAL)
	await wait_process_frames(1)
	assert_true(dock._material_list.is_visible_in_tree(), "the Material tab has its palette")
	assert_gt(dock._material_list.item_count, 0, "with its items")

## v0.9.192+sketchy.10: the status line names the shape a click arms; it
## kept the previous shape until the mode or placement style changed.
## sketchy.16: the armed shape is the shape list's selected item.
func test_shape_click_updates_the_status_line_and_selection():
	dock.set_dock_mode(PBMaterialDock.DockMode.SHAPE)
	dock._select_shape(&"cube")
	assert_true(dock._mode_status.begins_with("Cube"), dock._mode_status)
	var ids := PBMaterialDock.shape_palette_ids()
	dock._shape_list.item_chosen.emit(ids.find(&"cylinder"))
	assert_true(dock._mode_status.begins_with("Cylinder"), "the status follows the click: " + dock._mode_status)
	assert_eq(dock._shape_list.get_selected_items(), PackedInt32Array([ids.find(&"cylinder")]), "its item is selected")

static func _field_name(r: Range) -> String:
	if r is SpinBox:
		return (r as SpinBox).prefix
	return str(r.get("label"))

## Palette cards lost their tooltips when the Sprite tab landed: the text was
## built and never assigned.
func test_every_palette_item_has_a_tooltip_naming_it():
	dock.refresh_materials()
	await wait_process_frames(1)
	assert_gt(dock._material_list.item_count, 0, "fixture: the palette has items")
	for i in dock._material_list.item_count:
		var tip := dock._material_list.get_item_tooltip(i)
		assert_true(tip.begins_with(dock._material_name(dock._palette_materials[i])), "item %d's tooltip names it" % i)
		assert_true(tip.contains("Left-click"), "item %d: it says what a click does" % i)

## The active paint texture's item is the list's selected one.
func test_active_paint_item_is_selected():
	dock.paint_controller = PBPaintController.new()
	dock.set_dock_mode(PBMaterialDock.DockMode.PAINT)
	await wait_process_frames(1)
	assert_not_null(dock.paint_controller.paint_texture, "fixture: Paint mode picks the first texture")
	var selected := dock._material_list.get_selected_items()
	assert_eq(selected.size(), 1, "exactly one item is selected")
	if selected.size() == 1:
		assert_eq(dock._material_list.get_item_icon(selected[0]), dock.paint_controller.paint_texture, "the active brush texture's")
		assert_true(dock._material_list.get_item_tooltip(selected[0]).contains("active paint brush"), "and its tooltip says so")

## The default material shows in the accent colour (as the Materials dock
## shows favorites), and its tooltip says so.
func test_default_material_is_marked():
	dock.refresh_materials()
	await wait_process_frames(1)
	var marked := 0
	for i in dock._material_list.item_count:
		if dock._material_list.get_item_tooltip(i).contains("default material"):
			marked += 1
			assert_eq(dock._material_list.get_item_custom_fg_color(i), dock._accent_color(), "in the accent colour")
	assert_eq(marked, 1, "one default item")

## Dragging an item carries the material, for the viewport's material drop.
func test_items_drag_their_material():
	dock.refresh_materials()
	await wait_process_frames(1)
	var data: Variant = dock._material_drag_data(0)
	assert_true(data is Dictionary and data["type"] == "poibuilder_material")
	assert_eq(data["material"], dock._palette_materials[0])

## The source menu (sketchy.17): PoiBuilder's palette or its favorites, or
## every material or the Materials dock's favorites. Material tab only.
func test_source_menu_offers_four_sources_in_the_material_tab():
	var menu := dock._source_button.get_popup()
	var labels := []
	for i in menu.item_count:
		if not menu.is_item_separator(i):
			labels.append(menu.get_item_text(i))
			assert_true(menu.is_item_radio_checkable(i), "%s is a radio item" % menu.get_item_text(i))
	assert_eq(labels, ["PoiBuilder Materials", "PoiBuilder Favorites", "All Materials", "All Favorites"])
	assert_true(menu.is_item_checked(menu.get_item_index(PBMaterialDock.PaletteSource.POIBUILDER)), "PoiBuilder's first")
	assert_true(dock._source_button.visible, "shown in the Material tab")
	dock.set_dock_mode(PBMaterialDock.DockMode.PAINT)
	assert_false(dock._source_button.visible, "not in Paint (textures, not materials)")
	dock.set_dock_mode(PBMaterialDock.DockMode.MATERIAL)
	assert_true(dock._source_button.visible)

## Favorites: the right-click menu adds one; PoiBuilder Favorites shows only them.
func test_poibuilder_favorites():
	dock.refresh_materials()
	await wait_process_frames(1)
	var all := dock._material_list.item_count
	assert_gt(all, 1, "fixture: the palette has items")
	var mat: Material = dock._palette_entry_material(1)
	var path := dock._get_material_or_texture_path(mat)
	dock._show_context_menu(mat, Vector2.ZERO)
	var item := dock._context_menu.get_item_index(8)
	assert_gte(item, 0, "the right-click menu offers favorites")
	assert_eq(dock._context_menu.get_item_text(item), "Add to Favorites")
	dock._context_menu.hide()
	dock._on_context_menu_id_pressed(8)
	assert_eq(dock.favorites(), [path], "added")
	dock.set_palette_source(PBMaterialDock.PaletteSource.POIBUILDER_FAVORITES)
	assert_eq(dock._material_list.item_count, 1, "only the favorite shows")
	assert_eq(dock._palette_entry_material(0), mat)
	assert_true(dock._material_list.get_item_tooltip(0).contains("Favorite"))
	dock.set_favorite(path, false)
	assert_eq(dock._material_list.item_count, 0, "taken off")
	dock.set_palette_source(PBMaterialDock.PaletteSource.POIBUILDER)
	assert_eq(dock._material_list.item_count, all, "back to the whole palette")

## The All sources list files, loaded when used.
func test_all_sources_load_their_files_when_used():
	dock._palette_materials = [PBMaterialDock.DEFAULT_MATERIAL_PATH]
	var mat := dock._palette_entry_material(0)
	assert_true(mat is Material, "a path entry loads its material")
	var data: Variant = dock._material_drag_data(0)
	assert_eq(data["material"], mat, "and drags it")
	assert_eq(data["files"], PackedStringArray([PBMaterialDock.DEFAULT_MATERIAL_PATH]))
	dock.set_palette_source(PBMaterialDock.PaletteSource.ALL)
	dock._show_context_menu(mat, Vector2.ZERO)
	assert_eq(dock._context_menu.get_item_index(8), -1, "the All sources leave favorites to the Materials dock")
	dock._context_menu.hide()
	dock.set_palette_source(PBMaterialDock.PaletteSource.POIBUILDER)

## sketchy.18: each tab is an accordion of standard FoldableContainers, its
## palette (bar and list) the first section, titled for the tab.
func test_each_tab_is_an_accordion_led_by_its_palette():
	var expect := {
		PBMaterialDock.DockMode.MATERIAL: ["Materials", "UV", "Tint", "Scrolling"],
		PBMaterialDock.DockMode.PAINT: ["Textures", "Brush"],
		PBMaterialDock.DockMode.STAMP: ["Stamps", "Stamp"],
		PBMaterialDock.DockMode.SPRITE: ["Sprites", "Active Sprite"],
		PBMaterialDock.DockMode.SHAPE: ["Shapes", "Placement"],
		PBMaterialDock.DockMode.PARTICLE: ["Emitters"],
	}
	for mode in expect:
		dock.set_dock_mode(mode)
		var section := dock._mode_section(mode)
		var titles: Array = []
		for c in section.get_children():
			assert_true(c is FoldableContainer, "mode %d: %s is a FoldableContainer" % [mode, c.name])
			if c is FoldableContainer:
				titles.append((c as FoldableContainer).title)
		assert_eq(titles, expect[mode], "mode %d's accordion" % mode)
		assert_true(dock._palette_fold.is_ancestor_of(dock._filter_edit), "the palette bar is in the palette's section")
		assert_true(dock._active_palette().is_visible_in_tree(), "mode %d: its palette shows" % mode)
	# Folding the palette hides the bar and the list.
	dock.set_dock_mode(PBMaterialDock.DockMode.MATERIAL)
	dock._palette_fold.folded = true
	await wait_process_frames(1)
	assert_false(dock._material_list.is_visible_in_tree(), "folded: the list hides")
	assert_false(dock._filter_edit.is_visible_in_tree(), "and the bar")
	dock._palette_fold.folded = false
	# Side by side (bottom panel): the palette's section has the left column.
	dock.set_horizontal_layout(true)
	assert_eq(dock._palette_fold.get_parent(), dock._palette_box, "in the palette column")
	assert_true(dock._palette_box.visible)
	dock.set_horizontal_layout(false)
	assert_eq(dock._palette_fold.get_parent(), dock._uv_and_tint_section, "back at the head of the tab")
	assert_false(dock._palette_box.visible, "the empty column hides")

## Every ScrollContainer under `node`, skipping internal children (an
## OptionButton's popup list scrolls inside its own window).
static func _collect_scrolls(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is ScrollContainer:
			out.append(child)
		_collect_scrolls(child, out)
