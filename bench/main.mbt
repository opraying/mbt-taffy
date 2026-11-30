///|
/// Build a deterministic 1k-node nested Flex + Grid layout tree (20 rows x 50 leaves = 1,000 leaves).
fn build_flex_grid_1k() -> (
  @Layout.LayoutTree,
  @Layout.NodeId,
  Array[@Layout.NodeId],
) {
  let tree = @Layout.LayoutTree::new()
  let rows : Array[@Layout.NodeId] = []
  let leaves : Array[@Layout.NodeId] = []
  for r in 0..<20 {
    let row_children : Array[@Layout.NodeId] = []
    if r % 2 == 0 {
      // Flex row with 50 leaves (alternating fixed and flex_grow)
      for c in 0..<50 {
        let leaf = if c % 3 == 0 {
          tree.new_leaf(@Layout.LayoutStyle::fixed(24.0, 28.0))
        } else {
          tree.new_leaf({
            ..@Layout.LayoutStyle::default(),
            flex_grow: 1.0,
            height: @Layout.Length(28.0),
          })
        }
        row_children.push(leaf)
        leaves.push(leaf)
      }
      let row = tree.new_with_children(
        {
          ..@Layout.LayoutStyle::flex_row(),
          width: @Layout.Length(1280.0),
          height: @Layout.Length(36.0),
          padding: @Layout.Edges::symmetric(horizontal=8.0, vertical=4.0),
          column_gap: 4.0,
        },
        row_children,
      )
      rows.push(row)
    } else {
      // 10-column Grid block holding 50 leaves (5 rows x 10 cols)
      for c in 0..<50 {
        let leaf = tree.new_leaf(
          @Layout.LayoutStyle::fixed(
            40.0 + (c % 5).to_double() * 8.0,
            20.0 + (c % 3).to_double() * 4.0,
          ),
        )
        row_children.push(leaf)
        leaves.push(leaf)
      }
      let cols : Array[@Layout.GridTrackSize] = []
      for _ in 0..<10 {
        cols.push(@Layout.GridTrackSize::fr(1.0))
      }
      let grid_rows : Array[@Layout.GridTrackSize] = []
      for _ in 0..<5 {
        grid_rows.push(@Layout.GridTrackSize::length(28.0))
      }
      let grid = tree.new_with_children(
        {
          ..@Layout.LayoutStyle::default(),
          display: @Layout.Grid,
          width: @Layout.Length(1280.0),
          height: @Layout.Length(156.0),
          grid_template_columns: cols,
          grid_template_rows: grid_rows,
          column_gap: 4.0,
          row_gap: 4.0,
        },
        row_children,
      )
      rows.push(grid)
    }
  }
  let root = tree.new_with_children(
    {
      ..@Layout.LayoutStyle::flex_column(),
      width: @Layout.Length(1280.0),
      height: @Layout.Length(2000.0),
      row_gap: 4.0,
    },
    rows,
  )
  (tree, root, leaves)
}

///|
fn bench_flex_grid_1k_full() -> Int64 {
  let (tree, root, leaves) = build_flex_grid_1k()
  let mut acc = 0L
  for iter in 0..<10 {
    let w = 1200.0 + (iter * 16).to_double()
    tree.set_style(root, { ..tree.style(root), width: @Layout.Length(w), })
    let _ = tree.compute_layout_with_measure(
      root,
      @Layout.SizeSpace::definite(width=w, height=2000.0),
      @Layout.default_leaf_measure,
    )
    let mut sum = 0L
    for i in 0..<leaves.length() {
      let b = tree.unrounded_layout(leaves[i])
      sum = sum +
        (b.x * 10.0).round().to_int64() +
        (b.width * 10.0).round().to_int64()
    }
    acc = acc + sum
  }
  acc
}

///|
/// Build a 1k-node tree where each of 20 panels is a fixed-size relayout boundary
/// holding 50 text-measured leaves, then mutate one leaf repeatedly to exercise
/// 8-slot leaf measure caching (`measures_as_before`) and boundary relayout.
fn bench_flex_1k_incremental_dirty() -> (Int64, Int32, Int32) {
  let tree = @Layout.LayoutTree::new()
  let panels : Array[@Layout.NodeId] = []
  let mut target_leaf = @Layout.NodeId::from_index(0)
  for p in 0..<20 {
    let items : Array[@Layout.NodeId] = []
    for c in 0..<50 {
      let leaf = tree.new_leaf_with_context(
        { ..@Layout.LayoutStyle::default(), height: @Layout.Length(16.0), },
        @Layout.LeafContext::new(text="item-" + (p * 50 + c).to_string()),
      )
      if p == 10 && c == 25 {
        target_leaf = leaf
      }
      items.push(leaf)
    }
    let panel = tree.new_with_children(
      {
        ..@Layout.LayoutStyle::flex_column(),
        width: @Layout.Length(300.0),
        height: @Layout.Length(900.0),
        flex_shrink: 0.0,
      },
      items,
    )
    tree.set_tag(panel, (100 + p).reinterpret_as_uint())
    panels.push(panel)
  }
  let root = tree.new_with_children(
    {
      ..@Layout.LayoutStyle::flex_column(),
      width: @Layout.Length(300.0),
      height: @Layout.Length(18000.0),
    },
    panels,
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Layout.SizeSpace::definite(width=300.0, height=18000.0),
    @Layout.default_leaf_measure,
  )
  let full_computes = tree.compute_count()
  tree.reset_compute_count()

  let mut cache_hits = 0
  let mut checksum = 0L
  for iter in 0..<100 {
    // Same-length text edits hit the 8-slot leaf measure cache (`measures_as_before`,
    // 0 relayouts); length-changing edits trigger boundary-local relayout (only 1 of 20 panels).
    let txt = if iter % 4 == 0 {
      "item-525"
    } else if iter % 4 == 1 {
      "item-999"
    } else if iter % 4 == 2 {
      "longer-content-a"
    } else {
      "longer-content-b"
    }
    tree.update_context_only(
      target_leaf,
      Some(@Layout.LeafContext::new(text=txt)),
    )
    let dirtied = tree.mark_content_dirty(
      target_leaf, @Layout.default_leaf_measure,
    )
    if !dirtied {
      cache_hits = cache_hits + 1
    } else {
      let relaid = tree.relayout_boundaries(@Layout.default_leaf_measure)
      checksum = checksum + relaid.length().to_int64()
    }
    let b = tree.unrounded_layout(target_leaf)
    checksum = checksum +
      b.width.round().to_int64() +
      b.height.round().to_int64()
  }
  let incr_computes = tree.compute_count()
  (checksum, cache_hits, full_computes * 100000 + incr_computes)
}

///|
fn bench_virtual_fenwick_10k_scroll() -> Int64 {
  let n = 10000
  let st = @LayoutVirtual.ListState::new()
  st.set_count(n.reinterpret_as_uint())
  st.set_estimated(44.0)
  st.viewport = 600.0
  // Pre-seed variable measured heights via O(log N) Fenwick updates
  for i in 0..<2000 {
    let h = 32.0 + (i % 9).to_double() * 6.0
    let _ = st.measured((i * 5).reinterpret_as_uint(), h)
  }
  let mut acc = 0L
  let vp = @Layout.Rect::new(x=0.0, y=0.0, w=800.0, h=600.0)
  let cfg : @LayoutVirtual.OverlayConfig = {
    ..@LayoutVirtual.OverlayConfig::default(),
    placement: @LayoutVirtual.OverlayBottom,
    offset: 6.0,
  }
  for step in 0..<200 {
    st.offset = (step * 2100).to_double()
    let upd = st.update_window()
    acc = acc + upd.binds.length().to_int64()
    let idx = st.rows.find(st.offset)
    acc = acc + idx.to_int64()
    let anchor = @Layout.Rect::new(
      x=(step * 13 % 700).to_double(),
      y=(step * 29 % 560).to_double(),
      w=80.0,
      h=32.0,
    )
    let placed = @LayoutVirtual.overlay_place(
      anchor,
      extent_w=160.0,
      extent_h=96.0,
      vp,
      cfg,
      rtl=step % 2 == 1,
    )
    acc = acc +
      placed.origin_x.round().to_int64() +
      placed.origin_y.round().to_int64()
  }
  acc + st.rows.total().round().to_int64()
}

///|
fn main {
  let c1 = bench_flex_grid_1k_full()
  let (c2, hits, counts) = bench_flex_1k_incremental_dirty()
  let c3 = bench_virtual_fenwick_10k_scroll()
  println("flex_grid_1k_full: checksum=" + c1.to_string())
  println(
    "flex_1k_incremental_dirty: checksum=" +
    c2.to_string() +
    " cache_hits=" +
    hits.to_string() +
    " counts=" +
    counts.to_string(),
  )
  println("virtual_fenwick_10k_scroll: checksum=" + c3.to_string())
}
