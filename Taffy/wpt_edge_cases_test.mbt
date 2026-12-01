///|
test "WPT RTL flexbox row reverses visual x placement with gap and padding" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(@Taffy.LayoutStyle::fixed(60.0, 30.0))
  let b = tree.new_leaf(@Taffy.LayoutStyle::fixed(40.0, 30.0))
  let root = tree.new_with_children(
    {
      ..@Taffy.LayoutStyle::flex_row(),
      writing_direction: @Taffy.Rtl,
      width: @Taffy.Length(220.0),
      height: @Taffy.Length(50.0),
      padding: @Taffy.Edges::symmetric(horizontal=10.0, vertical=5.0),
      column_gap: 10.0,
    },
    [a, b],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=220.0, height=50.0),
    @Taffy.default_leaf_measure,
  )
  let la = tree.unrounded_layout(a)
  let lb = tree.unrounded_layout(b)
  // RTL starts at right edge inside padding: 220 - 10 = 210
  // a: [150, 210], gap: 10, b: [100, 140]
  assert_eq(la.x, 150.0)
  assert_eq(la.width, 60.0)
  assert_eq(lb.x, 100.0)
  assert_eq(lb.width, 40.0)
  assert_eq(la.y, 5.0)
  assert_eq(lb.y, 5.0)
}

///|
test "WPT RTL grid places columns from right to left" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(@Taffy.LayoutStyle::fixed(50.0, 30.0))
  let b = tree.new_leaf(@Taffy.LayoutStyle::fixed(70.0, 30.0))
  let root = tree.new_with_children(
    {
      ..@Taffy.LayoutStyle::default(),
      display: @Taffy.Grid,
      writing_direction: @Taffy.Rtl,
      width: @Taffy.Length(200.0),
      height: @Taffy.Length(40.0),
      grid_template_columns: [
        @Taffy.GridTrackSize::length(60.0),
        @Taffy.GridTrackSize::length(80.0),
      ],
      grid_template_rows: [@Taffy.GridTrackSize::length(40.0)],
      column_gap: 10.0,
    },
    [a, b],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=200.0, height=40.0),
    @Taffy.default_leaf_measure,
  )
  let la = tree.unrounded_layout(a)
  let lb = tree.unrounded_layout(b)
  // First item placed further right than second item in RTL grid
  assert_true(la.x > lb.x)
  assert_eq(la.width, 50.0)
  assert_eq(lb.width, 70.0)
}

///|
test "WPT aspect_ratio derives cross size with flex_grow and flex_shrink" {
  let tree = @Taffy.LayoutTree::new()
  // Growing item with aspect_ratio 2.0 (w / h = 2)
  let grow_item = tree.new_leaf({
    ..@Taffy.LayoutStyle::default(),
    flex_grow: 1.0,
    flex_basis: @Taffy.Length(100.0),
    aspect_ratio: Some(2.0),
  })
  let fixed = tree.new_leaf(@Taffy.LayoutStyle::fixed(100.0, 50.0))
  let row_grow = tree.new_with_children(
    {
      ..@Taffy.LayoutStyle::flex_row(),
      width: @Taffy.Length(300.0),
      align_items: @Taffy.FlexStart,
    },
    [fixed, grow_item],
  )
  let _ = tree.compute_layout_with_measure(
    row_grow,
    @Taffy.SizeSpace::definite(width=300.0, height=400.0),
    @Taffy.default_leaf_measure,
  )
  let lg = tree.unrounded_layout(grow_item)
  assert_eq(lg.width, 200.0)
  assert_eq(lg.height, 100.0)

  // Shrinking item with aspect_ratio 2.0 inside constrained 160px row
  let shrink_item = tree.new_leaf({
    ..@Taffy.LayoutStyle::default(),
    width: @Taffy.Length(200.0),
    flex_shrink: 1.0,
    aspect_ratio: Some(2.0),
  })
  let row_shrink = tree.new_with_children(
    {
      ..@Taffy.LayoutStyle::flex_row(),
      width: @Taffy.Length(160.0),
      align_items: @Taffy.FlexStart,
    },
    [shrink_item],
  )
  let _ = tree.compute_layout_with_measure(
    row_shrink,
    @Taffy.SizeSpace::definite(width=160.0, height=400.0),
    @Taffy.default_leaf_measure,
  )
  let ls = tree.unrounded_layout(shrink_item)
  assert_eq(ls.width, 160.0)
  assert_eq(ls.height, 80.0)
}

///|
test "WPT cumulative round_tree_cumulative eliminates seams across fractional DPIs" {
  let tree = @Taffy.LayoutTree::new()
  let kids : Array[@Taffy.NodeId] = []
  for _ in 0..<7 {
    kids.push(
      tree.new_leaf({
        ..@Taffy.LayoutStyle::default(),
        flex_grow: 1.0,
        height: @Taffy.Length(33.3333333),
      }),
    )
  }
  let root = tree.new_with_children(
    {
      ..@Taffy.LayoutStyle::flex_row(),
      width: @Taffy.Length(100.0),
      height: @Taffy.Length(33.3333333),
    },
    kids,
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=100.0, height=33.3333333),
    @Taffy.default_leaf_measure,
  )
  for dpi in [1.0, 1.25, 1.5, 2.0, 2.625, 3.0] {
    let rounded = tree.round_tree_cumulative(root, dpi)
    let rbox = rounded[root]
    let mut sum_w = 0.0
    for i in 0..<kids.length() {
      let b = rounded[kids[i]]
      // Zero subpixel seam between consecutive children
      if i > 0 {
        let prev = rounded[kids[i - 1]]
        assert_true((prev.x + prev.width - b.x).abs() < 1.0e-9)
      }
      sum_w = sum_w + b.width
    }
    assert_true((sum_w - rbox.width).abs() < 1.0e-9)
  }
}

///|
test "Layout geometry primitives and version contract" {
  assert_eq(@Taffy.version(), "0.3.0")
  let p = @Taffy.Point::new(x=3.0, y=4.0)
  assert_eq(p.length(), 5.0)
  assert_eq(p.add(@Taffy.Point::splat(1.0)), @Taffy.Point::new(x=4.0, y=5.0))
  let r1 = @Taffy.Rect::from_origin_size(
    origin=@Taffy.Point::new(x=10.0, y=20.0),
    size=@Taffy.Size::new(width=30.0, height=40.0),
  )
  let r2 = @Taffy.Rect::new(x=25.0, y=30.0, w=30.0, h=40.0)
  assert_true(r1.contains(@Taffy.Point::new(x=10.0, y=20.0)))
  assert_false(r1.contains(@Taffy.Point::new(x=40.0, y=20.0)))
  assert_eq(r1.intersect(r2), @Taffy.Rect::new(x=25.0, y=30.0, w=15.0, h=30.0))
  assert_eq(r1.union(r2), @Taffy.Rect::new(x=10.0, y=20.0, w=45.0, h=50.0))
  assert_eq(
    r1.inset(dx=2.0, dy=3.0),
    @Taffy.Rect::new(x=12.0, y=23.0, w=26.0, h=34.0),
  )
  assert_true(@Taffy.NodeFlags::scrollport().is_scrollport)
  assert_true(@Taffy.NodeFlags::page_boundary().breaks_page_walk)
}
