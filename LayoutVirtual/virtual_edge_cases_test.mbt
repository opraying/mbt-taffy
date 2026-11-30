///|
test "Fenwick 10k variable-height prefix, find, and point updates" {
  let n = 10000
  let sizes : Array[Double] = Array::make(n, 0.0)
  let mut expected_total = 0.0
  for i in 0..<n {
    let h = 24.0 + (i % 7).to_double() * 8.0
    sizes[i] = h
    expected_total = expected_total + h
  }
  let fw = @LayoutVirtual.Fenwick::from_sizes(sizes)
  assert_eq(fw.length(), n)
  assert_true((fw.total() - expected_total).abs() < 1.0e-6)
  // Spot-check prefix & find roundtrip across the range
  for idx in [0, 1, 17, 511, 512, 4095, 9999] {
    let off = fw.prefix(idx)
    assert_eq(fw.find(off), idx)
    assert_eq(fw.find(off + sizes[idx] * 0.5), idx)
  }
  // Point update propagates in O(log N)
  fw.add(500, 100.0)
  assert_true((fw.total() - (expected_total + 100.0)).abs() < 1.0e-6)
  assert_true(
    (fw.prefix(501) - fw.prefix(500) - (sizes[500] + 100.0)).abs() < 1.0e-6,
  )
}

///|
test "ListState windowing, overscan, anchor preservation, and overlay flip/shift" {
  let st = @LayoutVirtual.ListState::new()
  st.set_count(500U)
  st.set_estimated(40.0)
  st.viewport = 200.0
  st.offset = 400.0
  let u1 = st.update_window()
  assert_true(u1.binds.length() > 0)
  assert_false(u1.edges.end)
  // Measuring an item above the viewport preserves visual anchor via delta
  let before_at = st.item_at(10U)
  let delta = st.measured(5U, 80.0)
  assert_eq(delta, 40.0)
  assert_eq(st.item_at(10U), before_at + 40.0)

  // Overlay placement flips from Bottom to Top when anchor is near viewport bottom
  let vp = @Layout.Rect::new(x=0.0, y=0.0, w=400.0, h=300.0)
  let anchor = @Layout.Rect::new(x=350.0, y=260.0, w=40.0, h=30.0)
  let cfg : @LayoutVirtual.OverlayConfig = {
    ..@LayoutVirtual.OverlayConfig::default(),
    placement: @LayoutVirtual.OverlayBottom,
    offset: 8.0,
  }
  let placed = @LayoutVirtual.overlay_place(
    anchor,
    extent_w=120.0,
    extent_h=60.0,
    vp,
    cfg,
    rtl=false,
  )
  assert_eq(placed.placement, @LayoutVirtual.OverlayTop)
  // Clamped horizontally into [0, 400 - 120] = [0, 280]
  assert_eq(placed.origin_x, 280.0)
  // Placed above anchor: 260 - 8 - 60 = 192
  assert_eq(placed.origin_y, 192.0)
}
