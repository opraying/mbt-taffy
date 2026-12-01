/// - **Overlay**: c-procedural — Block formatting context helpers: `CollapsibleMarginSet` and multi-float `FloatBands` placement / clearance / BFC-slot search.

///|
/// Taffy `CollapsibleMarginSet` (`tree/layout.rs`): largest positive + most
/// negative adjoining margins; `resolve()` = `positive + negative`.
priv struct CollapsibleMarginSet {
  positive : Double
  negative : Double
}

///|
fn CollapsibleMarginSet::zero() -> CollapsibleMarginSet {
  { positive: 0.0, negative: 0.0, }
}

///|
fn CollapsibleMarginSet::from_parts(
  positive : Double,
  negative : Double,
) -> CollapsibleMarginSet {
  { positive, negative, }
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
fn CollapsibleMarginSet::collapse_with_set(
  self : CollapsibleMarginSet,
  other : CollapsibleMarginSet,
) -> CollapsibleMarginSet {
  let p = if other.positive > self.positive {
    other.positive
  } else {
    self.positive
  }
  let n = if other.negative < self.negative {
    other.negative
  } else {
    self.negative
  }
  { positive: p, negative: n, }
}

///|
fn CollapsibleMarginSet::resolve(self : CollapsibleMarginSet) -> Double {
  self.positive + self.negative
}

///|
/// One placed float rectangle (margin box) inside a BFC.
priv struct PlacedFloat {
  side : CssFloat
  top : Double
  bottom : Double
  left : Double
  right : Double
}

///|
/// Multi-float occupancy context for a Block Formatting Context (CSS2 §9.5.1).
priv struct FloatBands {
  content_left : Double
  content_right : Double
  floats : Array[PlacedFloat]
  mut ceiling : Double?
}

///|
fn FloatBands::new(content_left : Double, content_width : Double) -> FloatBands {
  {
    content_left,
    content_right: content_left + content_width,
    floats: [],
    ceiling: None,
  }
}

///|
fn FloatBands::has_floats(self : FloatBands) -> Bool {
  !self.floats.is_empty()
}

///|
/// Float-avoid edges `(left_edge, right_edge)` active over vertical range `[y0, y1)`.
/// When `y1 <= y0`, checks floats active at point `y0` (`top <= y0 < bottom`).
fn FloatBands::avoid_edges_range(
  self : FloatBands,
  y0 : Double,
  y1 : Double,
) -> (Double?, Double?) {
  let mut left_e : Double? = None
  let mut right_e : Double? = None
  for f in self.floats {
    let overlaps = if y1 > y0 {
      f.top < y1 && f.bottom > y0
    } else {
      f.top <= y0 && f.bottom > y0
    }
    if !overlaps {
      continue
    }
    match f.side {
      FloatLeft =>
        left_e = match left_e {
          Some(cur) => Some(if f.right > cur { f.right } else { cur })
          None => Some(f.right)
        }
      FloatRight =>
        right_e = match right_e {
          Some(cur) => Some(if f.left < cur { f.left } else { cur })
          None => Some(f.left)
        }
      FloatNone => ()
    }
  }
  (left_e, right_e)
}

///|
/// Float-avoid edges active at point `y`.
fn FloatBands::avoid_edges_at(
  self : FloatBands,
  y : Double,
) -> (Double?, Double?) {
  self.avoid_edges_range(y, y)
}

///|
/// Lowest bottom of all prior floats relevant to `clear`, clamped >= `min_y` and `ceiling`.
fn FloatBands::cleared_y(
  self : FloatBands,
  clear : Clear,
  min_y : Double,
  respect_ceiling~ : Bool = true,
) -> Double {
  let mut y = min_y
  if respect_ceiling {
    match self.ceiling {
      Some(c) => if c > y { y = c }
      None => ()
    }
  }
  match clear {
    ClearNone => y
    ClearLeft => {
      for f in self.floats {
        if f.side == FloatLeft && f.bottom > y {
          y = f.bottom
        }
      }
      y
    }
    ClearRight => {
      for f in self.floats {
        if f.side == FloatRight && f.bottom > y {
          y = f.bottom
        }
      }
      y
    }
    ClearBoth => {
      for f in self.floats {
        if f.bottom > y {
          y = f.bottom
        }
      }
      y
    }
  }
}

///|
/// Lowest bottom across all placed floats (for BFC auto-height enclosure).
fn FloatBands::max_bottom(self : FloatBands) -> Double {
  let mut m = 0.0
  for f in self.floats {
    if f.bottom > m {
      m = f.bottom
    }
  }
  m
}

///|
/// Place a floated box (CSS2 §9.5.1 rules 1–9).
/// `margin_box_w` / `margin_box_h` include the float's margins.
/// Returns `(margin_box_left, margin_box_top)` in container coordinates.
fn FloatBands::place_float(
  self : FloatBands,
  direction : CssFloat,
  clear : Clear,
  margin_box_w : Double,
  margin_box_h : Double,
  min_y : Double,
) -> (Double, Double) {
  let eps = 0.001
  let mut y = self.cleared_y(clear, min_y, respect_ceiling=true)
  let eff_h = if margin_box_h > 0.0 { margin_box_h } else { 0.0 }
  for ;; {
    let (le, re) = self.avoid_edges_range(y, y + eff_h)
    let has_left = le is Some(_)
    let has_right = re is Some(_)
    let left_bound = match le {
      Some(e) => if e > self.content_left { e } else { self.content_left }
      None => self.content_left
    }
    let right_bound = match re {
      Some(e) => if e < self.content_right { e } else { self.content_right }
      None => self.content_right
    }
    let fits = match direction {
      FloatLeft => {
        let fits_opp = !has_right ||
          left_bound + margin_box_w <= right_bound + eps
        let fits_cb = !has_left ||
          left_bound + margin_box_w <= self.content_right + eps
        fits_opp && fits_cb
      }
      FloatRight => {
        let fits_opp = !has_left ||
          right_bound - margin_box_w >= left_bound - eps
        let fits_cb = !has_right ||
          right_bound - margin_box_w >= self.content_left - eps
        fits_opp && fits_cb
      }
      FloatNone => true
    }
    if fits {
      let mx = match direction {
        FloatLeft => left_bound
        FloatRight => right_bound - margin_box_w
        FloatNone => self.content_left
      }
      let bottom = y + eff_h
      self.floats.push({
        side: direction,
        top: y,
        bottom,
        left: mx,
        right: mx + margin_box_w,
      })
      self.ceiling = Some(
        match self.ceiling {
          Some(c) => if y > c { y } else { c }
          None => y
        },
      )
      return (mx, y)
    }
    // Find the smallest float bottom strictly > y among overlapping floats.
    let mut next_y : Double? = None
    for f in self.floats {
      let overlaps = if eff_h > 0.0 {
        f.top < y + eff_h && f.bottom > y
      } else {
        f.top <= y && f.bottom > y
      }
      if overlaps && f.bottom > y {
        next_y = match next_y {
          Some(ny) => Some(if f.bottom < ny { f.bottom } else { ny })
          None => Some(f.bottom)
        }
      }
    }
    match next_y {
      Some(ny) => y = ny
      None => {
        let mx = match direction {
          FloatLeft => self.content_left
          FloatRight => self.content_right - margin_box_w
          FloatNone => self.content_left
        }
        self.floats.push({
          side: direction,
          top: y,
          bottom: y + eff_h,
          left: mx,
          right: mx + margin_box_w,
        })
        self.ceiling = Some(
          match self.ceiling {
            Some(c) => if y > c { y } else { c }
            None => y
          },
        )
        return (mx, y)
      }
    }
  }
}

///|
/// Find the highest slot `(slot_left, slot_width, slot_y)` at `>= min_y` where a
/// BFC-establishing block child of border-box width `need_w` fits without overlapping floats.
fn FloatBands::find_bfc_slot(
  self : FloatBands,
  min_y : Double,
  need_w : Double,
  ml : Double,
  mr : Double,
) -> (Double, Double, Double) {
  let eps = 0.001
  let mut y = min_y
  for ;; {
    let (le, re) = self.avoid_edges_at(y)
    if le is None && re is None {
      return (
        self.content_left + ml,
        self.content_right - self.content_left - ml - mr,
        y,
      )
    }
    let left_bound = match le {
      Some(e) => {
        let cb_l = self.content_left + ml
        if e > cb_l {
          e
        } else {
          cb_l
        }
      }
      None => self.content_left + ml
    }
    let right_bound = match re {
      Some(e) => {
        let cb_r = self.content_right - mr
        if e < cb_r {
          e
        } else {
          cb_r
        }
      }
      None => self.content_right - mr
    }
    let avail = right_bound - left_bound
    if avail + eps >= need_w {
      return (left_bound, if avail > 0.0 { avail } else { 0.0 }, y)
    }
    let mut next_y : Double? = None
    for f in self.floats {
      if f.top <= y && f.bottom > y {
        next_y = match next_y {
          Some(ny) => Some(if f.bottom < ny { f.bottom } else { ny })
          None => Some(f.bottom)
        }
      }
    }
    match next_y {
      Some(ny) => y = ny
      None =>
        return (
          self.content_left + ml,
          self.content_right - self.content_left - ml - mr,
          y,
        )
    }
  }
}

///|
/// Resolve outer width/height candidates from style + known + padding/border floor,
/// respecting `BoxSizing::ContentBox`, `scrollbar_width`, and `aspect_ratio`.
fn block_known_axes(
  style : LayoutStyle,
  inputs : LayoutInput,
) -> (Double?, Double?, Double, Double) {
  let parent_w = match inputs.parent_width {
    Some(_) => inputs.parent_width
    None => flex_available_definite(inputs.available.width)
  }
  let parent_h = match inputs.parent_height {
    Some(_) => inputs.parent_height
    None => flex_available_definite(inputs.available.height)
  }
  let (styled_w0, styled_h0) = if inputs.sizing_mode == InherentSize {
    flex_styled_known_size(style, parent_w, parent_h)
  } else {
    (None, None)
  }
  let (stub_w, stub_h) = if inputs.sizing_mode == InherentSize {
    style_content_size_stub(
      style,
      inputs.available.width,
      inputs.available.height,
    )
  } else {
    (None, None)
  }
  let styled_w = match styled_w0 {
    Some(v) => Some(v)
    None => stub_w
  }
  let styled_h = match styled_h0 {
    Some(v) => Some(v)
    None => stub_h
  }
  let (pb_w, pb_h) = resolve_padding_border_axes(
    style,
    parent_w,
    active_calc_resolver.val,
  )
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
  let (known_w2, known_h2) = size_apply_aspect_ratio(
    known_w,
    known_h,
    style.aspect_ratio,
  )
  (known_w2, known_h2, pb_w, pb_h)
}

///|
/// Resolve a block child's known axes: Length + Percent + `BoxSizing::ContentBox`
/// + sizing keywords (`MinContent`/`MaxContent`/`FitContent`/`Stretch`) +
/// `aspect_ratio` + `min`/`max` clamp.
fn block_child_known_axes(
  tree : LayoutTree,
  child : NodeId,
  child_style : LayoutStyle,
  content_w : Double,
  content_h : Double?,
  is_float : Bool,
  ml_for_stretch : Double,
  mr_for_stretch : Double,
  same_bfc : Bool,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> (Double?, Double?, Bool) {
  let (pb_w, pb_h) = resolve_padding_border_axes(
    child_style,
    Some(content_w),
    tree.calc_resolver,
  )
  let (adj_w, adj_h) = resolve_box_sizing_adjustment(
    child_style,
    Some(content_w),
    tree.calc_resolver,
  )
  let stretch_w = {
    let s = content_w - ml_for_stretch - mr_for_stretch
    if s > 0.0 {
      s
    } else {
      0.0
    }
  }
  let resolved_w0 = flex_resolve_dimension(child_style.width, Some(content_w))
  let resolved_h0 = flex_resolve_dimension(child_style.height, content_h)
  let resolved_w = match resolved_w0 {
    Some(v) => Some(v + adj_w)
    None => None
  }
  let resolved_h = match resolved_h0 {
    Some(v) => Some(v + adj_h)
    None => None
  }
  let kw_w = if resolved_w is None && child_style.width.is_sizing_keyword() {
    match
      resolve_sizing_keyword(
        child_style.width,
        Some(stretch_w),
        Some(content_w),
      ) {
      None => None
      Some(Exact(v)) => Some(v)
      Some(Measure(space)) => {
        let out = tree.compute_child_layout(
          child,
          {
            ..LayoutInput::compute_size_axis(
              { width: space, height: MaxContent, },
              Horizontal,
              parent_width=Some(content_w),
              parent_height=content_h,
            ),
            collapsible_top: same_bfc,
            collapsible_bottom: same_bfc,
          },
          measure,
        )
        Some(out.width)
      }
    }
  } else {
    None
  }
  let kw_h = if resolved_h is None && child_style.height == Stretch {
    match content_h {
      Some(ch) => {
        let mt = if child_style.margin_auto.top {
          0.0
        } else {
          child_style.margin.top
        }
        let mb = if child_style.margin_auto.bottom {
          0.0
        } else {
          child_style.margin.bottom
        }
        let v = ch - mt - mb
        Some(if v > 0.0 { v } else { 0.0 })
      }
      None => None
    }
  } else {
    None
  }
  let width_from_style = resolved_w is Some(_) || kw_w is Some(_)
  let w0 = match resolved_w {
    Some(v) => Some(v)
    None =>
      match kw_w {
        Some(v) => Some(v)
        None =>
          match child_style.width {
            Auto | Fr(_) | Percent(_) | Stretch | Calc(_) =>
              if is_float {
                None
              } else {
                Some(stretch_w)
              }
            Length(_)
            | MinContent
            | MaxContent
            | FitContent(_)
            | FitContentPercent(_)
            | FitContentKeyword => None
          }
      }
  }
  let h0 = match resolved_h {
    Some(v) => Some(v)
    None => kw_h
  }
  let (w1, h1) = size_apply_aspect_ratio(w0, h0, child_style.aspect_ratio)
  let min_w = match
    flex_resolve_dimension(child_style.min_width, Some(content_w)) {
    Some(v) => Some(if v + adj_w > pb_w { v + adj_w } else { pb_w })
    None => Some(pb_w)
  }
  let max_w = match
    flex_resolve_dimension(child_style.max_width, Some(content_w)) {
    Some(v) => Some(v + adj_w)
    None => None
  }
  let min_h = match flex_resolve_dimension(child_style.min_height, content_h) {
    Some(v) => Some(if v + adj_h > pb_h { v + adj_h } else { pb_h })
    None => Some(pb_h)
  }
  let max_h = match flex_resolve_dimension(child_style.max_height, content_h) {
    Some(v) => Some(v + adj_h)
    None => None
  }
  let w2 = flex_clamp_size(w1, min_w, max_w)
  let h2 = flex_clamp_size(h1, min_h, max_h)
  (w2, h2, width_from_style)
}

///|
/// Determine intrinsic content-based width of a block container when `known_w` is None
/// and available width is `MinContent` / `MaxContent` (Taffy `determine_content_based_container_width`).
fn block_content_based_width(
  tree : LayoutTree,
  node : NodeId,
  available_width : AvailableSpace,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Double {
  let mut max_w = 0.0
  let n = tree.child_count(node)
  let mut i : Int32 = 0
  while i < n {
    let child = tree.get_child_id(node, i)
    let cs = tree.require(child).style
    if cs.display == DisplayNone || cs.position.is_out_of_flow() {
      i = i + 1
      continue
    }
    let (pb_w, _) = style_padding_border_axes(cs)
    let (adj_w, _) = style_box_sizing_adjustment(cs)
    let mx = (if cs.margin_auto.left { 0.0 } else { cs.margin.left }) +
      (if cs.margin_auto.right { 0.0 } else { cs.margin.right })
    let w_child = match flex_resolve_dimension(cs.width, None) {
      Some(v) => v + adj_w
      None => {
        let child_aw = match resolve_sizing_keyword(cs.width, None, None) {
          Some(Measure(sp)) => sp
          Some(Exact(v)) => Definite(v)
          None =>
            match available_width {
              Definite(av) =>
                Definite(if av - mx > 0.0 { av - mx } else { 0.0 })
              other => other
            }
        }
        let same_bfc = !block_establishes_new_bfc(cs)
        let out = tree.compute_child_layout(
          child,
          {
            ..LayoutInput::compute_size_axis(
              { width: child_aw, height: MaxContent, },
              Horizontal,
            ),
            collapsible_top: same_bfc,
            collapsible_bottom: same_bfc,
          },
          measure,
        )
        out.width
      }
    }
    let clamped = match
      flex_clamp_size(
        Some(if w_child > pb_w { w_child } else { pb_w }),
        match flex_resolve_dimension(cs.min_width, None) {
          Some(v) => Some(v + adj_w)
          None => None
        },
        match flex_resolve_dimension(cs.max_width, None) {
          Some(v) => Some(v + adj_w)
          None => None
        },
      ) {
      Some(v) => v
      None => w_child
    }
    let total = clamped + mx
    if total > max_w {
      max_w = total
    }
    i = i + 1
  }
  max_w
}
