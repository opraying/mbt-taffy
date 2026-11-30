///|
/// Locks device-pixel snap via `@geom.Points::to_device_pixels` (Double.round
/// → Int). Same as layout-engine `roundf` = `floor(x + 0.5)`: 10.5 → 11, -10.5 → -10.
test "round_points_to_device scale 1 half-up" {
  assert_eq(@Layout.round_points_to_device(10.0, 1.0), 10.0)
  assert_eq(@Layout.round_points_to_device(10.4, 1.0), 10.0)
  assert_eq(@Layout.round_points_to_device(10.5, 1.0), 11.0)
  assert_eq(@Layout.round_points_to_device(10.6, 1.0), 11.0)
  assert_eq(@Layout.round_points_to_device(-10.5, 1.0), -10.0)
}

///|
test "round_points_to_device scale 2" {
  // 10.25 pt × 2 = 20.5 px → 21 → 10.5 pt
  assert_eq(@Layout.round_points_to_device(10.25, 2.0), 10.5)
  // 10.0 pt × 2 = 20 → 10.0
  assert_eq(@Layout.round_points_to_device(10.0, 2.0), 10.0)
  // 0.4 pt × 2 = 0.8 → 1 px → 0.5 pt
  assert_eq(@Layout.round_points_to_device(0.4, 2.0), 0.5)
}

///|
test "round_points_to_device scale 1.5" {
  // 10.0 × 1.5 = 15 → 10.0
  assert_eq(@Layout.round_points_to_device(10.0, 1.5), 10.0)
  // 10.2 × 1.5 = 15.3 → 15 → 10.0
  assert_eq(@Layout.round_points_to_device(10.2, 1.5), 10.0)
  // 10.4 × 1.5 = 15.6 → 16 → 16/1.5
  assert_eq(@Layout.round_points_to_device(10.4, 1.5), 16.0 / 1.5)
}

///|
test "round_points_to_device non_positive scale is identity" {
  assert_eq(@Layout.round_points_to_device(3.7, 0.0), 3.7)
  assert_eq(@Layout.round_points_to_device(3.7, -2.0), 3.7)
}

///|
test "points_to_device_pixels mirrors geom" {
  assert_eq(@Layout.points_to_device_pixels(10.5, 2.0), 21)
  assert_eq(@Layout.points_to_device_pixels(10.5, 1.0), 11)
  assert_eq(@Layout.points_to_device_pixels(1.0, 0.0), 0)
}

///|
test "round_layout_box_to_device snaps xywh keeps order z clip" {
  let clip = @Layout.ClipRect::{ x: 1.0, y: 2.0, w: 3.0, h: 4.0, }
  let box_ : @Layout.LayoutBox = {
    order: 7U,
    z_index: -2,
    x: 10.25,
    y: 0.4,
    width: 10.5,
    height: 3.2,
    clip: Some(clip),
  }
  let rounded = @Layout.round_layout_box_to_device(box_, 2.0)
  assert_eq(rounded.order, 7U)
  assert_eq(rounded.z_index, -2)
  assert_eq(rounded.x, 10.5)
  assert_eq(rounded.y, 0.5)
  // 10.5 × 2 = 21 → 10.5
  assert_eq(rounded.width, 10.5)
  // 3.2 × 2 = 6.4 → 6 → 3.0
  assert_eq(rounded.height, 3.0)
  assert_eq(rounded.clip, Some(clip))
  // method form
  assert_eq(box_.round_to_device_pixels(2.0), rounded)
}

///|
test "round_layout_box_to_device scale 1 matches roundf on each edge" {
  let box_ : @Layout.LayoutBox = {
    order: 0U,
    z_index: 0,
    x: 1.4,
    y: 2.5,
    width: 3.6,
    height: 4.5,
    clip: None,
  }
  let r = @Layout.round_layout_box_to_device(box_, 1.0)
  assert_eq(r.x, 1.0)
  assert_eq(r.y, 3.0)
  assert_eq(r.width, 4.0)
  assert_eq(r.height, 5.0)
}

///|
test "snap_pixel 1/64 px and span eliminate seams at 2.625 fractional DPI" {
  // 28.0 * 2.625 = 73.5 -> snaps cleanly to 74 even with float noise
  assert_eq(@Layout.snap_pixel(28.0, 2.625), 74.0)
  assert_eq(@Layout.snap_pixel(28.0 - 1.0e-7, 2.625), 74.0)
  assert_eq(@Layout.snap_pixel(-10.5, 1.0), -10.0)

  // Three adjacent flex boxes of width 10.3 at 2.625x:
  // sum of span widths equals span(0, 30.9, 2.625) with zero subpixel gap.
  let w = 10.3
  let r = 2.625
  let s0 = @Layout.span(0.0, w, r)
  let s1 = @Layout.span(w, 2.0 * w, r)
  let s2 = @Layout.span(2.0 * w, 3.0 * w, r)
  let total = @Layout.span(0.0, 3.0 * w, r)
  assert_true((s0 + s1 + s2 - total).abs() < 1.0e-12)
}

///|
test "same_snap detects whole-device-pixel scroll shifts" {
  // At 2.0x scale, 10.0pt and 10.5pt differ by 1 whole device pixel.
  assert_true(@Layout.same_snap(10.0, 4.0, 10.5, 8.0, 2.0))
  // 10.0pt and 10.25pt differ by 0.5 device pixel -> different snap.
  assert_false(@Layout.same_snap(10.0, 4.0, 10.25, 4.0, 2.0))
}
