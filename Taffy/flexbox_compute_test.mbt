///|
test "flex_resolve_normal_alignment" {
  assert_eq(@Taffy.flex_resolve_normal_alignment(@Taffy.Normal), @Taffy.Stretch)
  assert_eq(@Taffy.flex_resolve_normal_alignment(@Taffy.Center), @Taffy.Center)
}

///|
test "flex_sum_axis_gaps" {
  assert_eq(@Taffy.flex_sum_axis_gaps(8.0, 0), 0.0)
  assert_eq(@Taffy.flex_sum_axis_gaps(8.0, 1), 0.0)
  assert_eq(@Taffy.flex_sum_axis_gaps(8.0, 3), 16.0)
}

///|
test "flex_resolve_dimension percent" {
  assert_eq(
    @Taffy.flex_resolve_dimension(@Taffy.Dimension::length(10.0), None),
    Some(10.0),
  )
  assert_eq(
    @Taffy.flex_resolve_dimension(@Taffy.Dimension::percent(0.5), Some(200.0)),
    Some(100.0),
  )
  assert_eq(
    @Taffy.flex_resolve_dimension(@Taffy.Dimension::auto(), Some(100.0)),
    None,
  )
}

///|
test "compute_flexbox empty with definite style" {
  let tree = @Taffy.LayoutTree::new()
  let style = @Taffy.LayoutStyle::default().with_size(width=120.0, height=40.0)
  let root = tree.new_leaf(style)
  let out = @Taffy.compute_flexbox_layout(
    tree,
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=800.0, height=600.0),
    ),
    @Taffy.default_leaf_measure,
  )
  assert_eq(
    out,
    @Taffy.LayoutOutput::new(width=120.0, height=40.0).with_overflow_rect(
      0.0, 0.0, 0.0, 0.0, 120.0, 40.0,
    ),
  )
}

///|
test "compute_flexbox ComputeSize short-circuit" {
  let tree = @Taffy.LayoutTree::new()
  let style = @Taffy.LayoutStyle::default().with_size(width=50.0, height=25.0)
  let root = tree.new_leaf(style)
  let out = @Taffy.compute_flexbox_layout(
    tree,
    root,
    @Taffy.LayoutInput::compute_size(
      @Taffy.SizeSpace::definite(width=100.0, height=100.0),
    ),
    @Taffy.default_leaf_measure,
  )
  assert_eq(out, @Taffy.LayoutOutput::new(width=50.0, height=25.0))
}

///|
test "compute_flexbox non-empty sizes from children" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=10.0),
  )
  let b = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=60.0, height=10.0),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_flex_direction(@Taffy.Row),
    [a, b],
  )
  let out = @Taffy.compute_flexbox_layout(
    tree,
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=800.0, height=600.0),
    ),
    @Taffy.default_leaf_measure,
  )
  assert_eq(out.width, 100.0)
  assert_eq(out.height, 10.0)
}

///|
test "flex_determine_available_space subtracts inset" {
  let space = @Taffy.flex_determine_available_space(
    Some(100.0),
    None,
    @Taffy.SizeSpace::definite(width=200.0, height=50.0),
    10.0,
    4.0,
  )
  assert_eq(space.width, @Taffy.Definite(90.0))
  assert_eq(space.height, @Taffy.Definite(46.0))
}

///|
test "flex_collect_lines wraps on definite main" {
  let items : Array[@Taffy.FlexItem] = []
  let orders : Array[UInt32] = [0U, 1U, 2U]
  for i = 0; i < 3; i = i + 1 {
    let it = @Taffy.FlexItem::new(@Taffy.NodeId::from_index(i), order=orders[i])
    it.hypothetical_outer_main = 40.0
    it.target_main = 40.0
    items.push(it)
  }
  let lines = @Taffy.flex_collect_lines(
    items,
    true,
    true,
    @Taffy.Definite(90.0),
    0.0,
  )
  assert_eq(lines.length(), 2)
  assert_eq(lines[0].count, 2)
  assert_eq(lines[1].count, 1)
}

///|
test "flex_resolve_flexible_lengths grows" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=20.0, height=10.0),
  )
  let b = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=20.0, height=10.0),
  )
  let root_style = @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_size(width=100.0, height=10.0)
  let root = tree.new_with_children(root_style, [a, b])
  let constants = @Taffy.flex_algo_constants(
    root_style,
    Some(100.0),
    Some(10.0),
  )
  let items = @Taffy.flex_generate_anonymous_items(tree, root, constants)
  @Taffy.flex_apply_base_sizes(
    tree,
    items,
    constants,
    @Taffy.SizeSpace::definite(width=100.0, height=10.0),
    @Taffy.default_leaf_measure,
  )
  items[0].flex_grow = 1.0
  items[1].flex_grow = 1.0
  let lines = @Taffy.flex_collect_lines(
    items,
    false,
    true,
    @Taffy.Definite(100.0),
    0.0,
  )
  @Taffy.flex_resolve_flexible_lengths(items, lines[0], Some(100.0), 0.0)
  assert_eq(items[0].target_main, 50.0)
  assert_eq(items[1].target_main, 50.0)
}

///|
test "compute_flexbox grows children to fill" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(
    @Taffy.LayoutStyle::default()
    .with_size(width=20.0, height=10.0)
    .with_grow(1.0),
  )
  let b = tree.new_leaf(
    @Taffy.LayoutStyle::default()
    .with_size(width=20.0, height=10.0)
    .with_grow(1.0),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_size(width=100.0, height=10.0),
    [a, b],
  )
  let out = @Taffy.compute_flexbox_layout(
    tree,
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=100.0, height=10.0),
    ),
    @Taffy.default_leaf_measure,
  )
  assert_eq(out.width, 100.0)
  assert_eq(out.height, 10.0)
}

///|
test "flex_algo_constants reads wrap" {
  let style = @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_wrap(@Taffy.Wrap)
    .with_size(width=100.0, height=40.0)
  let c = @Taffy.flex_algo_constants(style, Some(100.0), Some(40.0))
  assert_eq(c.is_wrap, true)
  let nowrap = @Taffy.LayoutStyle::default().with_wrap(@Taffy.NoWrap)
  let c2 = @Taffy.flex_algo_constants(nowrap, Some(100.0), Some(40.0))
  assert_eq(c2.is_wrap, false)
}

///|
test "content measure drives flex base" {
  let tree = @Taffy.LayoutTree::new()
  let leaf = tree.new_leaf_with_context(
    @Taffy.LayoutStyle::default(),
    @Taffy.LeafContext::new(text="abcd"),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_flex_direction(@Taffy.Row),
    [leaf],
  )
  let out = @Taffy.compute_flexbox_layout(
    tree,
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=800.0, height=600.0),
    ),
    @Taffy.default_leaf_measure,
  )
  assert_eq(out.width, 32.0)
  assert_eq(out.height, 16.0)
}

///|
test "cross stretch fills line height" {
  let tree = @Taffy.LayoutTree::new()
  let tall = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=50.0),
  )
  let stretchy = tree.new_leaf(@Taffy.LayoutStyle::default())
  tree.set_style(stretchy, {
    ..@Taffy.LayoutStyle::default(),
    width: @Taffy.Length(40.0),
    height: @Taffy.Auto,
  })
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_align_items(@Taffy.Stretch)
    .with_size(width=80.0, height=50.0),
    [tall, stretchy],
  )
  let out = @Taffy.compute_flexbox_layout(
    tree,
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=80.0, height=50.0),
    ),
    @Taffy.default_leaf_measure,
  )
  assert_eq(out.width, 80.0)
  assert_eq(out.height, 50.0)
  let laid = tree.unrounded_layout(stretchy)
  assert_eq(laid.height, 50.0)
}

///|
/// Two wrap lines + AlignContent::SpaceBetween → second line pushed to bottom.
test "align_content_space_between_two_lines" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=10.0),
  )
  let b = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=10.0),
  )
  let c = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=10.0),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_wrap(@Taffy.Wrap)
    .with_align_content(@Taffy.AlignContent::SpaceBetween)
    .with_size(width=80.0, height=40.0),
    [a, b, c],
  )
  let out = @Taffy.compute_flexbox_layout(
    tree,
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=80.0, height=40.0),
    ),
    @Taffy.default_leaf_measure,
  )
  assert_eq(out.width, 80.0)
  assert_eq(out.height, 40.0)
  // 2 lines × 10; free=20 → SpaceBetween puts line1 at y=30
  let la = tree.unrounded_layout(a)
  let lc = tree.unrounded_layout(c)
  assert_eq(la.y, 0.0)
  assert_eq(lc.y, 30.0)
}

///|
/// AlignContent::Center centers the packed lines in free cross space.
test "align_content_center_two_lines" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=10.0),
  )
  let b = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=10.0),
  )
  let c = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=10.0),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_wrap(@Taffy.Wrap)
    .with_align_content(@Taffy.AlignContent::Center)
    .with_size(width=80.0, height=40.0),
    [a, b, c],
  )
  let out = @Taffy.compute_flexbox_layout(
    tree,
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=80.0, height=40.0),
    ),
    @Taffy.default_leaf_measure,
  )
  assert_eq(out.width, 80.0)
  assert_eq(out.height, 40.0)
  // free=20 → first offset 10; line1 at 20
  let la = tree.unrounded_layout(a)
  let lc = tree.unrounded_layout(c)
  assert_eq(la.y, 10.0)
  assert_eq(lc.y, 20.0)
}

///|
/// Nested flex under PerformLayout: outer places inner with known size so
/// grandchildren get final unrounded boxes (taffy calculate_flex_item).
test "nested_flex_perform_layout_places_grandchildren" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=10.0),
  )
  let b = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=10.0),
  )
  let inner = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Column)
    .with_size(width=40.0, height=40.0),
    [a, b],
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_size(width=80.0, height=40.0),
    [inner],
  )
  let out = @Taffy.compute_flexbox_layout(
    tree,
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=80.0, height=40.0),
    ),
    @Taffy.default_leaf_measure,
  )
  assert_eq(out.width, 80.0)
  assert_eq(out.height, 40.0)
  let li = tree.unrounded_layout(inner)
  assert_eq(li.x, 0.0)
  assert_eq(li.y, 0.0)
  assert_eq(li.width, 40.0)
  assert_eq(li.height, 40.0)
  let la = tree.unrounded_layout(a)
  let lb = tree.unrounded_layout(b)
  assert_eq(la.y, 0.0)
  assert_eq(lb.y, 10.0)
  assert_eq(la.height, 10.0)
  assert_eq(lb.height, 10.0)
}

///|
test "flex_main_margin_auto_centers_row_item" {
  let tree = @Taffy.LayoutTree::new()
  let child = tree.new_leaf(
    @Taffy.LayoutStyle::default()
    .with_display(@Taffy.Flex)
    .with_size(width=20.0, height=10.0)
    .with_margin_auto({ left: true, right: true, top: false, bottom: false, }),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_display(@Taffy.Flex)
    .with_flex_direction(@Taffy.Row)
    .with_size(width=100.0, height=20.0),
    [child],
  )
  let _ = tree.compute_child_layout(
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=100.0, height=20.0),
    ),
    @Taffy.default_leaf_measure,
  )
  let lay = tree.unrounded_layout(child)
  assert_eq(lay.width, 20.0)
  assert_eq(lay.x, 40.0)
}

///|
test "flex_row_rtl_mirrors_main_axis" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=20.0, height=10.0),
  )
  let b = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=30.0, height=10.0),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_writing_direction(@Taffy.Rtl)
    .with_size(width=100.0, height=20.0),
    [a, b],
  )
  let _ = tree.compute_child_layout(
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=100.0, height=20.0),
    ),
    @Taffy.default_leaf_measure,
  )
  // LTR would place a@0 b@20; RTL mirrors → a at 80, b at 50
  assert_eq(tree.unrounded_layout(a).x, 80.0)
  assert_eq(tree.unrounded_layout(b).x, 50.0)
}

///|
test "flex_scroll_column_does_not_crush_children" {
  let tree = @Taffy.LayoutTree::new()
  let children : Array[@Taffy.NodeId] = []
  for _ in 0..<20 {
    children.push(
      tree.new_leaf({
        ..@Taffy.LayoutStyle::default().with_size(width=300.0, height=60.0),
        flex_shrink: 1.0,
      }),
    )
  }
  let root_style = {
    ..@Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Column)
    .with_size(width=300.0, height=200.0),
    overflow_x: @Taffy.LayoutOverflow::Hidden,
    overflow_y: @Taffy.LayoutOverflow::Scroll,
  }
  let root = tree.new_with_children(root_style, children)
  let out = tree.compute_child_layout(
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=300.0, height=200.0),
    ),
    @Taffy.default_leaf_measure,
  )
  assert_eq(out.width, 300.0)
  assert_eq(out.height, 200.0)
  let mut max_bottom = 0.0
  for i in 0..<children.length() {
    let lay = tree.unrounded_layout(children[i])
    assert_eq(lay.height, 60.0)
    assert_eq(lay.y, i.to_double() * 60.0)
    let bottom = lay.y + lay.height
    if bottom > max_bottom {
      max_bottom = bottom
    }
  }
  assert_eq(max_bottom, 1200.0)
}

///|
test "flex_row_gap_vs_column_gap_independent" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=45.0, height=15.0),
  )
  let b = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=45.0, height=15.0),
  )
  let c = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=45.0, height=15.0),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_wrap(@Taffy.Wrap)
    .with_align_content(@Taffy.AlignContent::FlexStart)
    .with_column_gap(10.0)
    .with_row_gap(20.0)
    .with_size(width=100.0, height=100.0),
    [a, b, c],
  )
  ignore(
    tree.compute_child_layout(
      root,
      @Taffy.LayoutInput::perform_layout(
        @Taffy.SizeSpace::definite(width=100.0, height=100.0),
      ),
      @Taffy.default_leaf_measure,
    ),
  )
  assert_eq(tree.unrounded_layout(a).x, 0.0)
  assert_eq(tree.unrounded_layout(b).x, 55.0)
  assert_eq(tree.unrounded_layout(c).x, 0.0)
  assert_eq(tree.unrounded_layout(c).y, 35.0)

  // Column wrap swaps axes: row_gap=20 on main (Y), column_gap=10 on cross (X)
  let tree2 = @Taffy.LayoutTree::new()
  let d = tree2.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=15.0, height=45.0),
  )
  let e = tree2.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=15.0, height=45.0),
  )
  let f = tree2.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=15.0, height=45.0),
  )
  let col_root = tree2.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Column)
    .with_wrap(@Taffy.Wrap)
    .with_align_content(@Taffy.AlignContent::FlexStart)
    .with_column_gap(10.0)
    .with_row_gap(20.0)
    .with_size(width=100.0, height=110.0),
    [d, e, f],
  )
  ignore(
    tree2.compute_child_layout(
      col_root,
      @Taffy.LayoutInput::perform_layout(
        @Taffy.SizeSpace::definite(width=100.0, height=110.0),
      ),
      @Taffy.default_leaf_measure,
    ),
  )
  assert_eq(tree2.unrounded_layout(d).y, 0.0)
  assert_eq(tree2.unrounded_layout(e).y, 65.0)
  assert_eq(tree2.unrounded_layout(f).x, 25.0)
  assert_eq(tree2.unrounded_layout(f).y, 0.0)
}

///|
test "flex_baseline_alignment_uses_first_baseline" {
  let tree = @Taffy.LayoutTree::new()
  let a = tree.new_leaf_with_context(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=30.0),
    @Taffy.LeafContext::new(text="a"),
  )
  let b = tree.new_leaf_with_context(
    @Taffy.LayoutStyle::default().with_size(width=40.0, height=30.0),
    @Taffy.LeafContext::new(text="b"),
  )
  let root = tree.new_with_children(
    {
      ..@Taffy.LayoutStyle::default()
      .with_flex_direction(@Taffy.Row)
      .with_align_items(@Taffy.Baseline),
      width: @Taffy.Dimension::length(200.0),
    },
    [a, b],
  )
  let measure = fn(
    _inp : @Taffy.LayoutInput,
    _nid : @Taffy.NodeId,
    ctx : @Taffy.LeafContext?,
    _st : @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput {
    match ctx {
      Some(c) if c.text == "a" =>
        @Taffy.LayoutOutput::with_baseline(width=40.0, height=30.0, Some(10.0))
      _ =>
        @Taffy.LayoutOutput::with_baseline(width=40.0, height=30.0, Some(24.0))
    }
  }
  let out = @Taffy.compute_flexbox_layout(
    tree,
    root,
    @Taffy.LayoutInput::perform_layout(
      @Taffy.SizeSpace::definite(width=200.0, height=100.0),
    ),
    measure,
  )
  assert_eq(tree.unrounded_layout(b).y, 0.0)
  assert_eq(tree.unrounded_layout(a).y, 14.0)
  assert_eq(out.height, 44.0)
}

///|
test "flex_scroll_intrinsic_contribution_clamped_by_flex_basis" {
  let tree = @Taffy.LayoutTree::new()
  let wide = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=300.0, height=20.0),
  )
  let scroller = tree.new_with_children(
    {
      ..@Taffy.LayoutStyle::default()
      .with_flex_direction(@Taffy.Row)
      .with_margin({ top: 0.0, right: 5.0, bottom: 0.0, left: 5.0, }),
      flex_basis: @Taffy.Length(60.0),
      overflow_x: @Taffy.LayoutOverflow::Scroll,
    },
    [wide],
  )
  let outer = tree.new_with_children(
    @Taffy.LayoutStyle::default().with_flex_direction(@Taffy.Row),
    [scroller],
  )
  let out = @Taffy.compute_flexbox_layout(
    tree,
    outer,
    @Taffy.LayoutInput::compute_size({
      width: @Taffy.MaxContent,
      height: @Taffy.MaxContent,
    }),
    @Taffy.default_leaf_measure,
  )
  // Scroll item contributes flex_basis (60) + margins (10) = 70, NOT child 300!
  assert_eq(out.width, 70.0)
}

///|
test "flex_clip_overflow_does_not_enable_scrollport" {
  let tree = @Taffy.LayoutTree::new()
  let leaf = tree.new_leaf_with_context(
    {
      ..@Taffy.LayoutStyle::default().with_flex_direction(@Taffy.Row),
      overflow_x: @Taffy.LayoutOverflow::Clip,
    },
    @Taffy.LeafContext::new(text="hello"),
  )
  let root = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_size(width=10.0, height=40.0),
    [leaf],
  )
  ignore(
    @Taffy.compute_flexbox_layout(
      tree,
      root,
      @Taffy.LayoutInput::perform_layout(
        @Taffy.SizeSpace::definite(width=10.0, height=40.0),
      ),
      @Taffy.default_leaf_measure,
    ),
  )
  // Clip preserves min-content floor (default_leaf_measure gives 40px for 5 chars)
  assert_eq(tree.unrounded_layout(leaf).width, 40.0)
}

///|
test "flex_wrap_ignores_ieee754_ulp_loss_across_padding_roundtrip" {
  let tree = @Taffy.LayoutTree::new()
  // 57.2 + 8 + 88.4 + 8 + 88.4 == 250.00000000000003; (250.00000000000003 + 32) - 32 == 250.0
  let a = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=57.2, height=23.0),
  )
  let b = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=88.4, height=23.0),
  )
  let c = tree.new_leaf(
    @Taffy.LayoutStyle::default().with_size(width=88.4, height=23.0),
  )
  let wrap_row = tree.new_with_children(
    @Taffy.LayoutStyle::default()
    .with_flex_direction(@Taffy.Row)
    .with_wrap(@Taffy.Wrap)
    .with_column_gap(8.0)
    .with_row_gap(8.0),
    [a, b, c],
  )
  let card = tree.new_with_children(
    {
      ..@Taffy.LayoutStyle::default().with_flex_direction(@Taffy.Column),
      padding: @Taffy.Edges::all(16.0),
      align_items: @Taffy.AlignItems::Start,
    },
    [wrap_row],
  )
  let root = tree.new_with_children(
    {
      ..@Taffy.LayoutStyle::default().with_flex_direction(@Taffy.Column),
      align_items: @Taffy.AlignItems::Start,
      width: @Taffy.Dimension::Length(448.0),
      height: @Taffy.Dimension::Length(400.0),
    },
    [card],
  )
  ignore(
    tree.compute_child_layout(
      root,
      @Taffy.LayoutInput::perform_layout(
        @Taffy.SizeSpace::definite(width=448.0, height=400.0),
      ),
      @Taffy.default_leaf_measure,
    ),
  )
  assert_eq(tree.unrounded_layout(c).y, 0.0)
  assert_eq(tree.unrounded_layout(wrap_row).height, 23.0)
}
