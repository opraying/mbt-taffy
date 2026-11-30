///|
fn main {
  let tree = @Layout.LayoutTree::new()
  let sidebar = tree.new_leaf(@Layout.LayoutStyle::fixed(200.0, 480.0))
  let content = tree.new_leaf({
    ..@Layout.LayoutStyle::default(),
    flex_grow: 1.0,
    height: @Layout.Length(480.0),
  })
  let root = tree.new_with_children(
    {
      ..@Layout.LayoutStyle::flex_row(),
      width: @Layout.Length(800.0),
      height: @Layout.Length(480.0),
      column_gap: 16.0,
    },
    [sidebar, content],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Layout.SizeSpace::definite(width=800.0, height=480.0),
    @Layout.default_leaf_measure,
  )
  let cbox = tree.unrounded_layout(content)
  let fw = @LayoutVirtual.Fenwick::from_sizes([40.0, 56.0, 44.0, 60.0])
  let placed = @LayoutVirtual.overlay_place(
    @Layout.Rect::new(x=100.0, y=40.0, w=80.0, h=32.0),
    extent_w=120.0,
    extent_h=80.0,
    @Layout.Rect::new(x=0.0, y=0.0, w=800.0, h=480.0),
    @LayoutVirtual.OverlayConfig::default(),
    rtl=false,
  )
  println(
    "opraying/layout " +
    @Layout.version() +
    ": content_w=" +
    cbox.width.to_string() +
    " fenwick_total=" +
    fw.total().to_string() +
    " overlay_y=" +
    placed.origin_y.to_string(),
  )
}
