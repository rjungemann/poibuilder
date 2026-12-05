## PBPaletteList — one of the PoiBuilder dock's palettes (materials, paint
## textures, stamps, sprites, emitters, shapes), shown the way the editor's
## FileSystem dock shows files: a native ItemList of previews with their names
## under them, or (list view) a list with small icons.
##
## User feedback (sketchy.16): the palettes were grids of button cards sized
## by a tiny slider; they should work, and look, like the Materials dock in
## Lost Histories. So, as there: a pinch or Ctrl+scroll (Cmd on macOS) zooms
## the previews, or in list view its icons, and the right-click menu over
## empty space zooms in steps or back to actual size (the editor's thumbnail
## size). Each palette keeps its view and its zooms per project
## (EditorSettings project metadata), under its key.
##
## The list is as tall as its items (auto_height): the dock scrolls it
## together with the tools below.
@tool
class_name PBPaletteList
extends ItemList

## A left click on an item.
signal item_chosen(index: int)
## A right click on an item.
signal item_context_requested(index: int, screen_position: Vector2)
## The view (grid or list) changed: the owner fills the items again (list
## view may show other text).
signal view_changed

const META_SECTION := "poibuilder_dock"
const ZOOM_MIN := 0.5
const ZOOM_MAX := 3.0
const ZOOM_STEP := 1.25
## How long after the last zoom it is saved: a pinch zooms many times a second.
const ZOOM_SAVE_DELAY := 0.5
enum { ZOOM_IN, ZOOM_OUT, ACTUAL_SIZE }

## Which palette this is: its view and zooms are kept under this key.
var key := ""
## List view: one item a row, small icons.
var as_list := false
## Index -> drag data (null for none). Unset, items do not drag.
var drag_provider := Callable()
## How far each view is zoomed: 1 is the editor's thumbnail size (grid) or
## its icon size (list).
var _zoom := {grid = 1.0, list = 1.0}
var _zoom_menu := PopupMenu.new()
var _zoom_saver := Timer.new()

func _init() -> void:
	auto_height = true
	allow_rmb_select = true
	select_mode = ItemList.SELECT_SINGLE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	focus_mode = Control.FOCUS_NONE
	item_clicked.connect(_on_item_clicked)
	empty_clicked.connect(_on_empty_clicked)
	gui_input.connect(_on_gui_input)
	set_drag_forwarding(_drag_data, Callable(), Callable())
	_zoom_menu.add_item("Zoom In", ZOOM_IN)
	_zoom_menu.add_item("Zoom Out", ZOOM_OUT)
	_zoom_menu.add_item("Actual Size", ACTUAL_SIZE)
	_zoom_menu.id_pressed.connect(_on_zoom_menu_id_pressed)
	add_child(_zoom_menu)
	_zoom_saver.one_shot = true
	_zoom_saver.wait_time = ZOOM_SAVE_DELAY
	_zoom_saver.timeout.connect(_save_zoom)
	add_child(_zoom_saver)
	_layout()

func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE and not _zoom_saver.is_stopped():
		_zoom_saver.stop()
		_save_zoom()

## Names the palette and loads its view and zooms.
func set_key(palette_key: String) -> void:
	key = palette_key
	as_list = bool(_load_meta("list", false))
	var zoom: Variant = _load_meta("zoom", {})
	if zoom is Dictionary:
		for view in _zoom:
			_zoom[view] = clampf(float(zoom.get(view, 1.0)), ZOOM_MIN, ZOOM_MAX)
	_layout()

func set_as_list(on: bool) -> void:
	if on == as_list:
		return
	as_list = on
	_save_meta("list", on)
	_layout()
	view_changed.emit()

## How far the current view is zoomed: 1 is actual size.
func get_zoom() -> float:
	return _zoom[_view()]

## Zooms the current view (kept between ZOOM_MIN and ZOOM_MAX) and keeps it.
func set_zoom(zoom: float) -> void:
	zoom = clampf(zoom, ZOOM_MIN, ZOOM_MAX)
	# Stepping back from a step lands on actual size, give or take.
	if is_equal_approx(zoom, 1.0):
		zoom = 1.0
	if zoom == _zoom[_view()]:
		return
	_zoom[_view()] = zoom
	_layout()
	if is_inside_tree():
		_zoom_saver.start()
	else:
		_save_zoom()

## The edge of a preview at the current zoom, in pixels.
func icon_edge() -> int:
	return fixed_icon_size.x

func _view() -> String:
	return "list" if as_list else "grid"

## Lays the items out as previews or a list, as far as it is zoomed. A preview
## is the editor's thumbnail size at its scale, so that is actual size.
func _layout() -> void:
	var scale := PBIcons.editor_scale()
	var zoom := get_zoom()
	if as_list:
		var icon := roundi(16 * scale * zoom)
		icon_mode = ItemList.ICON_MODE_LEFT
		max_columns = 1
		same_column_width = false
		fixed_column_width = 0
		max_text_lines = 1
		fixed_icon_size = Vector2i(icon, icon)
	else:
		var thumbnail := roundi(_thumbnail_size() * scale * zoom)
		icon_mode = ItemList.ICON_MODE_TOP
		max_columns = 0
		same_column_width = true
		fixed_column_width = roundi(thumbnail * 1.5)
		max_text_lines = 2
		fixed_icon_size = Vector2i(thumbnail, thumbnail)

static func _thumbnail_size() -> int:
	var settings := EditorInterface.get_editor_settings() if Engine.is_editor_hint() else null
	if settings != null and settings.has_setting("filesystem/file_dialog/thumbnail_size"):
		return int(settings.get_setting("filesystem/file_dialog/thumbnail_size"))
	return 64

func _on_item_clicked(index: int, at_position: Vector2, mouse_button_index: int) -> void:
	if mouse_button_index == MOUSE_BUTTON_LEFT:
		item_chosen.emit(index)
	elif mouse_button_index == MOUSE_BUTTON_RIGHT:
		item_context_requested.emit(index, get_screen_position() + at_position)

func _on_empty_clicked(at_position: Vector2, mouse_button_index: int) -> void:
	if mouse_button_index != MOUSE_BUTTON_RIGHT:
		return
	var zoom := get_zoom()
	_zoom_menu.set_item_disabled(_zoom_menu.get_item_index(ZOOM_IN), zoom >= ZOOM_MAX)
	_zoom_menu.set_item_disabled(_zoom_menu.get_item_index(ZOOM_OUT), zoom <= ZOOM_MIN)
	_zoom_menu.set_item_disabled(_zoom_menu.get_item_index(ACTUAL_SIZE), zoom == 1.0)
	var theme := EditorInterface.get_editor_theme() if Engine.is_editor_hint() else null
	if theme != null:
		_zoom_menu.set_item_icon(_zoom_menu.get_item_index(ZOOM_IN), theme.get_icon("ZoomMore", "EditorIcons"))
		_zoom_menu.set_item_icon(_zoom_menu.get_item_index(ZOOM_OUT), theme.get_icon("ZoomLess", "EditorIcons"))
	_zoom_menu.position = Vector2i(get_screen_position() + at_position)
	_zoom_menu.reset_size()
	_zoom_menu.popup()

func _on_zoom_menu_id_pressed(id: int) -> void:
	match id:
		ZOOM_IN:
			set_zoom(get_zoom() * ZOOM_STEP)
		ZOOM_OUT:
			set_zoom(get_zoom() / ZOOM_STEP)
		ACTUAL_SIZE:
			set_zoom(1.0)

## A pinch, or Ctrl+scroll (Cmd on macOS), zooms rather than scrolls. A plain
## wheel is left to the dock's scroll.
func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMagnifyGesture:
		set_zoom(get_zoom() * event.factor)
		accept_event()
	elif event is InputEventMouseButton and event.pressed and event.is_command_or_control_pressed() \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		# Half a step a notch; a trackpad's scroll says how far it went.
		var notches: float = event.factor if event.factor > 0.0 else 1.0
		var by := pow(ZOOM_STEP, notches / 2.0)
		set_zoom(get_zoom() * (by if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / by))
		accept_event()

func _drag_data(at_position: Vector2) -> Variant:
	if not drag_provider.is_valid():
		return null
	var index := get_item_at_position(at_position, true)
	if index < 0:
		return null
	var data: Variant = drag_provider.call(index)
	if data == null:
		return null
	var preview := HBoxContainer.new()
	var icon := TextureRect.new()
	icon.texture = get_item_icon(index)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(32, 32) * PBIcons.editor_scale()
	preview.add_child(icon)
	var label := Label.new()
	label.text = get_item_text(index)
	preview.add_child(label)
	set_drag_preview(preview)
	return data

func _save_zoom() -> void:
	_save_meta("zoom", _zoom.duplicate())

func _load_meta(name: String, default_value: Variant) -> Variant:
	var settings := EditorInterface.get_editor_settings() if Engine.is_editor_hint() else null
	if settings == null or key.is_empty():
		return default_value
	return settings.get_project_metadata(META_SECTION, "%s_%s" % [key, name], default_value)

func _save_meta(name: String, value: Variant) -> void:
	var settings := EditorInterface.get_editor_settings() if Engine.is_editor_hint() else null
	if settings != null and not key.is_empty():
		settings.set_project_metadata(META_SECTION, "%s_%s" % [key, name], value)
