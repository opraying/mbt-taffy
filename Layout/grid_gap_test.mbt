///|
test "grid_independent_row_and_column_gaps" {
  let tree = @Layout.LayoutTree::new()
  let items : Array[@Layout.NodeId] = []
  for _ in 0..<4 {
    items.push(
      tree.new_leaf(
        @Layout.LayoutStyle::default().with_size(width=40.0, height=20.0),
      ),
    )
  }
  let grid = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Grid)
    .with_grid_tracks_columns([
      @Layout.GridTrackSize::length(40.0),
      @Layout.GridTrackSize::length(40.0),
    ])
    .with_grid_tracks_rows([
      @Layout.GridTrackSize::length(20.0),
      @Layout.GridTrackSize::length(20.0),
    ])
    .with_column_gap(12.0)
    .with_row_gap(24.0),
    items,
  )
  let out = @Layout.compute_grid_layout(
    tree,
    grid,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=200.0, height=200.0),
    ),
  )
  assert_eq(out.width, 92.0)
  assert_eq(out.height, 64.0)
  assert_eq(tree.unrounded_layout(items[1]).x, 52.0)
  assert_eq(tree.unrounded_layout(items[2]).y, 44.0)
}
