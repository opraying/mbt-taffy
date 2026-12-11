///|
fn taffy_fuzz_u32(seed : Ref[UInt32]) -> UInt32 {
  let mut x = seed.val
  x = x ^ (x << 13)
  x = x ^ (x >> 17)
  x = x ^ (x << 5)
  seed.val = x
  x
}

///|
fn taffy_fuzz_int(seed : Ref[UInt32], bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  (taffy_fuzz_u32(seed) % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn taffy_fuzz_measure(
  input : LayoutInput,
  _node : NodeId,
  ctx : LeafContext?,
  style : LayoutStyle,
) -> LayoutOutput {
  let pw = flex_available_definite(input.available.width)
  let ph = flex_available_definite(input.available.height)
  let (sw, sh) = style_sized_axes(style, pw, ph)
  let text_len = match ctx {
    Some(c) => c.text.length().to_double() * 7.0
    None => 24.0
  }
  let max_w = match (input.known_width, sw, input.available.width) {
    (Some(kw), _, _) => kw
    (None, Some(w), _) => w
    (None, None, Definite(aw)) => if aw < 16.0 { 16.0 } else { aw }
    (None, None, MinContent) => 28.0
    (None, None, MaxContent) => text_len
  }
  let used_w = if text_len < max_w { text_len } else { max_w }
  let lines = if used_w > 0.0 {
    (text_len / used_w).ceil().max(1.0)
  } else {
    1.0
  }
  let w = match (input.known_width, sw) {
    (Some(kw), _) => kw
    (None, Some(w)) => w
    _ => used_w
  }
  let h = match (input.known_height, sh) {
    (Some(kh), _) => kh
    (None, Some(h)) => h
    _ => lines * 16.0
  }
  LayoutOutput::new(
    width=if w < 0.0 { 0.0 } else { w },
    height=if h < 0.0 { 0.0 } else { h },
  )
}

///|
test "FUZZ Taffy: random flex+grid trees with boundaries, DisplayNone, aspect_ratio, and cache parity" {
  let seed : Ref[UInt32] = Ref(0xCAFEBABEU)
  for tree_idx in 0..<25 {
    let tree = LayoutTree::new()
    let all_nodes : Array[NodeId] = []
    let leaves : Array[NodeId] = []
    let boundaries : Array[NodeId] = []

    let panels : Array[NodeId] = []
    let n_panels = 2 + taffy_fuzz_int(seed, 4)
    for _p in 0..<n_panels {
      let children : Array[NodeId] = []
      let n_items = 2 + taffy_fuzz_int(seed, 6)
      for i in 0..<n_items {
        let mode = taffy_fuzz_int(seed, 5)
        let st : LayoutStyle = if mode == 0 {
          { ..LayoutStyle::default(), display: DisplayNone, }
        } else if mode == 1 {
          {
            ..LayoutStyle::default(),
            width: Length(40.0 + taffy_fuzz_int(seed, 60).to_double()),
            aspect_ratio: Some(1.5),
          }
        } else if mode == 2 {
          {
            ..LayoutStyle::default(),
            flex_grow: 1.0,
            flex_shrink: 1.0,
            min_width: Auto,
          }
        } else {
          {
            ..LayoutStyle::default(),
            flex_shrink: 1.0,
            min_width: Length(20.0),
          }
        }
        let leaf = tree.new_leaf_with_context(
          st,
          LeafContext::new(text="item-\{tree_idx}-\{i}-lorem-ipsum"),
        )
        children.push(leaf)
        leaves.push(leaf)
        all_nodes.push(leaf)
      }
      let is_grid = taffy_fuzz_int(seed, 2) == 0
      let panel_style : LayoutStyle = if is_grid {
        {
          ..LayoutStyle::default(),
          display: Grid,
          width: Length(240.0 + taffy_fuzz_int(seed, 160).to_double()),
          height: Length(180.0),
          grid_template_columns: [
            GridTrackSize::fr(1.0),
            GridTrackSize::minmax(Auto, Fr(1.0)),
            GridTrackSize::fit_content(100.0),
          ],
          column_gap: 4.0,
          row_gap: 4.0,
        }
      } else {
        {
          ..LayoutStyle::flex_row(),
          flex_wrap: if taffy_fuzz_int(seed, 2) == 0 {
            Wrap
          } else {
            NoWrap
          },
          width: Length(260.0 + taffy_fuzz_int(seed, 160).to_double()),
          height: Length(160.0),
          column_gap: 4.0,
          row_gap: 4.0,
        }
      }
      let panel = tree.new_with_children(panel_style, children)
      boundaries.push(panel)
      panels.push(panel)
      all_nodes.push(panel)
    }

    let root = tree.new_with_children(
      {
        ..LayoutStyle::flex_column(),
        width: Length(640.0),
        height: Length(800.0),
        row_gap: 8.0,
      },
      panels,
    )
    all_nodes.push(root)

    let mut avail = SizeSpace::definite(width=640.0, height=800.0)
    ignore(tree.compute_layout_with_measure(root, avail, taffy_fuzz_measure))

    for step in 0..<20 {
      let op = taffy_fuzz_int(seed, 4)
      if op == 0 && !leaves.is_empty() {
        let l = leaves[taffy_fuzz_int(seed, leaves.length())]
        let cur = tree.style(l)
        let next_disp = if cur.display == DisplayNone {
          Flex
        } else if taffy_fuzz_int(seed, 4) == 0 {
          DisplayNone
        } else {
          Flex
        }
        tree.set_style(l, {
          ..cur,
          display: next_disp,
          flex_grow: if taffy_fuzz_int(seed, 2) == 0 {
            1.0
          } else {
            0.0
          },
        })
        tree.set_node_context(
          l,
          Some(
            LeafContext::new(
              text="upd-\{step}-" + "x".repeat(1 + taffy_fuzz_int(seed, 20)),
            ),
          ),
        )
      } else if op == 1 {
        let w = 480.0 + taffy_fuzz_int(seed, 400).to_double()
        let h = 600.0 + taffy_fuzz_int(seed, 400).to_double()
        tree.set_style(root, {
          ..tree.style(root),
          width: Length(w),
          height: Length(h),
        })
        avail = SizeSpace::definite(width=w, height=h)
      } else if op == 2 && !boundaries.is_empty() {
        let b = boundaries[taffy_fuzz_int(seed, boundaries.length())]
        let cur = tree.style(b)
        tree.set_style(b, {
          ..cur,
          padding: Edges::all(taffy_fuzz_int(seed, 12).to_double()),
        })
      } else if !leaves.is_empty() {
        let l = leaves[taffy_fuzz_int(seed, leaves.length())]
        let cur = tree.style(l)
        tree.set_style(l, {
          ..cur,
          aspect_ratio: if taffy_fuzz_int(seed, 2) == 0 {
            Some(2.0)
          } else {
            None
          },
        })
      }

      ignore(tree.relayout_boundaries(taffy_fuzz_measure))
      ignore(tree.compute_layout_with_measure(root, avail, taffy_fuzz_measure))

      let inc_boxes : Array[LayoutBox] = []
      for n in all_nodes {
        let b = tree.unrounded_layout(n)
        assert_true(
          !b.x.is_nan() &&
          !b.y.is_nan() &&
          !b.width.is_nan() &&
          !b.height.is_nan() &&
          b.width >= 0.0 &&
          b.height >= 0.0,
        )
        inc_boxes.push(b)
      }

      // Compare against full uncached layout
      for n in all_nodes {
        tree.cache_clear(n)
      }
      ignore(tree.compute_layout_with_measure(root, avail, taffy_fuzz_measure))
      for i in 0..<all_nodes.length() {
        let fresh = tree.unrounded_layout(all_nodes[i])
        let inc = inc_boxes[i]
        assert_true(
          (fresh.x - inc.x).abs() <= 1.0e-6 &&
          (fresh.y - inc.y).abs() <= 1.0e-6 &&
          (fresh.width - inc.width).abs() <= 1.0e-6 &&
          (fresh.height - inc.height).abs() <= 1.0e-6,
        )
      }
    }
  }
}

///|
test "EXTREME_STRESS Taffy: 5000-node tree, 50-level deep nesting, 5000-node remove churn" {
  // 1. 5,000-node Flex+Grid tree
  let tree = LayoutTree::new()
  let rows : Array[NodeId] = []
  let mut first_leaf = NodeId::from_index(0)
  for r in 0..<100 {
    let kids : Array[NodeId] = []
    for c in 0..<49 {
      let leaf = tree.new_leaf_with_context(
        {
          ..LayoutStyle::default(),
          flex_grow: if c % 2 == 0 {
            1.0
          } else {
            0.0
          },
          min_width: Length(10.0),
        },
        LeafContext::new(text="n-\{r}-\{c}"),
      )
      if r == 0 && c == 0 {
        first_leaf = leaf
      }
      kids.push(leaf)
    }
    let row = tree.new_with_children(
      {
        ..LayoutStyle::flex_row(),
        width: Length(1200.0),
        height: Length(32.0),
        column_gap: 2.0,
      },
      kids,
    )
    rows.push(row)
  }
  let root = tree.new_with_children(
    {
      ..LayoutStyle::flex_column(),
      width: Length(1200.0),
      height: Length(3600.0),
      row_gap: 4.0,
    },
    rows,
  )
  let out = tree.compute_layout_with_measure(
    root,
    SizeSpace::definite(width=1200.0, height=3600.0),
    taffy_fuzz_measure,
  )
  assert_true(
    !out.width.is_nan() &&
    !out.height.is_nan() &&
    out.width >= 0.0 &&
    out.height >= 0.0,
  )
  let lb = tree.unrounded_layout(first_leaf)
  assert_true(!lb.width.is_nan() && lb.width > 0.0)

  // 2. 50-level deep Flex nesting
  let deep_tree = LayoutTree::new()
  let mut cur = deep_tree.new_leaf_with_context(
    LayoutStyle::default(),
    LeafContext::new(text="deep-leaf"),
  )
  let deep_leaf = cur
  for _d in 0..<50 {
    cur = deep_tree.new_with_children(
      {
        ..LayoutStyle::flex_column(),
        flex_grow: 1.0,
        padding: Edges::all(1.0),
      },
      [cur],
    )
  }
  ignore(
    deep_tree.compute_layout_with_measure(
      cur,
      SizeSpace::definite(width=600.0, height=400.0),
      taffy_fuzz_measure,
    ),
  )
  let dl = deep_tree.unrounded_layout(deep_leaf)
  assert_true(
    !dl.width.is_nan() &&
    !dl.height.is_nan() &&
    dl.width >= 0.0 &&
    dl.height >= 0.0,
  )

  // 3. 5,000-node add + remove churn (verify slot recycling via free list)
  let churn_tree = LayoutTree::new()
  let churn_root = churn_tree.new_leaf(LayoutStyle::flex_column())
  for _f in 0..<50 {
    let batch : Array[NodeId] = []
    for _i in 0..<100 {
      let l = churn_tree.new_leaf(LayoutStyle::fixed(20.0, 20.0))
      churn_tree.add_child(churn_root, l)
      batch.push(l)
    }
    for l in batch {
      churn_tree.remove(l)
    }
  }
  assert_true(churn_tree.nodes.length() <= 105)
}
