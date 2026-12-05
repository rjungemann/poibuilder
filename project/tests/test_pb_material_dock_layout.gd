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
	assert_true(dock._body_scroll.is_ancestor_of(dock._material_grid), "the palette scrolls with the body")
	assert_true(dock._body_scroll.is_ancestor_of(dock._uv_and_tint_section), "so do the tools")
	assert_true(dock._body_scroll.is_ancestor_of(dock._shape_palette_grid), "and the shape palette")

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

func test_thumbnail_size_resizes_cards_in_place_and_clamps():
	dock.refresh_materials()
	await wait_process_frames(1)
	var cards := dock._material_grid.get_children()
	if cards.is_empty():
		fail_test("fixture: the palette has no cards (default material missing?)")
		return
	dock.set_thumbnail_size(96)
	assert_eq(dock.get_thumbnail_size(), 96)
	for c in cards:
		assert_eq((c as Control).custom_minimum_size, Vector2(96, 96), "material card follows the size")
	for c in dock._shape_palette_grid.get_children():
		assert_eq((c as Control).custom_minimum_size, Vector2(96, 96), "shape card follows the size")
	assert_eq(dock._thumb_slider.value, 96.0, "slider mirrors the size")
	await wait_process_frames(1)
	assert_gte(dock._material_grid.get_combined_minimum_size().y, 96.0, "the palette is as tall as its cards")
	dock.set_thumbnail_size(5)
	assert_eq(dock.get_thumbnail_size(), PBMaterialDock.THUMB_MIN, "clamped to the minimum")
	dock.set_thumbnail_size(10000)
	assert_eq(dock.get_thumbnail_size(), PBMaterialDock.THUMB_MAX, "clamped to the maximum")
	# Rebuilt cards (mode switch) are born at the current size.
	dock.set_thumbnail_size(48)
	dock.set_dock_mode(PBMaterialDock.DockMode.SHAPE)
	dock.set_dock_mode(PBMaterialDock.DockMode.MATERIAL)
	await wait_process_frames(1)
	for c in dock._material_grid.get_children():
		if not c.is_queued_for_deletion():
			assert_eq((c as Control).custom_minimum_size, Vector2(48, 48), "rebuilt card born at the current size")

func test_ctrl_wheel_over_the_palette_resizes_cards():
	dock.set_thumbnail_size(64)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP
	ev.pressed = true
	# Ctrl on Linux/Windows, Cmd on macOS (is_command_or_control_pressed reads
	# meta there, so ctrl_pressed alone failed this test on a Mac).
	ev.command_or_control_autoremap = true
	dock._on_palette_gui_input(ev)
	assert_eq(dock.get_thumbnail_size(), 64 + PBMaterialDock.THUMB_STEP, "Ctrl+wheel up grows the cards")
	ev.button_index = MOUSE_BUTTON_WHEEL_DOWN
	dock._on_palette_gui_input(ev)
	assert_eq(dock.get_thumbnail_size(), 64, "Ctrl+wheel down shrinks them")
	ev.command_or_control_autoremap = false
	dock._on_palette_gui_input(ev)
	assert_eq(dock.get_thumbnail_size(), 64, "a plain wheel is left to scrolling")

func test_filter_hides_non_matching_cards():
	dock.refresh_materials()
	await wait_process_frames(1)
	var cards: Array = []
	for c in dock._material_grid.get_children():
		if not c.is_queued_for_deletion():
			cards.append(c)
	if cards.size() < 2:
		fail_test("fixture: need at least two palette cards, got %d" % cards.size())
		return
	var target: String = str(cards[0].get_meta("pb_card_name")).split(" ")[0]
	dock._filter_edit.text = target
	dock._filter_edit.text_changed.emit(target)
	var shown := 0
	for c in cards:
		if c.visible:
			shown += 1
			assert_true(str(c.get_meta("pb_card_name")).contains(target.to_lower()), "a shown card matches")
	assert_gt(shown, 0, "the matching card stays")
	assert_lt(shown, cards.size(), "non-matching cards hide")
	dock._filter_edit.text = ""
	dock._filter_edit.text_changed.emit("")
	for c in cards:
		assert_true(c.visible, "clearing the filter shows everything")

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
	assert_eq(titles, ["UV", "Tint", "Scrolling"], "three foldable sections")
	var scrolling: FoldableContainer = dock._uv_and_tint_section.get_node("ScrollingSection")
	assert_true(scrolling.folded, "Scrolling starts folded")
	assert_false((dock._uv_and_tint_section.get_node("UVSection") as FoldableContainer).folded, "UV starts open")

## v0.9.192+sketchy.6: Shapes sits beside Material (both build geometry).
func test_shapes_tab_is_second():
	assert_eq(dock._mode_row.get_children(), [dock._btn_mode_mat, dock._btn_mode_shape, dock._btn_mode_paint,
		dock._btn_mode_stamp, dock._btn_mode_sprite, dock._btn_mode_particle])

## Shapes mode shows its shape cards only: the material palette (filter row
## and cards) belongs to the Material tab.
func test_shapes_mode_hides_the_material_palette():
	dock.refresh_materials()
	dock.set_dock_mode(PBMaterialDock.DockMode.SHAPE)
	await wait_process_frames(1)
	assert_false(dock._palette_box.visible, "no material palette in Shapes mode")
	assert_eq(_live_cards().size(), 0, "and no material cards built for it")
	assert_true(dock._shape_palette_grid.is_visible_in_tree(), "the shape cards show")
	dock.set_dock_mode(PBMaterialDock.DockMode.MATERIAL)
	await wait_process_frames(1)
	assert_true(dock._palette_box.visible, "the Material tab has its palette")
	assert_gt(_live_cards().size(), 0, "with its cards")

## v0.9.192+sketchy.10: the status line names the shape a card click arms;
## it kept the previous shape until the mode or placement style changed.
func test_shape_card_click_updates_the_status_line():
	dock.set_dock_mode(PBMaterialDock.DockMode.SHAPE)
	dock._select_shape(&"cube")
	assert_true(dock._mode_status.begins_with("Cube"), dock._mode_status)
	dock._select_shape(&"cylinder")
	assert_true(dock._mode_status.begins_with("Cylinder"), "the status follows the click: " + dock._mode_status)

static func _field_name(r: Range) -> String:
	if r is SpinBox:
		return (r as SpinBox).prefix
	return str(r.get("label"))

## Palette cards lost their tooltips when the Sprite tab landed: the text was
## built and never assigned.
func test_every_palette_card_has_a_tooltip_naming_it():
	dock.refresh_materials()
	await wait_process_frames(1)
	var cards := _live_cards()
	assert_gt(cards.size(), 0, "fixture: the palette has cards")
	for b: Button in cards:
		assert_false(b.tooltip_text.is_empty(), "%s has a tooltip" % b.get_meta("pb_card_name"))
		assert_true(b.tooltip_text.contains("Left-click"), "%s: it says what a click does" % b.get_meta("pb_card_name"))

## The active paint texture's card is outlined (like the Shapes palette's
## selected card), not badged with an emoji that hung past its corner.
func test_active_paint_card_is_outlined_without_a_badge():
	dock.paint_controller = PBPaintController.new()
	dock.set_dock_mode(PBMaterialDock.DockMode.PAINT)
	await wait_process_frames(1)
	assert_not_null(dock.paint_controller.paint_texture, "fixture: Paint mode picks the first texture")
	var outlined: Array = []
	for b: Button in _live_cards():
		for child in b.get_children():
			assert_false(child is Label and (child as Label).text in ["🖌", "⎘", "🌲", "✨"], "no emoji badge on a card")
		if b.has_theme_stylebox_override("normal"):
			outlined.append(b)
	assert_eq(outlined.size(), 1, "exactly one card is outlined")
	if outlined.size() == 1:
		assert_eq((outlined[0] as Button).icon, dock.paint_controller.paint_texture, "the active brush texture's card")
		assert_true((outlined[0] as Button).tooltip_text.contains("active paint brush"), "and its tooltip says so")

## The default material's star sits small in its card's top-left corner
## (as a "★" Label, the fallback font's wide glyph box centred it on the
## thumbnail).
func test_default_star_is_a_small_corner_icon():
	dock.refresh_materials()
	await wait_process_frames(1)
	var badges: Array = []
	for b: Button in _live_cards():
		var badge := b.get_node_or_null("DefaultBadge")
		if badge != null:
			badges.append(badge)
			assert_true(b.tooltip_text.contains("default material"), "the default card's tooltip says so")
	assert_eq(badges.size(), 1, "one default card")
	if badges.size() == 1:
		var star: TextureRect = badges[0]
		assert_not_null(star.texture, "drawn from an icon, not a font glyph")
		assert_lte(star.position.x + star.position.y, 8.0, "in the corner: %s" % star.position)
		assert_lte(star.size.x, 16.0, "small: %s" % star.size)

func _live_cards() -> Array:
	var out: Array = []
	for c in dock._material_grid.get_children():
		if c is Button and not c.is_queued_for_deletion():
			out.append(c)
	return out

## Every ScrollContainer under `node`, skipping internal children (an
## OptionButton's popup list scrolls inside its own window).
static func _collect_scrolls(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is ScrollContainer:
			out.append(child)
		_collect_scrolls(child, out)
