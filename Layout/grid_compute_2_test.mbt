///|
test "compute_grid Auto + Length mix and gap" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf(
    @Layout.LayoutStyle::default().with_size(width=25.0, height=12.0),
  )
  let b = tree.new_leaf(
    @Layout.LayoutStyle::default().with_size(width=10.0, height=8.0),
  )
  let root = tree.new_with_children(
    {
      ..@Layout.LayoutStyle::default()
      .with_display(@Layout.Grid)
      .with_padding(@Layout.Edges::symmetric(horizontal=2.0, vertical=1.0))
      .with_grid_template_columns([
        @Layout.Dimension::auto(),
        @Layout.Dimension::length(20.0),
      ])
      .with_grid_template_rows([@Layout.Dimension::auto()]),
      gap: 5.0,
    },
    [a, b],
  )
  let out = @Layout.compute_grid_layout(
    tree,
    root,
    @Layout.LayoutInput::perform_layout({
      width: @Layout.MaxContent,
      height: @Layout.MaxContent,
    }),
  )
  // Auto 25 + Length 20 + gap 5 + pad_w 4 = 54; row max(12,8)=12 + pad_h 2 = 14
  assert_eq(out.width, 54.0)
  assert_eq(out.height, 14.0)
  let la = tree.unrounded_layout(a)
  let lb = tree.unrounded_layout(b)
  assert_eq(la.x, 2.0)
  assert_eq(la.y, 1.0)
  assert_eq(la.width, 25.0)
  assert_eq(la.height, 12.0)
  assert_eq(lb.x, 32.0) // 2 + 25 + gap 5
  assert_eq(lb.y, 1.0)
  // Stretch + definite size → keep inherent; Length col is 20, Auto row is 12.
  assert_eq(lb.width, 10.0)
  assert_eq(lb.height, 8.0)
}

///|
test "compute_grid Auto + Fr fills remaining in definite container" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf(
    @Layout.LayoutStyle::default().with_size(width=30.0, height=20.0),
  )
  let b = tree.new_leaf(@Layout.LayoutStyle::default())
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Grid)
    .with_size(width=100.0, height=40.0)
    .with_grid_template_columns([
      @Layout.Dimension::auto(),
      @Layout.Dimension::fr(1.0),
    ])
    .with_grid_template_rows([@Layout.Dimension::length(40.0)]),
    [a, b],
  )
  let out = @Layout.compute_grid_layout(
    tree,
    root,
    @Layout.LayoutInput::perform_layout(
      @Layout.SizeSpace::definite(width=800.0, height=600.0),
    ),
  )
  assert_eq(out.width, 100.0)
  assert_eq(out.height, 40.0)
  let la = tree.unrounded_layout(a)
  let lb = tree.unrounded_layout(b)
  assert_eq(la.width, 30.0)
  // Stretch + definite height → keep 20; row track is Length 40.
  assert_eq(la.height, 20.0)
  assert_eq(lb.x, 30.0)
  assert_eq(lb.width, 70.0) // remaining after Auto 30
  assert_eq(lb.height, 40.0) // Auto-sized item Stretch-fills Fr/Length cell
}

///|
test "compute_grid Auto track measures leaf without style size" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf_with_context(
    @Layout.LayoutStyle::default(),
    @Layout.LeafContext::new(text="abcd"),
  )
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Grid)
    .with_grid_template_columns([@Layout.Dimension::auto()])
    .with_grid_template_rows([@Layout.Dimension::auto()]),
    [a],
  )
  let out = @Layout.compute_grid_layout(
    tree,
    root,
    @Layout.LayoutInput::perform_layout({
      width: @Layout.MaxContent,
      height: @Layout.MaxContent,
    }),
  )
  // default_leaf_measure: text len 4 × 8 = 32, height 16
  assert_eq(out.width, 32.0)
  assert_eq(out.height, 16.0)
  let la = tree.unrounded_layout(a)
  assert_eq(la.width, 32.0)
  assert_eq(la.height, 16.0)
}

///|
test "compute_grid empty Auto tracks stay zero under MaxContent" {
  let tree = @Layout.LayoutTree::new()
  let root = tree.new_leaf(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Grid)
    .with_grid_template_columns([
      @Layout.Dimension::auto(),
      @Layout.Dimension::length(10.0),
    ])
    .with_grid_template_rows([@Layout.Dimension::auto()]),
  )
  let out = @Layout.compute_grid_layout(
    tree,
    root,
    @Layout.LayoutInput::perform_layout({
      width: @Layout.MaxContent,
      height: @Layout.MaxContent,
    }),
  )
  // Auto empty → 0; Length 10; Auto row empty → 0
  assert_eq(out.width, 10.0)
  assert_eq(out.height, 0.0)
}

///|
test "grid_align_tracks Center FlexEnd SpaceBetween Stretch" {
  // content 100, two tracks 20+20, gap 0 → free 60
  let sizes_c = [20.0, 20.0]
  let off_c = @Layout.grid_align_tracks(
    sizes_c,
    0.0,
    100.0,
    0.0,
    @Layout.AlignContent::Center,
  )
  assert_eq(off_c[0], 30.0)
  assert_eq(off_c[1], 50.0)
  assert_eq(sizes_c[0], 20.0)

  let sizes_e = [20.0, 20.0]
  let off_e = @Layout.grid_align_tracks(
    sizes_e,
    0.0,
    100.0,
    0.0,
    @Layout.AlignContent::FlexEnd,
  )
  assert_eq(off_e[0], 60.0)
  assert_eq(off_e[1], 80.0)

  let sizes_b = [20.0, 20.0]
  let off_b = @Layout.grid_align_tracks(
    sizes_b,
    0.0,
    100.0,
    0.0,
    @Layout.AlignContent::SpaceBetween,
  )
  assert_eq(off_b[0], 0.0)
  assert_eq(off_b[1], 80.0)

  let (off_s, sizes_s) = @Layout.grid_align_tracks_with_sizes(
    [20.0, 20.0],
    0.0,
    100.0,
    0.0,
    @Layout.AlignContent::Stretch,
  )
  assert_eq(sizes_s[0], 50.0)
  assert_eq(sizes_s[1], 50.0)
  assert_eq(off_s[0], 0.0)
  assert_eq(off_s[1], 50.0)
}

///|
/// align-content and justify-content Center distribute free space on both axes.
test "compute_grid align_content Center places tracks in free space" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf(
    @Layout.LayoutStyle::default().with_size(width=20.0, height=10.0),
  )
  let b = tree.new_leaf(
    @Layout.LayoutStyle::default().with_size(width=20.0, height=10.0),
  )
  let root = tree.new_with_children(
    {
      ..@Layout.LayoutStyle::default()
      .with_display(@Layout.Grid)
      .with_align_content(@Layout.AlignContent::Center)
      .with_align_items(@Layout.FlexStart)
      .with_size(width=100.0, height=80.0)
      .with_grid_template_columns([
        @Layout.Dimension::length(20.0),
        @Layout.Dimension::length(20.0),
      ])
      .with_grid_template_rows([@Layout.Dimension::length(10.0)]),
      justify_content: @Layout.AlignContent::Center,
    },
    [a, b],
  )
  ignore(
    @Layout.compute_grid_layout(
      tree,
      root,
      @Layout.LayoutInput::perform_layout(
        @Layout.SizeSpace::definite(width=800.0, height=600.0),
      ),
    ),
  )
  let la = tree.unrounded_layout(a)
  let lb = tree.unrounded_layout(b)
  // cols free 60 → +30; rows free 70 → +35
  assert_eq(la.x, 30.0)
  assert_eq(la.y, 35.0)
  assert_eq(lb.x, 50.0)
  assert_eq(lb.y, 35.0)
}

///|
test "compute_grid justify_content SpaceBetween spreads columns" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf(
    @Layout.LayoutStyle::default().with_size(width=20.0, height=20.0),
  )
  let b = tree.new_leaf(
    @Layout.LayoutStyle::default().with_size(width=20.0, height=20.0),
  )
  let root = tree.new_with_children(
    {
      ..@Layout.LayoutStyle::default()
      .with_display(@Layout.Grid)
      .with_align_content(@Layout.AlignContent::SpaceBetween)
      .with_align_items(@Layout.FlexStart)
      .with_size(width=100.0, height=20.0)
      .with_grid_template_columns([
        @Layout.Dimension::length(20.0),
        @Layout.Dimension::length(20.0),
      ])
      .with_grid_template_rows([@Layout.Dimension::length(20.0)]),
      justify_content: @Layout.AlignContent::SpaceBetween,
    },
    [a, b],
  )
  ignore(
    @Layout.compute_grid_layout(
      tree,
      root,
      @Layout.LayoutInput::perform_layout(
        @Layout.SizeSpace::definite(width=800.0, height=600.0),
      ),
    ),
  )
  let la = tree.unrounded_layout(a)
  let lb = tree.unrounded_layout(b)
  assert_eq(la.x, 0.0)
  assert_eq(lb.x, 80.0) // free 60 between the two 20px tracks
  assert_eq(la.y, 0.0)
  assert_eq(lb.y, 0.0)
}

///|
test "compute_grid align_content Stretch grows Auto tracks only (CSS Grid §11.8)" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf(@Layout.LayoutStyle::default())
  let b = tree.new_leaf(@Layout.LayoutStyle::default())
  let root = tree.new_with_children(
    {
      ..@Layout.LayoutStyle::default()
      .with_display(@Layout.Grid)
      .with_align_content(@Layout.AlignContent::Stretch)
      .with_size(width=100.0, height=40.0)
      .with_grid_template_columns([
        @Layout.Dimension::auto(),
        @Layout.Dimension::auto(),
      ])
      .with_grid_template_rows([@Layout.Dimension::auto()]),
      justify_content: @Layout.AlignContent::Stretch,
    },
    [a, b],
  )
  ignore(
    @Layout.compute_grid_layout(
      tree,
      root,
      @Layout.LayoutInput::perform_layout(
        @Layout.SizeSpace::definite(width=800.0, height=600.0),
      ),
    ),
  )
  let la = tree.unrounded_layout(a)
  let lb = tree.unrounded_layout(b)
  // Two auto cols share 100px → 50px each; one auto row stretches to 40px
  assert_eq(la.x, 0.0)
  assert_eq(la.width, 50.0)
  assert_eq(la.height, 40.0)
  assert_eq(lb.x, 50.0)
  assert_eq(lb.width, 50.0)
  assert_eq(lb.height, 40.0)
}

///|
test "compute_grid justify_content SpaceEvenly with gap" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf(
    @Layout.LayoutStyle::default().with_size(width=10.0, height=10.0),
  )
  let b = tree.new_leaf(
    @Layout.LayoutStyle::default().with_size(width=10.0, height=10.0),
  )
  let root = tree.new_with_children(
    {
      ..@Layout.LayoutStyle::default()
      .with_display(@Layout.Grid)
      .with_align_content(@Layout.AlignContent::SpaceEvenly)
      .with_align_items(@Layout.FlexStart)
      .with_size(width=100.0, height=10.0)
      .with_grid_template_columns([
        @Layout.Dimension::length(10.0),
        @Layout.Dimension::length(10.0),
      ])
      .with_grid_template_rows([@Layout.Dimension::length(10.0)]),
      justify_content: @Layout.AlignContent::SpaceEvenly,
      gap: 10.0,
    },
    [a, b],
  )
  ignore(
    @Layout.compute_grid_layout(
      tree,
      root,
      @Layout.LayoutInput::perform_layout(
        @Layout.SizeSpace::definite(width=800.0, height=600.0),
      ),
    ),
  )
  let la = tree.unrounded_layout(a)
  let lb = tree.unrounded_layout(b)
  // used = 10+10+gap10 = 30; free = 70; SpaceEvenly first = 70/3
  // second spacing = gap + 70/3 → x = 70/3 + 10 + 10 + 70/3
  let slot = 70.0 / 3.0
  assert_eq(la.x, slot)
  assert_eq(lb.x, slot + 10.0 + 10.0 + slot)
}

///|
test "grid_minmax Length+Length maximizes to growth limit before fr (§11.6)" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf(@Layout.LayoutStyle::default())
  let b = tree.new_leaf(@Layout.LayoutStyle::default())
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Grid)
    .with_size(width=200.0, height=40.0)
    .with_grid_tracks_columns([
      @Layout.GridTrackSize::minmax(
        @Layout.Dimension::length(80.0),
        @Layout.Dimension::length(150.0),
      ),
      @Layout.GridTrackSize::fr(1.0),
    ])
    .with_grid_tracks_rows([@Layout.GridTrackSize::length(40.0)]),
    [a, b],
  )
  ignore(
    @Layout.compute_grid_layout(
      tree,
      root,
      @Layout.LayoutInput::perform_layout(
        @Layout.SizeSpace::definite(width=800.0, height=600.0),
      ),
    ),
  )
  let la = tree.unrounded_layout(a)
  let lb = tree.unrounded_layout(b)
  // CSS Grid §11.6 maximizes minmax(80,150) to 150px; §11.7 gives remaining 50px to 1fr
  assert_eq(la.x, 0.0)
  assert_eq(la.width, 150.0)
  assert_eq(lb.x, 150.0)
  assert_eq(lb.width, 50.0)
}

///|
test "grid_minmax Length+Length ceil clamps Stretch growth" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf(@Layout.LayoutStyle::default())
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Grid)
    .with_size(width=200.0, height=40.0)
    .with_align_content(@Layout.Stretch)
    .with_grid_tracks_columns([
      @Layout.GridTrackSize::minmax(
        @Layout.Dimension::length(50.0),
        @Layout.Dimension::length(100.0),
      ),
    ])
    .with_grid_tracks_rows([@Layout.GridTrackSize::length(40.0)]),
    [a],
  )
  ignore(
    @Layout.compute_grid_layout(
      tree,
      root,
      @Layout.LayoutInput::perform_layout(
        @Layout.SizeSpace::definite(width=800.0, height=600.0),
      ),
    ),
  )
  let la = tree.unrounded_layout(a)
  // Stretch would grow 50 → 200; ceil clamps to max 100
  assert_eq(la.width, 100.0)
}

///|
test "grid_minmax max floored by min when max < min" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf(@Layout.LayoutStyle::default())
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Grid)
    .with_size(width=200.0, height=40.0)
    .with_align_content(@Layout.FlexStart)
    .with_grid_tracks_columns([
      @Layout.GridTrackSize::minmax(
        @Layout.Dimension::length(80.0),
        @Layout.Dimension::length(40.0),
      ),
    ])
    .with_grid_tracks_rows([@Layout.GridTrackSize::length(40.0)]),
    [a],
  )
  ignore(
    @Layout.compute_grid_layout(
      tree,
      root,
      @Layout.LayoutInput::perform_layout(
        @Layout.SizeSpace::definite(width=800.0, height=600.0),
      ),
    ),
  )
  let la = tree.unrounded_layout(a)
  // CSS: max floored by min → minmax(80, 80); FlexStart keeps base 80
  assert_eq(la.width, 80.0)
}

///|
test "grid_minmax Length+Fr floors then shares free space" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf(@Layout.LayoutStyle::default())
  let b = tree.new_leaf(@Layout.LayoutStyle::default())
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Grid)
    .with_size(width=200.0, height=40.0)
    .with_grid_tracks_columns([
      @Layout.GridTrackSize::minmax(
        @Layout.Dimension::length(40.0),
        @Layout.Dimension::fr(1.0),
      ),
      @Layout.GridTrackSize::length(60.0),
    ])
    .with_grid_tracks_rows([@Layout.GridTrackSize::length(40.0)]),
    [a, b],
  )
  ignore(
    @Layout.compute_grid_layout(
      tree,
      root,
      @Layout.LayoutInput::perform_layout(
        @Layout.SizeSpace::definite(width=800.0, height=600.0),
      ),
    ),
  )
  let la = tree.unrounded_layout(a)
  let lb = tree.unrounded_layout(b)
  // fixed 60 + minmax floor 40 = 100; free 100 → fr grows minmax to 140
  assert_eq(la.width, 140.0)
  assert_eq(lb.x, 140.0)
  assert_eq(lb.width, 60.0)
}

///|
test "grid_minmax Length+Percent resolves max against content box" {
  let tree = @Layout.LayoutTree::new()
  let a = tree.new_leaf(@Layout.LayoutStyle::default())
  let root = tree.new_with_children(
    @Layout.LayoutStyle::default()
    .with_display(@Layout.Grid)
    .with_size(width=200.0, height=40.0)
    .with_align_content(@Layout.Stretch)
    .with_grid_tracks_columns([
      @Layout.GridTrackSize::minmax(
        @Layout.Dimension::length(50.0),
        @Layout.Dimension::percent(0.4),
      ),
    ])
    .with_grid_tracks_rows([@Layout.GridTrackSize::length(40.0)]),
    [a],
  )
  ignore(
    @Layout.compute_grid_layout(
      tree,
      root,
      @Layout.LayoutInput::perform_layout(
        @Layout.SizeSpace::definite(width=800.0, height=600.0),
      ),
    ),
  )
  let la = tree.unrounded_layout(a)
  // max = 40% of 200 = 80; Stretch clamps to 80
  assert_eq(la.width, 80.0)
}

///|
test "grid_clamp_track_sizes enforces minmax floor and ceil" {
  let tracks = [
    @Layout.GridTrackSize::minmax(
      @Layout.Dimension::length(30.0),
      @Layout.Dimension::length(70.0),
    ),
  ]
  let clamped_lo = @Layout.grid_clamp_track_sizes(tracks, [10.0], Some(200.0))
  assert_eq(clamped_lo[0], 30.0)
  let clamped_hi = @Layout.grid_clamp_track_sizes(tracks, [90.0], Some(200.0))
  assert_eq(clamped_hi[0], 70.0)
}
