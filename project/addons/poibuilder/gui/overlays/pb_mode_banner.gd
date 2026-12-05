## PBModeBanner — small top-center hint over the 3D scene.
##
## A Label on a dark pill: the creation session's hint (what to do next) and
## its live extents / paint readout, or how to leave the active placement
## mode. Sized at the editor scale (it drew 14 px at any scale). Pure
## readout: MOUSE_FILTER_IGNORE, clicks pass through to the scene. Kept
## centered on the top edge by repositioning whenever the text or the host
## control resizes — anchors fought the dynamic width and could leave the
## label hanging off the viewport's left edge.
@tool
class_name PBModeBanner
extends Label

func _init() -> void:
	name = "PBModeBanner"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var ed_scale := PBIcons.editor_scale()
	add_theme_color_override("font_color", Color(0.95, 0.95, 0.95))
	add_theme_font_size_override("font_size", roundi(13 * ed_scale))
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(0.08, 0.08, 0.08, 0.82)
	pill.set_corner_radius_all(roundi(9 * ed_scale))
	pill.content_margin_left = 12 * ed_scale
	pill.content_margin_right = 12 * ed_scale
	pill.content_margin_top = 4 * ed_scale
	pill.content_margin_bottom = 5 * ed_scale
	add_theme_stylebox_override("normal", pill)
	z_index = 90

func _ready() -> void:
	var host := _host_control()
	if host != null and not host.resized.is_connected(_reposition):
		host.resized.connect(_reposition)

## The label is parented to the 3D viewport host (a plain Control).
func _host_control() -> Control:
	return get_parent() as Control

## Shows the banner with `text`, or hides it when empty. `accent` is unused
## (kept for call compatibility) — the style matches the size overlay.
func set_hint(text: String, _accent: Color = Color.WHITE) -> void:
	self.text = text
	visible = text != ""
	_reposition.call_deferred()

## Centered on the host's top edge. A hint wider than the viewport wraps at its
## width (less a margin each side) instead of running off the right edge: the
## overlay row it came from wrapped (the Trim Walls hint is ~130 characters).
func _reposition() -> void:
	var host := _host_control()
	if host == null:
		return
	var margin := 8.0 * PBIcons.editor_scale()
	var max_w := maxf(host.size.x - margin * 2.0, 100.0)
	# The one-line width first; wrap only what doesn't fit.
	autowrap_mode = TextServer.AUTOWRAP_OFF
	custom_minimum_size = Vector2.ZERO
	reset_size()
	if size.x > max_w:
		autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		custom_minimum_size.x = max_w
		reset_size()
	position = Vector2(maxf(margin, (host.size.x - size.x) * 0.5), margin)
