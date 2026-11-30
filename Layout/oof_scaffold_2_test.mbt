///|
test "fixed_claimed_by_filter_ancestor" {
  let tree = @Layout.LayoutTree::new()
  let fixed = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_position(@Layout.Fixed)
    .with_size(width=8.0, height=8.0)
    .with_inset({
      top: @Layout.Length(1.0),
      right: @Layout.Auto,
      bottom: @Layout.Auto,
      left: @Layout.Length(2.0),
    }),
  )
  let mid = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=50.0, height=50.0)
    .with_has_filter(true),
    [fixed],
  )
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=100.0, height=100.0),
    [mid],
  )
  let _ = tree.compute_child_layout(
    root,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=100.0, height=100.0),
    ),
    @Layout.default_leaf_measure,
  )
  assert_eq(tree.hoisted(mid), [fixed])
  let lay = tree.unrounded_layout(fixed)
  assert_eq(lay.x, 2.0)
  assert_eq(lay.y, 1.0)
}

///|
test "overflow_hidden_sets_layout_box_clip" {
  let tree = @Layout.LayoutTree::new()
  let root = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=40.0, height=30.0)
    .with_overflow(@Layout.Hidden, @Layout.Hidden),
  )
  let _ = tree.compute_child_layout(
    root,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=40.0, height=30.0),
    ),
    @Layout.default_leaf_measure,
  )
  let lay = tree.unrounded_layout(root)
  match lay.clip {
    None => fail("expected clip rect")
    Some(r) => {
      assert_eq(r.x, 0.0)
      assert_eq(r.y, 0.0)
      assert_eq(r.w, 40.0)
      assert_eq(r.h, 30.0)
    }
  }
}

///|
test "aspect_ratio_fills_height_from_width" {
  let (w, h) = @Layout.style_sized_axes(
    @Layout.LayoutStyle::default()
    .with_aspect_ratio(Some(2.0))
    .with_intrinsic_size(width=Some(80.0), height=None),
    Some(100.0),
    Some(100.0),
  )
  assert_eq(w, Some(80.0))
  assert_eq(h, Some(40.0))
}

///|
test "aspect_ratio_fills_width_from_height" {
  let (w, h) = @Layout.style_sized_axes(
    @Layout.LayoutStyle::default()
    .with_aspect_ratio(Some(2.0))
    .with_intrinsic_size(width=None, height=Some(25.0)),
    None,
    None,
  )
  assert_eq(w, Some(50.0))
  assert_eq(h, Some(25.0))
}

///|
test "block_aspect_ratio_on_layout" {
  let tree = @Layout.LayoutTree::new()
  let root = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_aspect_ratio(Some(2.0))
    .with_intrinsic_size(width=Some(60.0), height=None),
  )
  let _ = tree.compute_child_layout(
    root,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=200.0, height=200.0),
    ),
    @Layout.default_leaf_measure,
  )
  let lay = tree.unrounded_layout(root)
  assert_eq(lay.width, 60.0)
  assert_eq(lay.height, 30.0)
}

///|
test "oof_absolute_aspect_ratio" {
  let tree = @Layout.LayoutTree::new()
  let child = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_position(@Layout.Absolute)
    .with_aspect_ratio(Some(2.0))
    .with_intrinsic_size(width=Some(40.0), height=None)
    .with_inset({
      top: @Layout.Length(5.0),
      right: @Layout.Auto,
      bottom: @Layout.Auto,
      left: @Layout.Length(3.0),
    }),
  )
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=200.0, height=100.0),
    [child],
  )
  let _ = tree.compute_child_layout(
    root,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=200.0, height=100.0),
    ),
    @Layout.default_leaf_measure,
  )
  let lay = tree.unrounded_layout(child)
  assert_eq(lay.width, 40.0)
  assert_eq(lay.height, 20.0)
  assert_eq(lay.x, 3.0)
  assert_eq(lay.y, 5.0)
}

///|
test "min_content_uses_intrinsic_stub" {
  let (w, h) = @Layout.style_content_size_stub(
    @Layout.LayoutStyle::default()
    .with_aspect_ratio(Some(1.0))
    .with_intrinsic_size(width=Some(16.0), height=None),
    @Layout.MinContent,
    @Layout.MinContent,
  )
  assert_eq(w, Some(16.0))
  assert_eq(h, Some(16.0))
}

///|
test "oof_auto_inset_stretch_one_side" {
  let area : @Layout.OofPositioningArea = {
    width: 100.0,
    height: 80.0,
    offset_x: 0.0,
    offset_y: 0.0,
  }
  let cand : @Layout.OofCandidate = {
    node: @Layout.NodeId::from_index(0),
    position: @Layout.Absolute,
    static_x: 0.0,
    static_y: 0.0,
    avoid_left: None,
    avoid_right: None,
  }
  // left only + auto size → stretch to right edge
  let inset_l : @Layout.InsetEdges = {
    top: @Layout.Auto,
    right: @Layout.Auto,
    bottom: @Layout.Auto,
    left: @Layout.Length(20.0),
  }
  let (x, _y, w, h) = @Layout.oof_scaffold_place(
    area,
    cand,
    inset_l,
    @Layout.Edges::zero(),
    None,
    None,
  )
  assert_eq(x, 20.0)
  assert_eq(w, 80.0)
  assert_eq(h, 0.0)
  // right only
  let inset_r : @Layout.InsetEdges = {
    top: @Layout.Auto,
    right: @Layout.Length(10.0),
    bottom: @Layout.Auto,
    left: @Layout.Auto,
  }
  let (x2, _, w2, _) = @Layout.oof_scaffold_place(
    area,
    cand,
    inset_r,
    @Layout.Edges::zero(),
    None,
    None,
  )
  assert_eq(w2, 90.0)
  assert_eq(x2, 0.0)
}

///|
test "oof_absolute_fill_cb_with_insets" {
  let tree = @Layout.LayoutTree::new()
  let child = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_position(@Layout.Absolute)
    .with_inset({
      top: @Layout.Length(5.0),
      right: @Layout.Length(5.0),
      bottom: @Layout.Length(5.0),
      left: @Layout.Length(5.0),
    }),
  )
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=200.0, height=100.0),
    [child],
  )
  let _ = tree.compute_child_layout(
    root,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=200.0, height=100.0),
    ),
    @Layout.default_leaf_measure,
  )
  let lay = tree.unrounded_layout(child)
  assert_eq(lay.x, 5.0)
  assert_eq(lay.y, 5.0)
  assert_eq(lay.width, 190.0)
  assert_eq(lay.height, 90.0)
}

///|
// One inset and auto size shrinks to fit (CSS, taffy); both insets stretch.
test "oof_absolute_left_only_auto_size_shrinks_to_fit" {
  let tree = @Layout.LayoutTree::new()
  let child = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_position(@Layout.Absolute)
    .with_inset({
      top: @Layout.Length(0.0),
      right: @Layout.Auto,
      bottom: @Layout.Length(0.0),
      left: @Layout.Length(40.0),
    }),
  )
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=100.0, height=50.0),
    [child],
  )
  let _ = tree.compute_child_layout(
    root,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=100.0, height=50.0),
    ),
    @Layout.default_leaf_measure,
  )
  let lay = tree.unrounded_layout(child)
  assert_eq(lay.x, 40.0)
  assert_eq(lay.y, 0.0)
  assert_eq(lay.width, 0.0)
  assert_eq(lay.height, 50.0)
}

///|
test "resolve_horizontal_auto_margins_splits_free" {
  let (l, r) = @Layout.resolve_horizontal_auto_margins(
    100.0, 40.0, 0.0, 0.0, true, true,
  )
  assert_eq(l, 30.0)
  assert_eq(r, 30.0)
}

///|
test "sticky_range_applies_scroller_scroll_padding" {
  let tree = @Layout.LayoutTree::new()
  let sticky = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_position(@Layout.Sticky)
    .with_size(width=100.0, height=20.0)
    .with_inset({
      top: @Layout.Length(10.0),
      right: @Layout.Auto,
      bottom: @Layout.Auto,
      left: @Layout.Auto,
    }),
  )
  let body = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=100.0, height=180.0),
  )
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=100.0, height=200.0)
    .with_scroll_padding({ top: 20.0, right: 0.0, bottom: 0.0, left: 0.0, }),
    [sticky, body],
  )
  tree.set_scrollport(root, false)
  let _ = tree.compute_child_layout(
    root,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=100.0, height=200.0),
    ),
    @Layout.default_leaf_measure,
  )
  match tree.sticky_range(sticky) {
    None => fail("expected sticky range with scroll-padding")
    Some(range) => {
      // pad_lead=20 → at_adj=-20, start=-30; bound_adj=180; travel=180; end=150
      assert_eq(range.start, -30.0)
      assert_eq(range.end, 150.0)
    }
  }
}

///|
test "sticky_range_applies_target_scroll_margin" {
  let tree = @Layout.LayoutTree::new()
  let sticky = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_position(@Layout.Sticky)
    .with_size(width=100.0, height=20.0)
    .with_inset({
      top: @Layout.Length(0.0),
      right: @Layout.Auto,
      bottom: @Layout.Auto,
      left: @Layout.Auto,
    })
    .with_scroll_margin({ top: 5.0, right: 0.0, bottom: 8.0, left: 0.0, }),
  )
  let body = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=100.0, height=180.0),
  )
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=100.0, height=200.0),
    [sticky, body],
  )
  tree.set_scrollport(root, false)
  let _ = tree.compute_child_layout(
    root,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=100.0, height=200.0),
    ),
    @Layout.default_leaf_measure,
  )
  match tree.sticky_range(sticky) {
    None => fail("expected sticky range with scroll-margin")
    Some(range) => {
      // at_adj=0+5=5, start=5; bound_adj=200-8=192; travel=192-5-20=167; end=172
      assert_eq(range.start, 5.0)
      assert_eq(range.end, 172.0)
    }
  }
}

///|
/// Auto-sized Absolute: shrink-to-fit from leaf measure (text×8), then place.
test "oof_absolute_shrink_to_fit_auto_size" {
  let tree = @Layout.LayoutTree::new()
  let abs = tree.new_leaf_with_context(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_position(@Layout.Absolute)
    .with_inset({
      top: @Layout.Auto,
      right: @Layout.Auto,
      bottom: @Layout.Auto,
      left: @Layout.Auto,
    }),
    @Layout.LeafContext::new(text="ABCD"),
  )
  let body = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=10.0, height=10.0),
  )
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=200.0, height=100.0),
    [body, abs],
  )
  let _ = tree.compute_child_layout(
    root,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=200.0, height=100.0),
    ),
    @Layout.default_leaf_measure,
  )
  let lay = tree.unrounded_layout(abs)
  // Both insets Auto → shrink-to-fit measure + static position (after in-flow body).
  // "ABCD" → 4*8 = 32 wide, height 16
  assert_eq(lay.width, 32.0)
  assert_eq(lay.height, 16.0)
  assert_eq(tree.hoisted(root), [abs])
}

///|
/// Absolute with Block child: full place runs nested PerformLayout under resolved box.
test "oof_absolute_full_place_nested_child" {
  let tree = @Layout.LayoutTree::new()
  let inner = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=15.0, height=12.0),
  )
  let abs = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_position(@Layout.Absolute)
    .with_size(width=15.0, height=12.0)
    .with_inset({
      top: @Layout.Length(4.0),
      right: @Layout.Auto,
      bottom: @Layout.Auto,
      left: @Layout.Length(6.0),
    }),
    [inner],
  )
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Block)
    .with_size(width=100.0, height=80.0),
    [abs],
  )
  let _ = tree.compute_child_layout(
    root,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=100.0, height=80.0),
    ),
    @Layout.default_leaf_measure,
  )
  let lay = tree.unrounded_layout(abs)
  assert_eq(lay.x, 6.0)
  assert_eq(lay.y, 4.0)
  assert_eq(lay.width, 15.0)
  assert_eq(lay.height, 12.0)
  let li = tree.unrounded_layout(inner)
  assert_eq(li.x, 0.0)
  assert_eq(li.y, 0.0)
  assert_eq(li.width, 15.0)
  assert_eq(li.height, 12.0)
  assert_eq(tree.hoisted(root), [abs])
}
