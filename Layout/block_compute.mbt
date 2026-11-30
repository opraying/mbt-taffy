/// - **Overlay**: c-procedural — CSS Block formatting context layout engine (margin collapse, floats/clear, baseline, `compute_block_layout`).

///|
/// Block layout port of taffy 0.15 `compute/block.rs` into `LayoutTree`.
/// Source mirror: `taffy 0.15 src/compute/block.rs`.
///
/// Slice 1: ComputeSize short-circuit + empty container.
/// Slice 2: simplified `compute_inner` — in-flow vertical stack, stretch
/// width, point margins/padding.
/// Slice 3: margin-collapse lite (`CollapsibleMarginSet`) between in-flow
/// siblings + `block_establishes_new_bfc` root flag.
/// Slice 4: floats lite — Left/Right placement + clear bottoms.
/// Slice 5: absolute/fixed skipped in-flow; emit OofCandidate (static pos); full place later.

///|
/// Resolve outer width/height candidates from style + known + padding floor.
fn block_known_axes(
  style : LayoutStyle,
  inputs : LayoutInput,
) -> (Double?, Double?, Double, Double) {
  let parent_w = flex_available_definite(inputs.available.width)
  let parent_h = flex_available_definite(inputs.available.height)
  let (styled_w0, styled_h0) = flex_styled_known_size(style, parent_w, parent_h)
  // Min/max-content stub fills Auto axes from replaced intrinsic.
  let (stub_w, stub_h) = style_content_size_stub(
    style,
    inputs.available.width,
    inputs.available.height,
  )
  let styled_w = match styled_w0 {
    Some(v) => Some(v)
    None => stub_w
  }
  let styled_h = match styled_h0 {
    Some(v) => Some(v)
    None => stub_h
  }
  let (pb_w, pb_h) = flex_edges_sum_axes(style.padding)
  let known_w = match inputs.known_width {
    Some(v) => Some(if v < pb_w { pb_w } else { v })
    None =>
      match styled_w {
        Some(v) => Some(if v < pb_w { pb_w } else { v })
        None => None
      }
  }
  let known_h = match inputs.known_height {
    Some(v) => Some(if v < pb_h { pb_h } else { v })
    None =>
      match styled_h {
        Some(v) => Some(if v < pb_h { pb_h } else { v })
        None => None
      }
  }
  // If only one axis known after style/stub, aspect fills the other.
  let (known_w2, known_h2) = size_apply_aspect_ratio(
    known_w,
    known_h,
    style.aspect_ratio,
  )
  (known_w2, known_h2, pb_w, pb_h)
}

///|
/// Child known axes: Length + Percent vs CB content box; Auto width stretches
/// (floats shrink-to-fit lite); then aspect-ratio; then min/max clamp.
fn block_child_known_axes(
  child_style : LayoutStyle,
  content_w : Double,
  content_h : Double?,
  is_float : Bool,
  ml_for_stretch : Double,
  mr_for_stretch : Double,
) -> (Double?, Double?, Bool) {
  let resolved_w = flex_resolve_dimension(child_style.width, Some(content_w))
  let resolved_h = flex_resolve_dimension(child_style.height, content_h)
  let width_from_style = match resolved_w {
    Some(_) => true
    None => false
  }
  let w0 = match resolved_w {
    Some(v) => Some(v)
    None =>
      match child_style.width {
        Auto | Fr(_) | Percent(_) =>
          if is_float {
            Some(content_w)
          } else {
            let stretch = content_w - ml_for_stretch - mr_for_stretch
            Some(if stretch > 0.0 { stretch } else { 0.0 })
          }
        Length(_) => None
      }
  }
  let h0 = resolved_h
  let (w1, h1) = size_apply_aspect_ratio(w0, h0, child_style.aspect_ratio)
  let w2 = flex_clamp_size(
    w1,
    flex_resolve_dimension(child_style.min_width, Some(content_w)),
    flex_resolve_dimension(child_style.max_width, Some(content_w)),
  )
  let h2 = flex_clamp_size(
    h1,
    flex_resolve_dimension(child_style.min_height, content_h),
    flex_resolve_dimension(child_style.max_height, content_h),
  )
  (w2, h2, width_from_style)
}

///|
/// Fallback outer axis when unknown: parent available, else padding floor.
fn block_axis_or_parent(
  known : Double?,
  parent : Double?,
  floor : Double,
) -> Double {
  match known {
    Some(v) => v
    None =>
      match parent {
        Some(v) => v
        None => floor
      }
  }
}

///|
/// taffy `CollapsibleMarginSet` (tree/layout.rs): largest positive + most
/// negative adjoining margins; resolve = positive + negative.
priv struct CollapsibleMarginSet {
  positive : Double
  negative : Double
}

///|
fn CollapsibleMarginSet::zero() -> CollapsibleMarginSet {
  { positive: 0.0, negative: 0.0, }
}

///|
fn CollapsibleMarginSet::from_margin(margin : Double) -> CollapsibleMarginSet {
  if margin >= 0.0 {
    { positive: margin, negative: 0.0, }
  } else {
    { positive: 0.0, negative: margin, }
  }
}

///|
fn CollapsibleMarginSet::collapse_with_margin(
  self : CollapsibleMarginSet,
  margin : Double,
) -> CollapsibleMarginSet {
  if margin >= 0.0 {
    let p = if margin > self.positive { margin } else { self.positive }
    { positive: p, negative: self.negative, }
  } else {
    let n = if margin < self.negative { margin } else { self.negative }
    { positive: self.positive, negative: n, }
  }
}

///|
fn CollapsibleMarginSet::resolve(self : CollapsibleMarginSet) -> Double {
  self.positive + self.negative
}

///|
/// Lite BFC root: every `compute_block_layout` entry is a new BFC (no inherited
/// `BlockFormattingContext` / floats yet). Non-zero block-axis padding also
/// separates own margins from children (CSS2 §8.3.1 / taffy `own_margins_collapse_with_children`).
pub fn block_establishes_new_bfc(style : LayoutStyle) -> Bool {
  ignore(style)
  true
}

///|
/// Whether this container's block-start/end margins could collapse with children.
fn block_own_margins_collapse_with_children(
  style : LayoutStyle,
  establishes_new_bfc : Bool,
) -> (Bool, Bool) {
  let start = if establishes_new_bfc { false } else { style.padding.top == 0.0 }
  let end = if establishes_new_bfc {
    false
  } else {
    style.padding.bottom == 0.0
  }
  (start, end)
}

///|
/// Lite float occupancy (subset of taffy `FloatContext`): track left/right
/// bottoms + ceiling. No segment list.
priv struct FloatBands {
  left_bottom : Double?
  right_bottom : Double?
  /// Right edge of the current left float (content x past it).
  left_edge : Double?
  /// Left edge of the current right float.
  right_edge : Double?
  ceiling : Double?
}

///|
fn FloatBands::new(
  _content_left : Double,
  _content_width : Double,
) -> FloatBands {
  {
    left_bottom: None,
    right_bottom: None,
    left_edge: None,
    right_edge: None,
    ceiling: None,
  }
}

///|
/// Float-avoid edges active at `y` (None when that side's float has ended).
fn FloatBands::avoid_edges_at(
  self : FloatBands,
  y : Double,
) -> (Double?, Double?) {
  let left = match (self.left_bottom, self.left_edge) {
    (Some(b), Some(e)) => if y < b { Some(e) } else { None }
    (_, _) => None
  }
  let right = match (self.right_bottom, self.right_edge) {
    (Some(b), Some(e)) => if y < b { Some(e) } else { None }
    (_, _) => None
  }
  (left, right)
}

///|
fn FloatBands::cleared_y(
  self : FloatBands,
  clear : Clear,
  min_y : Double,
) -> Double {
  let mut y = min_y
  match self.ceiling {
    Some(c) => if c > y { y = c }
    None => ()
  }
  match clear {
    ClearNone => y
    ClearLeft =>
      match self.left_bottom {
        Some(b) => if b > y { b } else { y }
        None => y
      }
    ClearRight =>
      match self.right_bottom {
        Some(b) => if b > y { b } else { y }
        None => y
      }
    ClearBoth => {
      let lb = match self.left_bottom {
        Some(b) => b
        None => y
      }
      let rb = match self.right_bottom {
        Some(b) => b
        None => y
      }
      let side = if lb > rb { lb } else { rb }
      if side > y {
        side
      } else {
        y
      }
    }
  }
}

///|
/// Place a floated box; returns updated bands + border-box y (x from caller).
fn FloatBands::place(
  self : FloatBands,
  direction : CssFloat,
  margin_box_h : Double,
  margin_top : Double,
  min_y : Double,
  border_x : Double,
  border_w : Double,
) -> (FloatBands, Double) {
  let y0 = self.cleared_y(ClearNone, min_y)
  let border_y = y0 + margin_top
  let bottom = border_y + margin_box_h
  let ceiling = Some(
    match self.ceiling {
      Some(c) => if border_y > c { border_y } else { c }
      None => border_y
    },
  )
  match direction {
    FloatLeft => {
      let left_bottom = Some(
        match self.left_bottom {
          Some(b) => if bottom > b { bottom } else { b }
          None => bottom
        },
      )
      let left_edge = Some(border_x + border_w)
      ({ ..self, left_bottom, left_edge, ceiling, }, border_y)
    }
    FloatRight => {
      let right_bottom = Some(
        match self.right_bottom {
          Some(b) => if bottom > b { bottom } else { b }
          None => bottom
        },
      )
      let right_edge = Some(border_x)
      ({ ..self, right_bottom, right_edge, ceiling, }, border_y)
    }
    FloatNone => (self, border_y)
  }
}

///|
/// Simplified `compute_inner`: stack in-flow children top-to-bottom.
fn block_compute_inner(
  tree : LayoutTree,
  node : NodeId,
  inputs : LayoutInput,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
  known_w : Double?,
  known_h : Double?,
  pb_w : Double,
  pb_h : Double,
) -> LayoutOutput {
  let style = tree.require(node).style
  let establishes_new_bfc = block_establishes_new_bfc(style)
  let (collapse_start, collapse_end) = block_own_margins_collapse_with_children(
    style, establishes_new_bfc,
  )
  let parent_w = flex_available_definite(inputs.available.width)
  let outer_w = block_axis_or_parent(known_w, parent_w, pb_w)
  let content_w = outer_w - pb_w
  let content_w = if content_w > 0.0 { content_w } else { 0.0 }
  let pad = style.padding
  let mut y = if collapse_start { 0.0 } else { pad.top }
  let mut active = CollapsibleMarginSet::zero()
  let mut collapsing_with_first = true
  let mut bands = FloatBands::new(pad.left, content_w)
  let mut float_extent_bottom = 0.0
  let oof_acc : Array[OofCandidate] = []
  let mut i : Int32 = 0
  let n = tree.child_count(node)
  while i < n {
    let child = tree.get_child_id(node, i)
    let child_style = tree.require(child).style
    let margin = child_style.margin
    if child_style.position.is_out_of_flow() {
      let (al, ar) = bands.avoid_edges_at(y)
      oof_acc.push({
        node: child,
        position: child_style.position,
        static_x: pad.left + margin.left,
        static_y: y,
        avoid_left: al,
        avoid_right: ar,
      })
      i = i + 1
      continue
    }
    let is_float = match child_style.css_float {
      FloatNone => false
      FloatLeft | FloatRight => true
    }
    // Clear applies to both floats and in-flow (CSS2 §9.5.2 lite).
    let clear_y = bands.cleared_y(child_style.clear, y)
    if clear_y > y {
      // Clearance separates from the collapsing strut.
      y = clear_y
      active = CollapsibleMarginSet::zero()
      collapsing_with_first = false
    }
    let after_top = active.collapse_with_margin(margin.top)
    let y_margin_offset = if collapsing_with_first && collapse_start {
      0.0
    } else {
      after_top.resolve()
    }
    let min_y = y + y_margin_offset
    let ma = child_style.margin_auto
    // Auto margins resolve to 0 when width is auto (CSS2 §10.3.3).
    let ml_for_stretch = if ma.left { 0.0 } else { margin.left }
    let mr_for_stretch = if ma.right { 0.0 } else { margin.right }
    let content_h_basis = match known_h {
      Some(h) => {
        let inner = h - pad.top - pad.bottom
        Some(if inner > 0.0 { inner } else { 0.0 })
      }
      None => None
    }
    let (child_known_w, child_known_h, width_from_style) = block_child_known_axes(
      child_style, content_w, content_h_basis, is_float, ml_for_stretch, mr_for_stretch,
    )
    let child_avail = match known_h {
      Some(h) => {
        let left = h - min_y - pad.bottom
        SizeSpace::definite(
          width=content_w,
          height=if left > 0.0 { left } else { 0.0 },
        )
      }
      None => { width: Definite(content_w), height: MaxContent, }
    }
    let child_in = LayoutInput::perform_layout_known(
      child_avail, child_known_w, child_known_h,
    )
    let child_out = if inputs.run_mode == ComputeSize {
      let size_in = {
        run_mode: ComputeSize,
        available: child_avail,
        known_width: child_known_w,
        known_height: child_known_h,
      }
      tree.compute_child_layout(child, size_in, measure)
    } else {
      tree.compute_child_layout(child, child_in, measure)
    }
    let placed_w = match child_known_w {
      Some(v) => v
      None => child_out.width
    }
    let placed_h = match child_known_h {
      Some(v) => v
      None => child_out.height
    }
    if is_float {
      let dir = child_style.css_float
      let border_x = match dir {
        FloatLeft => pad.left + margin.left
        FloatRight => pad.left + content_w - placed_w - margin.right
        FloatNone => pad.left + margin.left
      }
      // Place with bands (updates bottoms); use min_y as float top before margin.
      let (bands2, border_y) = bands.place(
        dir, placed_h, 0.0, min_y, border_x, placed_w,
      )
      bands = bands2
      let fy = border_y
      let fx = border_x
      if inputs.run_mode == PerformLayout {
        let fclip : ClipRect? = if layout_style_clips(child_style) {
          Some({ x: 0.0, y: 0.0, w: placed_w, h: placed_h, })
        } else {
          None
        }
        tree.set_unrounded_layout(child, {
          order: 0U,
          z_index: child_style.z_index,
          x: fx,
          y: fy,
          width: placed_w,
          height: placed_h,
          clip: fclip,
        })
      }
      let fb = fy + placed_h + margin.bottom
      if fb > float_extent_bottom {
        float_extent_bottom = fb
      }
      // Floats do not advance the in-flow cursor or margin strut (out of flow).
      // Nested Absolute static/avoid are relative to this float child's border box.
      for c in child_out.oof_candidates {
        if c.position is Absolute {
          let al = match c.avoid_left {
            Some(e) => Some(fx + e)
            None => None
          }
          let ar = match c.avoid_right {
            Some(e) => Some(fx + e)
            None => None
          }
          oof_acc.push({
            ..c,
            static_x: fx + c.static_x,
            static_y: fy + c.static_y,
            avoid_left: al,
            avoid_right: ar,
          })
        } else {
          oof_acc.push(c)
        }
      }
    } else {
      let (ml, mr) = if width_from_style {
        resolve_horizontal_auto_margins(
          content_w,
          placed_w,
          margin.left,
          margin.right,
          ma.left,
          ma.right,
        )
      } else {
        // width auto → auto margins already 0
        (ml_for_stretch, mr_for_stretch)
      }
      let child_x0 = inline_start_x(
        content_w,
        pad.left,
        placed_w,
        ml,
        mr,
        style.writing_direction.is_rtl(),
      )
      let child_y0 = min_y
      // Relative inset offset (CSS position:relative); Sticky uses sticky path.
      let (rdx, rdy) = if child_style.position.is_relative() {
        let cb_h = match known_h {
          Some(h) => {
            let inner = h - pad.top - pad.bottom
            Some(if inner > 0.0 { inner } else { 0.0 })
          }
          None => None
        }
        oof_relative_offset(child_style.inset, Some(content_w), cb_h)
      } else {
        (0.0, 0.0)
      }
      let child_x = child_x0 + rdx
      let child_y = child_y0 + rdy
      if inputs.run_mode == PerformLayout {
        let iclip : ClipRect? = if layout_style_clips(child_style) {
          Some({ x: 0.0, y: 0.0, w: placed_w, h: placed_h, })
        } else {
          None
        }
        tree.set_unrounded_layout(child, {
          order: 0U,
          z_index: child_style.z_index,
          x: child_x,
          y: child_y,
          width: placed_w,
          height: placed_h,
          clip: iclip,
        })
      }
      // Bubble unclaimed Fixed/Absolute from nested CBs toward root.
      // Absolute static + float-avoid edges are child-local — shift by place.
      for c in child_out.oof_candidates {
        if c.position is Absolute {
          let al = match c.avoid_left {
            Some(e) => Some(child_x0 + e)
            None => None
          }
          let ar = match c.avoid_right {
            Some(e) => Some(child_x0 + e)
            None => None
          }
          oof_acc.push({
            ..c,
            static_x: child_x0 + c.static_x,
            static_y: child_y0 + c.static_y,
            avoid_left: al,
            avoid_right: ar,
          })
        } else {
          oof_acc.push(c)
        }
      }
      // Flow cursor uses static position; relative inset does not affect siblings.
      if placed_h == 0.0 {
        active = after_top.collapse_with_margin(margin.bottom)
      } else {
        y = child_y0 + placed_h
        active = CollapsibleMarginSet::from_margin(margin.bottom)
        collapsing_with_first = false
      }
    }
    i = i + 1
  }
  let trailing = if collapse_end { 0.0 } else { active.resolve() }
  let inflow_h = y + trailing + pad.bottom
  let with_floats = if float_extent_bottom + pad.bottom > inflow_h {
    float_extent_bottom + pad.bottom
  } else {
    inflow_h
  }
  let intrinsic_h = with_floats
  let parent_h = flex_available_definite(inputs.available.height)
  let outer_h = match known_h {
    Some(v) => v
    None =>
      match flex_resolve_dimension(style.height, parent_h) {
        Some(v) => v
        None => if intrinsic_h > pb_h { intrinsic_h } else { pb_h }
      }
  }
  ignore(establishes_new_bfc)
  let out = LayoutOutput::new(width=outer_w, height=outer_h).with_oof(oof_acc)
  if inputs.run_mode == PerformLayout {
    let node_clip : ClipRect? = if layout_style_clips(style) {
      Some({ x: 0.0, y: 0.0, w: outer_w, h: outer_h, })
    } else {
      None
    }
    tree.set_unrounded_layout(node, {
      order: 0U,
      z_index: style.z_index,
      x: 0.0,
      y: 0.0,
      width: outer_w,
      height: outer_h,
      clip: node_clip,
    })
    // Sticky scroller-walk: refresh ranges vs nearest marked scrollport.
    let mut j : Int32 = 0
    let n2 = tree.child_count(node)
    while j < n2 {
      let child = tree.get_child_id(node, j)
      tree.refresh_sticky_range(child)
      j = j + 1
    }
    // Stacking-context paint order for block + OOF siblings.
    tree.refresh_paint_order(node)
  }
  out
}

///|
/// taffy `compute_block_layout` entry.
pub fn compute_block_layout(
  tree : LayoutTree,
  node : NodeId,
  inputs : LayoutInput,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> LayoutOutput {
  let style = tree.require(node).style
  let (known_w, known_h, pb_w, pb_h) = block_known_axes(style, inputs)
  if inputs.run_mode == ComputeSize {
    match (known_w, known_h) {
      (Some(width), Some(height)) => return LayoutOutput::new(width~, height~)
      _ => ()
    }
  }
  let child_count = tree.child_count(node)
  if child_count == 0 {
    let parent_w = flex_available_definite(inputs.available.width)
    let parent_h = flex_available_definite(inputs.available.height)
    let width = block_axis_or_parent(known_w, parent_w, pb_w)
    let height = block_axis_or_parent(known_h, parent_h, pb_h)
    let out = LayoutOutput::new(width~, height~)
    if inputs.run_mode == PerformLayout {
      let leaf_clip : ClipRect? = if layout_style_clips(style) {
        Some({ x: 0.0, y: 0.0, w: width, h: height, })
      } else {
        None
      }
      tree.set_unrounded_layout(node, {
        order: 0U,
        z_index: style.z_index,
        x: 0.0,
        y: 0.0,
        width,
        height,
        clip: leaf_clip,
      })
    }
    return out
  }
  block_compute_inner(tree, node, inputs, measure, known_w, known_h, pb_w, pb_h)
}
