## PBModeBanner: the hint centered over the 3D viewport, wrapping when it
## doesn't fit.
extends GutTest

func _banner_in(width: float) -> PBModeBanner:
	var host := Control.new()
	host.size = Vector2(width, 300)
	add_child_autofree(host)
	var banner := PBModeBanner.new()
	host.add_child(banner)
	return banner

## v0.9.192+sketchy.10: a hint wider than the viewport wraps inside it. Since
## the overlay split (sketchy.3) it was one line, off the right edge.
func test_a_long_hint_wraps_inside_the_viewport() -> void:
	var banner := _banner_in(400)
	banner.set_hint("Trim Walls: 3 wall face(s) chosen, but none produced a trim — pick faces that meet a floor or a ceiling, or press Esc to leave")
	banner._reposition()
	assert_lte(banner.position.x + banner.size.x, 400.0, "ends inside the viewport")
	assert_gte(banner.position.x, 0.0)
	assert_ne(banner.autowrap_mode, TextServer.AUTOWRAP_OFF, "wraps")
	assert_gt(banner.get_line_count(), 1)

func test_a_short_hint_stays_on_one_centered_line() -> void:
	var banner := _banner_in(800)
	banner.set_hint("Click to place")
	banner._reposition()
	assert_eq(banner.autowrap_mode, TextServer.AUTOWRAP_OFF)
	assert_almost_eq(banner.position.x + banner.size.x * 0.5, 400.0, 1.0, "centered")
