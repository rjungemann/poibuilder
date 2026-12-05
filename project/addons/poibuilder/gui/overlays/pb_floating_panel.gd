## PBFloatingPanel — a small PoiBuilder panel floating over the 3D viewport,
## in the overlay's look: the engine's viewport-info panel style and a header
## with the logo, a title and a close button. It is dragged by its header and
## kept inside the viewport.
##
## Each surface that floats gets a panel of its own (user feedback: the
## overlay stacked unrelated sections into one box under one title). Grid
## Settings floats in one (its popover's float button), and the Merge by
## Distance and Auto Smooth sessions show their settings in one.
##
## It opens under the toolbar button that asked for it (open_under), unless
## the user has dragged it somewhere, which it then remembers.
@tool
class_name PBFloatingPanel
extends PanelContainer

## The close button (or Esc while the panel has focus). The owner decides
## what closing means and calls close().
signal close_requested

## Margin from the viewport edges.
const PADDING := 6.0

var title_label: Label
## Where the content goes (set_content).
var body: VBoxContainer
var _close_btn: Button
var _dragging := false
## True once the user has dragged the panel: open_under keeps that spot.
var _user_placed := false

func _init(title: String = "") -> void:
	name = "PBFloatingPanel"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build(title)

func _build(title: String) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	add_child(box)

	var header_bar := PanelContainer.new()
	header_bar.name = "HeaderBar"
	var header_style := StyleBoxFlat.new()
	header_style.bg_color = Color(0.14, 0.16, 0.20, 0.9)
	header_style.set_corner_radius_all(4)
	header_style.content_margin_left = 6
	header_style.content_margin_right = 4
	header_style.content_margin_top = 2
	header_style.content_margin_bottom = 2
	header_bar.add_theme_stylebox_override("panel", header_style)
	box.add_child(header_bar)

	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 6)
	header.mouse_filter = Control.MOUSE_FILTER_STOP
	header.mouse_default_cursor_shape = Control.CURSOR_MOVE
	header.tooltip_text = "Drag to move"
	header.gui_input.connect(_on_header_gui_input)
	header_bar.add_child(header)

	var logo := TextureRect.new()
	logo.texture = PBIcons.load_icon("pb_logo.svg")
	logo.custom_minimum_size = Vector2(16, 16) * PBIcons.editor_scale()
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(logo)

	title_label = Label.new()
	title_label.name = "Title"
	title_label.text = title
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(title_label)

	_close_btn = Button.new()
	_close_btn.name = "CloseButton"
	_close_btn.flat = true
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.tooltip_text = "Close"
	_close_btn.pressed.connect(func(): close_requested.emit())
	header.add_child(_close_btn)

	body = VBoxContainer.new()
	body.name = "Body"
	body.add_theme_constant_override("separation", 4)
	box.add_child(body)

func _notification(what: int) -> void:
	# On entering the tree only: overriding our own panel style notifies a
	# theme change, which would land here again.
	if what == NOTIFICATION_ENTER_TREE:
		# The engine's viewport-info panel and close icon, when the editor
		# theme is there (headless tests have none: a ✕ caption instead).
		var theme := EditorInterface.get_editor_theme() if Engine.is_editor_hint() else null
		if theme != null and theme.has_stylebox("Information3dViewport", "EditorStyles"):
			add_theme_stylebox_override("panel", theme.get_stylebox("Information3dViewport", "EditorStyles"))
		var close_icon: Texture2D = theme.get_icon("Close", "EditorIcons") if theme != null else null
		_close_btn.icon = close_icon
		_close_btn.text = "" if close_icon != null else "✕"

## Puts `content` in the panel's body (replacing what was there; the old
## content is removed, not freed — its owner may want it back).
func set_content(content: Control) -> void:
	for c in body.get_children():
		body.remove_child(c)
	if content.get_parent() != null:
		content.get_parent().remove_child(content)
	body.add_child(content)
	reset_size()

func set_title(text: String) -> void:
	title_label.text = text

## Shows the panel under `anchor` (a toolbar button above the viewport), at
## the top of the viewport and lined up with the button, or where the user
## last dragged it.
func open_under(anchor: Control) -> void:
	visible = true
	reset_size()
	if not _user_placed:
		var parent_ctl := get_parent() as Control
		var x := PADDING
		if anchor != null and anchor.is_inside_tree() and parent_ctl != null:
			x = anchor.get_global_rect().position.x - parent_ctl.get_global_rect().position.x
		position = Vector2(x, PADDING)
	_clamp.call_deferred()

func close() -> void:
	visible = false
	_dragging = false

func _on_header_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		position += event.relative
		_user_placed = true
		_clamp()
		accept_event()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close_requested.emit()
		accept_event()

## Keeps the panel inside its parent (the 3D viewport's container).
func _clamp() -> void:
	var parent_ctl := get_parent() as Control
	if parent_ctl == null:
		return
	var max_pos := (parent_ctl.size - size - Vector2(PADDING, PADDING)).max(Vector2(PADDING, PADDING))
	position = position.clamp(Vector2(PADDING, PADDING), max_pos)
