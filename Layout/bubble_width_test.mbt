///|
/// Bubble column clamping: `min(cap, fraction * row_w)` floored at `min` via
/// pure `LayoutStyle` (`flex_grow: 1`, `max_width: Percent(0.7)`, `min_width: Length(160)`).
fn bubble_inner_width(row_w : Double) -> Double {
  let tree = @Layout.LayoutTree::new()
  let inner = tree.new_leaf({
    ..@Layout.LayoutStyle::default(),
    width: @Layout.Percent(1.0),
    height: @Layout.Length(16.0),
    max_width: @Layout.Length(280.0),
  })
  let outer = tree.new_with_children(
    {
      ..@Layout.LayoutStyle::flex_column(),
      flex_grow: 1.0,
      flex_shrink: 1.0,
      flex_basis: @Layout.Length(0.0),
      align_items: @Layout.FlexEnd,
      max_width: @Layout.Percent(0.7),
      min_width: @Layout.Length(160.0),
    },
    [inner],
  )
  let row = tree.new_with_children(
    {
      ..@Layout.LayoutStyle::flex_row(),
      justify_content: @Layout.FlexEnd,
      width: @Layout.Length(row_w),
      height: @Layout.Length(40.0),
    },
    [outer],
  )
  ignore(
    tree.compute_layout_with_measure(
      row,
      @Layout.SizeSpace::definite(width=row_w, height=40.0),
      @Layout.default_leaf_measure,
    ),
  )
  tree.unrounded_layout(inner).width
}

///|
test "bubble column clamps max-width, percentage, and min-width" {
  // cap wins: 0.7 * 1000 = 700 > 280
  assert_eq(bubble_inner_width(1000.0), 280.0)
  // fraction wins: 0.7 * 300 = 210
  assert_eq(bubble_inner_width(300.0), 210.0)
  // floor wins: 0.7 * 200 = 140 < 160
  assert_eq(bubble_inner_width(200.0), 160.0)
}

///|
test "max width caps a non-stretching column item" {
  let tree = @Layout.LayoutTree::new()
  let leaf = tree.new_leaf(
    @Layout.LayoutStyle::default().with_size(width=400.0, height=20.0),
  )
  let inner = tree.new_with_children(
    {
      ..@Layout.LayoutStyle::default().with_flex_direction(@Layout.Column),
      max_width: @Layout.Dimension::length(280.0),
    },
    [leaf],
  )
  let outer = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_flex_direction(@Layout.Column)
    .with_align_items(@Layout.FlexEnd)
    .with_size(width=637.0, height=80.0),
    [inner],
  )
  ignore(
    tree.compute_layout_with_measure(
      outer,
      @Layout.SizeSpace::definite(width=637.0, height=80.0),
      @Layout.default_leaf_measure,
    ),
  )
  assert_eq(tree.unrounded_layout(inner).width, 280.0)
}
