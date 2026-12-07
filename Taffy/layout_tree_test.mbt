///|
test "layout_tree new_leaf and new_with_children" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(@Taffy.LayoutStyle::default())
  let b = tree.new_leaf_with_context(
    @Taffy.LayoutStyle::default(),
    @Taffy.LeafContext::new(text="hi"),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_size(width=100.0, height=40.0),
    [a, b],
  )
  assert_eq(tree.children(root).length(), 2)
  assert_eq(tree.parent(a), Some(root))
  assert_eq(tree.parent(b), Some(root))
  assert_eq(tree.dirty(root), true)
  assert_eq(tree.stale(root), true)
}

///|
test "layout_tree mark_dirty walks to root" {
  let tree = @Taffy.LayoutTree::new()
  let leaf = tree.new_leaf(@Taffy.LayoutStyle::default())
  let mid = tree.new_with_children(@Taffy.LayoutStyle::default(), [leaf])
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_size(width=200.0, height=200.0),
    [mid],
  )
  // Simulate a prior layout by storing a cache entry on root/mid.
  tree.cache_store(
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=200.0, height=200.0),
    ),
    @Taffy.LayoutOutput::new(width=200.0, height=200.0),
  )
  tree.cache_store(
    mid,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=200.0, height=200.0),
    ),
    @Taffy.LayoutOutput::new(width=200.0, height=100.0),
  )
  assert_eq(tree.dirty(root), false)
  tree.mark_dirty(leaf)
  assert_eq(tree.dirty(leaf), true)
  assert_eq(tree.dirty(mid), true)
  assert_eq(tree.dirty(root), true)
  assert_eq(tree.stale(root), true)
}

///|
test "layout_tree add remove set_children" {
  let tree = @Taffy.LayoutTree::new()
  let root = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=10.0, height=10.0),
  )
  let c0 = tree.new_leaf(@Taffy.LayoutStyle::default())
  let c1 = tree.new_leaf(@Taffy.LayoutStyle::default())
  let c2 = tree.new_leaf(@Taffy.LayoutStyle::default())
  tree.add_child(root, c0)
  tree.insert_child_at_index(root, 0, c1)
  assert_eq(tree.children(root), [c1, c0])
  tree.set_children(root, [c0, c2])
  assert_eq(tree.children(root), [c0, c2])
  assert_eq(tree.parent(c1), None)
  tree.remove_child(root, c0)
  assert_eq(tree.children(root), [c2])
  tree.remove(c2)
  assert_eq(tree.children(root).length(), 0)
}

///|
test "layout_tree holder laid_out through" {
  let tree = @Taffy.LayoutTree::new()
  let inner = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=20.0),
  )
  let holder = tree.new_with_children(@Taffy.LayoutStyle::unstyled_layout(), [
    inner,
  ])
  tree.set_holder(holder)
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_size(width=100.0, height=20.0),
    [holder],
  )
  assert_eq(tree.is_holder(holder), true)
  assert_eq(tree.laid_out(holder), inner)
  assert_eq(tree.get_child_id(root, 0), inner)
}

///|
test "layout_tree leaf compute_layout_with_measure" {
  let tree = @Taffy.LayoutTree::new()
  let leaf = tree.new_leaf_with_context(
    @Taffy.LayoutStyle::default(),
    @Taffy.LeafContext::new(text="abcd"),
  )
  let out = tree.compute_layout_with_measure(
    leaf,
    @Taffy.SizeSpace::definite(width=100.0, height=40.0),
    @Taffy.default_leaf_measure,
  )
  // 4 chars × 8pt, height 16
  assert_eq(out.width, 32.0)
  assert_eq(out.height, 16.0)
  let box_ = tree.unrounded_layout(leaf)
  assert_eq(box_.width, 32.0)
  assert_eq(box_.height, 16.0)
  tree.emitted(leaf)
  assert_eq(tree.stale(leaf), false)
}

///|
test "layout_tree measures_as_before" {
  let tree = @Taffy.LayoutTree::new()
  let leaf = tree.new_leaf_with_context(
    @Taffy.LayoutStyle::default(),
    @Taffy.LeafContext::new(text="x"),
  )
  let _ = tree.compute_layout_with_measure(
    leaf,
    @Taffy.SizeSpace::definite(width=50.0, height=20.0),
    @Taffy.default_leaf_measure,
  )
  assert_eq(tree.measures_as_before(leaf, @Taffy.default_leaf_measure), true)
  tree.set_node_context(leaf, Some(@Taffy.LeafContext::new(text="xyz")))
  // context change dirties; measured history cleared with cache
  assert_eq(tree.dirty(leaf), true)
}

///|
/// L17/L7: fixed flex item is a boundary; dirty+relayout with same output
/// restores parent-relative x/y and does not dirty the parent.
test "relayout_boundaries_keeps_parent_when_size_stands" {
  let tree = @Taffy.LayoutTree::new()
  let left = tree.new_leaf(
    @Taffy.LayoutStyle::default()
    .with_size(width=40.0, height=20.0)
    .with_shrink(0.0),
  )
  tree.set_tag(left, 11U)
  let right = tree.new_leaf(
    @Taffy.LayoutStyle::default()
    .with_size(width=40.0, height=20.0)
    .with_shrink(0.0),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_size(width=100.0, height=20.0),
    [left, right],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=100.0, height=20.0),
    @Taffy.default_leaf_measure,
  )
  let before = tree.unrounded_layout(left)
  assert_eq(before.x, 0.0)
  assert_eq(before.width, 40.0)
  // Clear only the leaf cache as a content tweak that still measures the same.
  tree.mark_dirty(left)
  assert_eq(tree.dirty_boundary_count(), 1)
  let tags = tree.relayout_boundaries(@Taffy.default_leaf_measure)
  assert_eq(tags, [11U])
  assert_eq(tree.dirty(root), false)
  let after = tree.unrounded_layout(left)
  assert_eq(after.x, before.x)
  assert_eq(after.y, before.y)
  assert_eq(after.width, before.width)
  assert_eq(after.height, before.height)
}

///|
/// L7: insert a third flex sibling then remeasure — widths shrink (constraints
/// propagate). Uses LayoutTree dirty + full root compute (viewport/edit path).
test "inserted_sibling_flex_reflow_shrinks_widths" {
  let tree = @Taffy.LayoutTree::new()
  let left = tree.new_leaf(
    @Taffy.LayoutStyle::default()
    .with_size(width=80.0, height=10.0)
    .with_shrink(1.0),
  )
  let right = tree.new_leaf(
    @Taffy.LayoutStyle::default()
    .with_size(width=80.0, height=10.0)
    .with_shrink(1.0),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_size(width=100.0, height=20.0),
    [left, right],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=100.0, height=20.0),
    @Taffy.default_leaf_measure,
  )
  let w0 = tree.unrounded_layout(left).width
  assert_eq(w0, 50.0)
  let third = tree.new_leaf(
    @Taffy.LayoutStyle::default()
    .with_size(width=80.0, height=17.0)
    .with_shrink(1.0),
  )
  tree.add_child(root, third)
  tree.mark_dirty(root)
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=100.0, height=20.0),
    @Taffy.default_leaf_measure,
  )
  let w1 = tree.unrounded_layout(left).width
  // Three equal shrinkers in 100 → ~33.3 each (was 50 with two).
  assert_eq(w1 < 50.0, true)
  assert_eq(tree.unrounded_layout(third).height, 17.0)
}

///|
/// L7: viewport-style available resize reflows flex children.
test "viewport_resize_reflow_flex_row" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(
    @Taffy.LayoutStyle::default()
    .with_size(width=80.0, height=10.0)
    .with_shrink(1.0),
  )
  let b = tree.new_leaf(
    @Taffy.LayoutStyle::default()
    .with_size(width=80.0, height=10.0)
    .with_shrink(1.0),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_size(width=100.0, height=10.0),
    [a, b],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=100.0, height=10.0),
    @Taffy.default_leaf_measure,
  )
  assert_eq(tree.unrounded_layout(a).width, 50.0)
  tree.mark_dirty(root)
  // Parent style width 100% of viewport → restyle to new definite via known avail:
  // recreate input with wider viewport; style still 100pts so children stay 50
  // unless we update style width. Mimic viewport % by setting style size.
  tree.set_style(
    root,
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_size(width=160.0, height=10.0),
  )
  tree.mark_dirty(root)
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=160.0, height=10.0),
    @Taffy.default_leaf_measure,
  )
  assert_eq(tree.unrounded_layout(a).width, 80.0)
  assert_eq(tree.unrounded_layout(b).width, 80.0)
}

///|
/// L17/hidden: DisplayNone root zeros self + descendants (taffy hidden_layout_should_hide_recursively).
test "hidden_layout_zeros_descendants" {
  let tree = @Taffy.LayoutTree::new()
  let g00 = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=50.0, height=50.0),
  )
  let g01 = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=50.0, height=50.0),
  )
  let child0 = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_size(width=50.0, height=50.0),
    [g00, g01],
  )
  let g02 = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=50.0, height=50.0),
  )
  let child1 = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_size(width=50.0, height=50.0),
    [g02],
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_display(@Taffy.DisplayNone)
    .with_size(width=50.0, height=50.0),
    [child0, child1],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=50.0, height=50.0),
    @Taffy.default_leaf_measure,
  )
  let nodes = [root, child0, child1, g00, g01, g02]
  let mut i = 0
  while i < nodes.length() {
    let lay = tree.unrounded_layout(nodes[i])
    assert_eq(lay.width, 0.0)
    assert_eq(lay.height, 0.0)
    assert_eq(lay.x, 0.0)
    assert_eq(lay.y, 0.0)
    i = i + 1
  }
}

///|
/// PerformHiddenLayout run mode also zeros the subtree.
test "perform_hidden_layout_run_mode_zeros" {
  let tree = @Taffy.LayoutTree::new()
  let leaf = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=20.0),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=20.0),
    [leaf],
  )
  // Seed a non-zero box then hide.
  tree.set_unrounded_layout(root, {
    ..@Taffy.LayoutBox::new(),
    x: 3.0,
    y: 4.0,
    width: 40.0,
    height: 20.0,
  })
  tree.set_unrounded_layout(leaf, {
    ..@Taffy.LayoutBox::new(),
    x: 1.0,
    y: 2.0,
    width: 40.0,
    height: 20.0,
  })
  let out = tree.compute_child_layout(
    root,
    @Taffy.LayoutInput::hidden(),
    @Taffy.default_leaf_measure,
  )
  assert_eq(out, @Taffy.LayoutOutput::hidden())
  assert_eq(tree.unrounded_layout(root).width, 0.0)
  assert_eq(tree.unrounded_layout(leaf).width, 0.0)
}

///|
test "absolute box placed by insets is a relayout boundary" {
  let tree = @Taffy.LayoutTree::new()
  let abs_child = tree.new_leaf_with_context(
    @Taffy.LayoutStyle::default(),
    @Taffy.LeafContext::new(text="hello"),
  )
  let abs_box = tree.new_with_children(
    {
      ..@Taffy.LayoutStyle::default().with_size(width=80.0, height=40.0),
      position: @Taffy.Absolute,
      inset: {
        top: @Taffy.Dimension::length(10.0),
        right: @Taffy.Dimension::auto(),
        bottom: @Taffy.Dimension::auto(),
        left: @Taffy.Dimension::length(20.0),
      },
      overflow_x: @Taffy.Hidden,
      overflow_y: @Taffy.Hidden,
    },
    [abs_child],
  )
  tree.set_tag(abs_box, 77U)
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_size(width=200.0, height=200.0),
    [abs_box],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=200.0, height=200.0),
    @Taffy.default_leaf_measure,
  )
  tree.reset_compute_count()
  tree.mark_dirty(abs_child)
  assert_eq(tree.dirty_boundary_count(), 1)
  assert_eq(tree.dirty(root), false)
  let tags = tree.relayout_boundaries(@Taffy.default_leaf_measure)
  assert_eq(tags, [77U])
  assert_eq(tree.dirty(root), false)
  assert_true(tree.compute_count() <= 3)
}

///|
test "mark_content_dirty skips relayout when leaf measures as before" {
  let tree = @Taffy.LayoutTree::new()
  let leaf = tree.new_leaf_with_context(
    @Taffy.LayoutStyle::default(),
    @Taffy.LeafContext::new(text="abcd"),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_size(width=200.0, height=100.0),
    [leaf],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=200.0, height=100.0),
    @Taffy.default_leaf_measure,
  )
  // Same 4-char width -> measures_as_before is true, root stays clean.
  tree.update_context_only(leaf, Some(@Taffy.LeafContext::new(text="wxyz")))
  assert_false(tree.mark_content_dirty(leaf, @Taffy.default_leaf_measure))
  assert_false(tree.dirty(root))
  assert_true(tree.stale(leaf))

  // Longer text -> measures differently, dirties leaf and root.
  tree.update_context_only(
    leaf,
    Some(@Taffy.LeafContext::new(text="longer text")),
  )
  assert_true(tree.mark_content_dirty(leaf, @Taffy.default_leaf_measure))
  assert_true(tree.dirty(root))
}

///|
test "set_style no-op preserves cache and ComputeSize does not clobber unrounded" {
  let tree = @Taffy.LayoutTree::new()
  let leaf_style = @Taffy.LayoutStyle::default().with_size(
    width=60.0,
    height=20.0,
  )
  let leaf = tree.new_leaf(leaf_style)
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_size(width=200.0, height=100.0),
    [leaf],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=200.0, height=100.0),
    @Taffy.default_leaf_measure,
  )
  tree.emitted(root)
  tree.emitted(leaf)
  // Re-setting identical style is a no-op (keeps root/leaf clean and unstale).
  tree.set_style(leaf, leaf_style)
  assert_false(tree.dirty(root))
  assert_false(tree.dirty(leaf))
  assert_false(tree.stale(root))
  assert_false(tree.stale(leaf))

  // ComputeSize probe does not overwrite placed unrounded coordinates.
  let box_before = tree.unrounded_layout(leaf)
  let _ = tree.compute_child_layout(
    leaf,
    @Taffy.LayoutInput::compute_size(
      @Taffy.SizeSpace::definite(width=100.0, height=50.0),
    ),
    @Taffy.default_leaf_measure,
  )
  assert_eq(tree.unrounded_layout(leaf), box_before)
}

///|
test "monotonic_text_width_hit and leaf measure interval caching" {
  // Pure predicate checks
  assert_true(
    @Taffy.monotonic_text_width_hit(
      measured_width=80.0,
      constraint_width=@Taffy.Definite(400.0),
      next_constraint=@Taffy.Definite(250.0),
    ),
  )
  assert_true(
    @Taffy.monotonic_text_width_hit(
      measured_width=80.0,
      constraint_width=@Taffy.Definite(400.0),
      next_constraint=@Taffy.Definite(80.0),
    ),
  )
  assert_true(
    @Taffy.monotonic_text_width_hit(
      measured_width=80.0,
      constraint_width=@Taffy.Definite(400.0),
      next_constraint=@Taffy.Definite(400.0),
    ),
  )
  assert_false(
    @Taffy.monotonic_text_width_hit(
      measured_width=80.0,
      constraint_width=@Taffy.Definite(400.0),
      next_constraint=@Taffy.Definite(79.9),
    ),
  )
  assert_false(
    @Taffy.monotonic_text_width_hit(
      measured_width=80.0,
      constraint_width=@Taffy.Definite(400.0),
      next_constraint=@Taffy.Definite(400.1),
    ),
  )
  assert_true(
    @Taffy.monotonic_text_width_hit(
      measured_width=80.0,
      constraint_width=@Taffy.MaxContent,
      next_constraint=@Taffy.Definite(1200.0),
    ),
  )
  assert_false(
    @Taffy.monotonic_text_width_hit(
      measured_width=80.0,
      constraint_width=@Taffy.MaxContent,
      next_constraint=@Taffy.Definite(50.0),
    ),
  )
  assert_false(
    @Taffy.monotonic_text_width_hit(
      measured_width=0.0 / 0.0,
      constraint_width=@Taffy.MaxContent,
      next_constraint=@Taffy.Definite(100.0),
    ),
  )

  // Integration with LayoutTree::compute_child_layout on a greedy-wrap text leaf
  let tree = @Taffy.LayoutTree::new()
  let leaf = tree.new_leaf_with_context(
    @Taffy.LayoutStyle::default(),
    @Taffy.LeafContext::new(text="0123456789"),
  )
  let calls = Ref(0)
  let greedy_measure = fn(
    input : @Taffy.LayoutInput,
    _node : @Taffy.NodeId,
    _ctx : @Taffy.LeafContext?,
    _style : @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput {
    calls.val = calls.val + 1
    let nat_w = 80.0
    match input.available.width {
      @Taffy.Definite(avail_w) if avail_w < nat_w =>
        @Taffy.LayoutOutput::new(width=avail_w, height=40.0)
      _ => @Taffy.LayoutOutput::new(width=nat_w, height=20.0)
    }
  }

  let r1 = tree.compute_child_layout(
    leaf,
    @Taffy.LayoutInput::compute_size({
      width: @Taffy.Definite(400.0),
      height: @Taffy.MaxContent,
    }),
    greedy_measure,
  )
  assert_eq(r1.width, 80.0)
  assert_eq(r1.height, 20.0)
  assert_eq(calls.val, 1)

  // Monotonic interval hit: 80 <= 250 <= 400 (unconstrained height) -> 0 new calls
  let r2 = tree.compute_child_layout(
    leaf,
    @Taffy.LayoutInput::compute_size({
      width: @Taffy.Definite(250.0),
      height: @Taffy.MaxContent,
    }),
    greedy_measure,
  )
  assert_eq(r2.width, 80.0)
  assert_eq(r2.height, 20.0)
  assert_eq(calls.val, 1)

  // Lower boundary hit: 80 <= 80 <= 400 -> 0 new calls
  let r3 = tree.compute_child_layout(
    leaf,
    @Taffy.LayoutInput::compute_size({
      width: @Taffy.Definite(80.0),
      height: @Taffy.MaxContent,
    }),
    greedy_measure,
  )
  assert_eq(r3.width, 80.0)
  assert_eq(calls.val, 1)

  // Narrower than measured_width (50 < 80) -> miss, wraps to height 40
  let r4 = tree.compute_child_layout(
    leaf,
    @Taffy.LayoutInput::compute_size({
      width: @Taffy.Definite(50.0),
      height: @Taffy.MaxContent,
    }),
    greedy_measure,
  )
  assert_eq(r4.width, 50.0)
  assert_eq(r4.height, 40.0)
  assert_eq(calls.val, 2)

  // Wider than constraint_width (500 > 400) -> miss
  let r5 = tree.compute_child_layout(
    leaf,
    @Taffy.LayoutInput::compute_size({
      width: @Taffy.Definite(500.0),
      height: @Taffy.MaxContent,
    }),
    greedy_measure,
  )
  assert_eq(r5.width, 80.0)
  assert_eq(calls.val, 3)

  // Constrained height must NOT take the unconstrained-height monotonic hit
  let _ = tree.compute_child_layout(
    leaf,
    @Taffy.LayoutInput::compute_size({
      width: @Taffy.Definite(300.0),
      height: @Taffy.Definite(100.0),
    }),
    greedy_measure,
  )
  assert_eq(calls.val, 4)

  // MaxContent measurement covers any Definite(next_w >= measured_width)
  let _ = tree.compute_child_layout(
    leaf,
    @Taffy.LayoutInput::compute_size({
      width: @Taffy.MaxContent,
      height: @Taffy.MaxContent,
    }),
    greedy_measure,
  )
  assert_eq(calls.val, 5)
  let r6 = tree.compute_child_layout(
    leaf,
    @Taffy.LayoutInput::compute_size({
      width: @Taffy.Definite(999.0),
      height: @Taffy.MaxContent,
    }),
    greedy_measure,
  )
  assert_eq(r6.width, 80.0)
  assert_eq(calls.val, 5)
}

///|
test "text relayout-boundary backoff skips 3 probes after a miss" {
  let tree = @Taffy.LayoutTree::new()
  let leaf = tree.new_leaf_with_context(
    @Taffy.LayoutStyle::default(),
    @Taffy.LeafContext::new(text="a"),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_size(width=200.0, height=100.0),
    [leaf],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=200.0, height=100.0),
    @Taffy.default_leaf_measure,
  )
  assert_eq(tree.boundary_backoff(leaf), 0)

  let probe_calls = Ref(0)
  let counting_measure = fn(
    input : @Taffy.LayoutInput,
    node : @Taffy.NodeId,
    ctx : @Taffy.LeafContext?,
    style : @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput {
    probe_calls.val = probe_calls.val + 1
    @Taffy.default_leaf_measure(input, node, ctx, style)
  }

  // Miss: text grew ("a" -> "ab"), arms TEXT_BOUNDARY_BACKOFF (3)
  tree.update_context_only(leaf, Some(@Taffy.LeafContext::new(text="ab")))
  assert_true(tree.mark_content_dirty(leaf, counting_measure))
  assert_true(probe_calls.val > 0)
  assert_eq(tree.boundary_backoff(leaf), @Taffy.TEXT_BOUNDARY_BACKOFF)

  // Next 3 ticks skip speculative measure probe completely while decrementing backoff
  let calls_after_miss = probe_calls.val
  for expected_left in [2, 1, 0] {
    let _ = tree.compute_layout_with_measure(
      root,
      @Taffy.SizeSpace::definite(width=200.0, height=100.0),
      @Taffy.default_leaf_measure,
    )
    tree.update_context_only(leaf, Some(@Taffy.LeafContext::new(text="ab")))
    assert_true(tree.mark_content_dirty(leaf, counting_measure))
    assert_eq(probe_calls.val, calls_after_miss)
    assert_eq(tree.boundary_backoff(leaf), expected_left)
  }

  // Backoff exhausted: next tick probes again and succeeds without dirtying root
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=200.0, height=100.0),
    @Taffy.default_leaf_measure,
  )
  tree.update_context_only(leaf, Some(@Taffy.LeafContext::new(text="cd")))
  assert_false(tree.mark_content_dirty(leaf, counting_measure))
  assert_true(probe_calls.val > calls_after_miss)
  assert_false(tree.dirty(root))
  assert_eq(tree.boundary_backoff(leaf), 0)

  // Regression: when `leaf` itself satisfies `is_boundary(leaf)` (e.g. definite-sized
  // non-shrinking flex leaf), `mark_content_dirty` must NOT double-decrement backoff.
  let b_tree = @Taffy.LayoutTree::new()
  let b_leaf = b_tree.new_leaf_with_context(
    {
      ..@Taffy.LayoutStyle::default().with_size(width=80.0, height=20.0),
      flex_shrink: 0.0,
    },
    @Taffy.LeafContext::new(text="a"),
  )
  let b_root = b_tree.new_with_children(
    @Taffy.LayoutStyle::default().with_size(width=200.0, height=100.0),
    [b_leaf],
  )
  let b_calls = Ref(0)
  let b_measure = fn(
    _input : @Taffy.LayoutInput,
    _node : @Taffy.NodeId,
    ctx : @Taffy.LeafContext?,
    _style : @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput {
    b_calls.val = b_calls.val + 1
    let n = match ctx {
      Some(c) => c.text.length().to_double()
      None => 0.0
    }
    @Taffy.LayoutOutput::new(width=n * 8.0, height=20.0)
  }
  let _ = b_tree.compute_layout_with_measure(
    b_root,
    @Taffy.SizeSpace::definite(width=200.0, height=100.0),
    b_measure,
  )
  b_tree.update_context_only(b_leaf, Some(@Taffy.LeafContext::new(text="ab")))
  assert_true(b_tree.mark_content_dirty(b_leaf, b_measure))
  // Must stay at 3 (not double-decremented to 2 by mark_dirty)
  assert_eq(b_tree.boundary_backoff(b_leaf), @Taffy.TEXT_BOUNDARY_BACKOFF)
  let calls_after = b_calls.val
  for expected_left in [2, 1, 0] {
    assert_true(b_tree.mark_content_dirty(b_leaf, b_measure))
    assert_eq(b_calls.val, calls_after)
    assert_eq(b_tree.boundary_backoff(b_leaf), expected_left)
  }
}
