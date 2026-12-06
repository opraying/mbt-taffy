/// - **Overlay**: c-procedural — Full CSS Position 3 out-of-flow (`Absolute`/`Fixed`) sizing, IMCB, auto-margin centering, static-position alignment, and scrollable overflow merge (`compute_oof_layout_full`).

///|
/// Resolve a box's physical start within `[area_start, area_end]` for `edge`.
fn oof_align_in_line(
  area_start : Double,
  area_end : Double,
  size : Double,
  edge : AxisStaticEdge,
) -> Double {
  match edge {
    Start => area_start
    End => area_end - size
    Center => (area_start + area_end - size) / 2.0
  }
}

///|
/// Convert `AlignItems` self-alignment to a physical edge given `reversed` (RTL inline).
fn oof_alignment_physical_edge(
  align : AlignItems,
  reversed : Bool,
) -> AxisStaticEdge {
  match align.keyword() {
    Center => Center
    End | FlexEnd | SelfEnd => if reversed { Start } else { End }
    Start | FlexStart | SelfStart | Stretch | Normal | Baseline =>
      if reversed {
        End
      } else {
        Start
      }
    _ => if reversed { End } else { Start }
  }
}

///|
/// Compute the inset-modified containing block `(start, end)` in one physical axis
/// (CSS Position 3 §3.1 / Taffy `OofAxis::inset_modified_containing_block`).
fn oof_axis_imcb(
  cb_size : Double,
  inset_start : Double?,
  inset_end : Double?,
  static_pos : AxisStaticPosition,
  reversed : Bool,
) -> (Double, Double) {
  let end_edge : AxisStaticEdge = if reversed { Start } else { End }
  let (s0, e0, weaker) : (Double, Double, AxisStaticEdge) = match
    (inset_start, inset_end) {
    (Some(s), Some(e)) => (s, cb_size - e, end_edge)
    (Some(s), None) => (s, cb_size, End)
    (None, Some(e)) => (0.0, cb_size - e, Start)
    (None, None) => {
      let (sp_s, sp_e) = match static_pos.edge {
        Start => (static_pos.area_start, cb_size)
        End => (0.0, static_pos.area_end)
        Center => {
          let center = (static_pos.area_start + static_pos.area_end) / 2.0
          let d_start = center
          let d_end = cb_size - center
          let abs_s = if d_start < 0.0 { 0.0 - d_start } else { d_start }
          let abs_e = if d_end < 0.0 { 0.0 - d_end } else { d_end }
          if abs_s <= abs_e {
            (0.0, 2.0 * d_start)
          } else {
            (cb_size - 2.0 * d_end, cb_size)
          }
        }
      }
      (sp_s, sp_e, end_edge)
    }
  }
  if e0 < s0 {
    match weaker {
      Start => (e0, e0)
      End | Center => (s0, s0)
    }
  } else {
    (s0, e0)
  }
}

///|
/// Stretch-fit size in one axis: IMCB size minus non-auto margins, floored at 0.
fn oof_axis_stretch_fit(
  imcb_s : Double,
  imcb_e : Double,
  m_s : Double,
  m_e : Double,
  auto_s : Bool,
  auto_e : Bool,
) -> Double {
  let non_auto = (if auto_s { 0.0 } else { m_s }) +
    (if auto_e { 0.0 } else { m_e })
  let v = imcb_e - imcb_s - non_auto
  if v > 0.0 {
    v
  } else {
    0.0
  }
}

///|
/// Whether an `Auto` size in this axis uses stretch-fit rather than fit-content
/// (CSS Position 3 §5.1 / Taffy `OofAxis::is_stretch_sized`).
fn oof_axis_is_stretch_sized(
  inset_start : Double?,
  inset_end : Double?,
  align : AlignItems,
  is_replaced : Bool,
  is_table : Bool,
) -> Bool {
  match (inset_start, inset_end) {
    (Some(_), Some(_)) =>
      match align.keyword() {
        Stretch => true
        Normal => !is_replaced && !is_table
        Start
        | End
        | FlexStart
        | FlexEnd
        | SelfStart
        | SelfEnd
        | Center
        | Baseline => false
        _ => false
      }
    _ => false
  }
}

///|
/// Resolve auto margins in one axis given final border-box `size`
/// (CSS Position 3 §5.3 / Taffy `OofAxis::resolve_margins`).
fn oof_axis_resolve_margins(
  imcb_s : Double,
  imcb_e : Double,
  both_insets : Bool,
  size : Double,
  m_s : Double,
  m_e : Double,
  auto_s : Bool,
  auto_e : Bool,
  is_inline : Bool,
  reversed : Bool,
) -> (Double, Double) {
  if !auto_s && !auto_e {
    return (m_s, m_e)
  }
  if !both_insets {
    return (if auto_s { 0.0 } else { m_s }, if auto_e { 0.0 } else { m_e })
  }
  let free = imcb_e - imcb_s - size
  match (auto_s, auto_e) {
    (false, true) => (m_s, free - m_s)
    (true, false) => (free - m_e, m_e)
    (true, true) =>
      if free < 0.0 && is_inline {
        if reversed {
          (free, 0.0)
        } else {
          (0.0, free)
        }
      } else {
        (free / 2.0, free / 2.0)
      }
    (false, false) => (m_s, m_e)
  }
}

///|
/// Compute physical border-box start coordinate relative to the CB's inset-resolution area
/// (CSS Position 3 §5.4 / Taffy `OofAxis::position`).
fn oof_axis_position(
  imcb_s : Double,
  imcb_e : Double,
  inset_start : Double?,
  inset_end : Double?,
  static_pos : AxisStaticPosition,
  align : AlignItems,
  reversed : Bool,
  size : Double,
  rm_s : Double,
  rm_e : Double,
  auto_s : Bool,
  auto_e : Bool,
) -> Double {
  match (inset_start, inset_end) {
    (None, None) => {
      let mbox = size + rm_s + rm_e
      oof_align_in_line(
        static_pos.area_start,
        static_pos.area_end,
        mbox,
        static_pos.edge,
      ) +
      rm_s
    }
    (Some(_), None) => imcb_s + rm_s
    (None, Some(_)) => imcb_e - size - rm_e
    (Some(_), Some(_)) => {
      if auto_s || auto_e {
        return imcb_s + rm_s
      }
      let mbox = size + rm_s + rm_e
      let eff_align = if align.is_safe() && mbox > imcb_e - imcb_s {
        AlignItems::Start
      } else {
        align
      }
      let edge = oof_alignment_physical_edge(eff_align, reversed)
      oof_align_in_line(imcb_s, imcb_e, mbox, edge) + rm_s
    }
  }
}

///|
/// Measure a sizing keyword on an OOF child axis.
fn oof_resolve_keyword_axis(
  tree : LayoutTree,
  child : NodeId,
  dim : Dimension,
  stretch_fit : Double,
  cb_size : Double,
  known_w : Double?,
  known_h : Double?,
  parent_w : Double,
  parent_h : Double,
  avail_w : Double,
  avail_h : Double,
  is_horizontal : Bool,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Double? {
  match resolve_sizing_keyword(dim, Some(stretch_fit), Some(cb_size)) {
    None => None
    Some(Exact(v)) => Some(v)
    Some(Measure(space)) => {
      let avail : SizeSpace = if is_horizontal {
        { width: space, height: Definite(avail_h), }
      } else {
        { width: Definite(avail_w), height: space, }
      }
      let axis : RequestedAxis = if is_horizontal {
        Horizontal
      } else {
        Vertical
      }
      let out = tree.compute_child_layout(
        child,
        LayoutInput::compute_size_axis(
          avail,
          axis,
          known_width=known_w,
          known_height=known_h,
          parent_width=Some(parent_w),
          parent_height=Some(parent_h),
          sizing_mode=ContentSize,
        ),
        measure,
      )
      Some(if is_horizontal { out.width } else { out.height })
    }
  }
}

///|
/// Full Taffy 0.16.0 `compute_oof_layout` pass: claims OOF candidates accepted by `node`,
/// resolves IMCB, sizing keywords, `BoxSizing::ContentBox`, transferred `aspect_ratio`,
/// auto-margin centering, static-position alignment, float avoidance, and merges claimed
/// boxes into `node`'s scrollable overflow.
pub fn compute_oof_layout_full(
  tree : LayoutTree,
  node : NodeId,
  output : LayoutOutput,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> LayoutOutput {
  if output.oof_candidates.is_empty() {
    if tree.has_hoisted(node) {
      tree.set_hoisted(node, [])
    }
    return output
  }
  compute_oof_layout_with_style(tree, node, tree.style(node), output, measure)
}

///|
#inline(never)
fn compute_oof_layout_with_style(
  tree : LayoutTree,
  node : NodeId,
  style : LayoutStyle,
  output : LayoutOutput,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> LayoutOutput {
  let is_root = match tree.parent(node) {
    None => true
    Some(_) => false
  }
  let claims = layout_style_containing_block_claims(style, is_root)
  let is_rtl = style.writing_direction.is_rtl()
  let (gx, gy) = style_scrollbar_gutter(style)
  let area_w0 = output.width - style.border.horizontal() - gx
  let area_h0 = output.height - style.border.vertical() - gy
  let area_w = if area_w0 > 0.0 { area_w0 } else { 0.0 }
  let area_h = if area_h0 > 0.0 { area_h0 } else { 0.0 }
  let offset_x = style.border.left + (if is_rtl { gx } else { 0.0 })
  let offset_y = style.border.top
  let cb_is_sc = style.overflow_x.is_scroll_container() ||
    style.overflow_y.is_scroll_container()
  let ov_c : ScrollableOverflowContainer = {
    parent_is_scroll_container: cb_is_sc,
    parent_width: area_w,
    parent_height: area_h,
    reversed_x: is_rtl,
    reversed_y: false,
    padding: style.padding,
  }
  let mut ov_acc : OverflowRect = {
    left: output.overflow_left,
    top: output.overflow_top,
    right: output.overflow_right,
    bottom: output.overflow_bottom,
  }
  let hoisted : Array[NodeId] = []
  let unclaimed : Array[OofCandidate] = []
  let mut any_claimed = false
  for cand in output.oof_candidates {
    if containing_block_claims_accepts(claims, cand.position) {
      any_claimed = true
      hoisted.push(cand.node)
      let cs = tree.style(cand.node)
      let inset = cs.inset
      let mut cb_w = area_w
      let mut cb_h = area_h
      let mut cb_ox = offset_x
      let mut cb_oy = offset_y
      if cand.position == Absolute && tree.parent(cand.node) == Some(node) {
        match tree.detailed(node) {
          DetailedGrid(grid_info) => {
            let has_grid_placement = cs.grid_column_start != GridLineAuto ||
              cs.grid_column_end != GridLineAuto ||
              cs.grid_row_start != GridLineAuto ||
              cs.grid_row_end != GridLineAuto ||
              cs.grid_area is Some(_)
            if has_grid_placement {
              let (ga_l, ga_r, ga_t, ga_b) = grid_info.resolve_absolute_grid_area(
                cs.grid_row_start,
                cs.grid_row_end,
                cs.grid_column_start,
                cs.grid_column_end,
                cs.grid_area,
                is_rtl,
                offset_x,
                offset_x + area_w,
                offset_y,
                offset_y + area_h,
              )
              cb_ox = ga_l
              cb_oy = ga_t
              cb_w = if ga_r > ga_l { ga_r - ga_l } else { 0.0 }
              cb_h = if ga_b > ga_t { ga_b - ga_t } else { 0.0 }
            }
          }
          _ => ()
        }
      }
      let margin = resolve_style_margin(cs, Some(cb_w), tree.calc_resolver)
      let ma = cs.margin_auto
      let (pb_w, pb_h) = resolve_padding_border_axes(
        cs,
        Some(cb_w),
        tree.calc_resolver,
      )
      let (adj_w, adj_h) = resolve_box_sizing_adjustment(
        cs,
        Some(cb_w),
        tree.calc_resolver,
      )
      let left = inset_resolve(inset.left, Some(cb_w))
      let right = inset_resolve(inset.right, Some(cb_w))
      let top = inset_resolve(inset.top, Some(cb_h))
      let bottom = inset_resolve(inset.bottom, Some(cb_h))
      let sp_x : AxisStaticPosition = {
        ..cand.static_x_pos,
        area_start: cand.static_x_pos.area_start - cb_ox,
        area_end: cand.static_x_pos.area_end - cb_ox,
      }
      let sp_y : AxisStaticPosition = {
        ..cand.static_y_pos,
        area_start: cand.static_y_pos.area_start - cb_oy,
        area_end: cand.static_y_pos.area_end - cb_oy,
      }
      let (imcb_xs, imcb_xe) = oof_axis_imcb(cb_w, left, right, sp_x, is_rtl)
      let (imcb_ys, imcb_ye) = oof_axis_imcb(cb_h, top, bottom, sp_y, false)
      let sf_w = oof_axis_stretch_fit(
        imcb_xs,
        imcb_xe,
        margin.left,
        margin.right,
        ma.left,
        ma.right,
      )
      let sf_h = oof_axis_stretch_fit(
        imcb_ys,
        imcb_ye,
        margin.top,
        margin.bottom,
        ma.top,
        ma.bottom,
      )
      let is_replaced = cs.item_is_replaced ||
        cs.intrinsic_width is Some(_) ||
        cs.intrinsic_height is Some(_)
      let is_table = cs.item_is_table || cs.display == Table
      let j_self = match cs.justify_self {
        Some(a) => a
        None => Normal
      }
      let a_self = match cs.align_self {
        Some(a) => a
        None => Normal
      }
      // Style size + intrinsic + aspect_ratio + ContentBox adjustment + min/max clamp.
      let sw0 = match inset_resolve(cs.width, Some(cb_w)) {
        Some(v) => Some(v)
        None => cs.intrinsic_width
      }
      let sh0 = match inset_resolve(cs.height, Some(cb_h)) {
        Some(v) => Some(v)
        None => cs.intrinsic_height
      }
      let (sw1, sh1) = size_apply_aspect_ratio(sw0, sh0, cs.aspect_ratio)
      let sw2 = match sw1 {
        Some(v) => Some(v + adj_w)
        None => None
      }
      let sh2 = match sh1 {
        Some(v) => Some(v + adj_h)
        None => None
      }
      let (min_w0, min_h0) = size_apply_aspect_ratio(
        inset_resolve(cs.min_width, Some(cb_w)),
        inset_resolve(cs.min_height, Some(cb_h)),
        cs.aspect_ratio,
      )
      let mut min_w = Some(
        match min_w0 {
          Some(v) => {
            let v2 = v + adj_w
            if v2 > pb_w {
              v2
            } else {
              pb_w
            }
          }
          None => pb_w
        },
      )
      let mut min_h = Some(
        match min_h0 {
          Some(v) => {
            let v2 = v + adj_h
            if v2 > pb_h {
              v2
            } else {
              pb_h
            }
          }
          None => pb_h
        },
      )
      let (max_w0, max_h0) = size_apply_aspect_ratio(
        inset_resolve(cs.max_width, Some(cb_w)),
        inset_resolve(cs.max_height, Some(cb_h)),
        cs.aspect_ratio,
      )
      let max_w = match max_w0 {
        Some(v) => Some(v + adj_w)
        None => None
      }
      let max_h = match max_h0 {
        Some(v) => Some(v + adj_h)
        None => None
      }
      let mut known_w = flex_clamp_size(sw2, min_w, max_w)
      let mut known_h = flex_clamp_size(sh2, min_h, max_h)
      let avail_w = match flex_clamp_size(Some(sf_w), min_w, max_w) {
        Some(v) => v
        None => sf_w
      }
      let avail_h = match flex_clamp_size(Some(sf_h), min_h, max_h) {
        Some(v) => v
        None => sf_h
      }
      // Sizing keywords on width / height.
      if cs.width.is_sizing_keyword() || cs.height.is_sizing_keyword() {
        if known_w is None && cs.width.is_sizing_keyword() {
          known_w = oof_resolve_keyword_axis(
            tree,
            cand.node,
            cs.width,
            sf_w,
            area_w,
            known_w,
            known_h,
            area_w,
            area_h,
            avail_w,
            avail_h,
            true,
            measure,
          )
        }
        if known_h is None && cs.height.is_sizing_keyword() {
          known_h = oof_resolve_keyword_axis(
            tree,
            cand.node,
            cs.height,
            sf_h,
            area_h,
            known_w,
            known_h,
            area_w,
            area_h,
            avail_w,
            avail_h,
            false,
            measure,
          )
        }
        let (kw_ar, kh_ar) = size_apply_aspect_ratio(
          known_w,
          known_h,
          cs.aspect_ratio,
        )
        known_w = flex_clamp_size(kw_ar, min_w, max_w)
        known_h = flex_clamp_size(kh_ar, min_h, max_h)
      }
      // Stretch-fit sizing (CSS Position 3 §5.1), preserving aspect_ratio transfer.
      let stretch_w = known_w is None &&
        oof_axis_is_stretch_sized(left, right, j_self, is_replaced, is_table)
      let stretch_h = known_h is None &&
        oof_axis_is_stretch_sized(top, bottom, a_self, is_replaced, is_table)
      let both_explicit_stretch = j_self == Stretch && a_self == Stretch
      let stretch_ar = if stretch_w && stretch_h && both_explicit_stretch {
        None
      } else {
        cs.aspect_ratio
      }
      if stretch_w {
        if is_table {
          let cur = match min_w {
            Some(v) => v
            None => 0.0
          }
          min_w = Some(if sf_w > cur { sf_w } else { cur })
        } else {
          let (kw_ar, kh_ar) = size_apply_aspect_ratio(
            Some(sf_w),
            known_h,
            stretch_ar,
          )
          known_w = flex_clamp_size(kw_ar, min_w, max_w)
          known_h = flex_clamp_size(kh_ar, min_h, max_h)
        }
      }
      if known_h is None && stretch_h {
        if is_table {
          let cur = match min_h {
            Some(v) => v
            None => 0.0
          }
          min_h = Some(if sf_h > cur { sf_h } else { cur })
        } else {
          let (kw_ar, kh_ar) = size_apply_aspect_ratio(
            known_w,
            Some(sf_h),
            stretch_ar,
          )
          known_w = flex_clamp_size(kw_ar, min_w, max_w)
          known_h = flex_clamp_size(kh_ar, min_h, max_h)
        }
      }
      // Measure fit-content for any remaining Auto axis.
      let (w0, h0) = match (known_w, known_h) {
        (Some(ww), Some(hh)) => (ww, hh)
        _ => {
          let measured = tree.compute_child_layout(
            cand.node,
            LayoutInput::compute_size_axis(
              SizeSpace::definite(width=avail_w, height=avail_h),
              Both,
              known_width=known_w,
              known_height=known_h,
              parent_width=Some(cb_w),
              parent_height=Some(cb_h),
              sizing_mode=ContentSize,
            ),
            measure,
          )
          let mw = match known_w {
            Some(v) => Some(v)
            None => Some(measured.width)
          }
          let mh = match known_h {
            Some(v) => Some(v)
            None => Some(measured.height)
          }
          let (aw, ah) = size_apply_aspect_ratio(mw, mh, cs.aspect_ratio)
          (
            match aw {
              Some(v) => v
              None => measured.width
            },
            match ah {
              Some(v) => v
              None => measured.height
            },
          )
        }
      }
      let w = match flex_clamp_size(Some(w0), min_w, max_w) {
        Some(v) => v
        None => w0
      }
      let h = match flex_clamp_size(Some(h0), min_h, max_h) {
        Some(v) => v
        None => h0
      }
      // Resolve auto margins & position.
      let (rm_l, rm_r) = oof_axis_resolve_margins(
        imcb_xs,
        imcb_xe,
        left is Some(_) && right is Some(_),
        w,
        margin.left,
        margin.right,
        ma.left,
        ma.right,
        true,
        is_rtl,
      )
      let (rm_t, rm_b) = oof_axis_resolve_margins(
        imcb_ys,
        imcb_ye,
        top is Some(_) && bottom is Some(_),
        h,
        margin.top,
        margin.bottom,
        ma.top,
        ma.bottom,
        false,
        false,
      )
      let x0 = oof_axis_position(
          imcb_xs,
          imcb_xe,
          left,
          right,
          sp_x,
          j_self,
          is_rtl,
          w,
          rm_l,
          rm_r,
          ma.left,
          ma.right,
        ) +
        cb_ox
      let y = oof_axis_position(
          imcb_ys,
          imcb_ye,
          top,
          bottom,
          sp_y,
          a_self,
          false,
          h,
          rm_t,
          rm_b,
          ma.top,
          ma.bottom,
        ) +
        cb_oy
      let x = oof_float_avoid_x(x0, w, cand.avoid_left, cand.avoid_right)
      // Final PerformLayout pass on the OOF subtree.
      let child_out = tree.compute_child_layout(
        cand.node,
        {
          ..LayoutInput::perform_layout_known(
            SizeSpace::definite(width=avail_w, height=avail_h),
            Some(w),
            Some(h),
          ),
          parent_width: Some(cb_w),
          parent_height: Some(cb_h),
          sizing_mode: ContentSize,
        },
        measure,
      )
      let oof_clip : ClipRect? = if layout_style_clips(cs) {
        Some({ x: 0.0, y: 0.0, w, h, })
      } else {
        None
      }
      let prev_box = tree.unrounded_layout(cand.node)
      let cw = if prev_box.content_width > 0.0 {
        prev_box.content_width
      } else if child_out.content_width > 0.0 {
        child_out.content_width
      } else {
        w
      }
      let ch = if prev_box.content_height > 0.0 {
        prev_box.content_height
      } else if child_out.content_height > 0.0 {
        child_out.content_height
      } else {
        h
      }
      tree.set_unrounded_layout(cand.node, {
        order: 0U,
        z_index: cs.z_index,
        x,
        y,
        width: w,
        height: h,
        content_width: cw,
        content_height: ch,
        clip: oof_clip,
      })
      // Merge claimed OOF child into CB's scrollable overflow.
      let child_ov : OverflowRect = {
        left: child_out.overflow_left,
        top: child_out.overflow_top,
        right: child_out.overflow_right,
        bottom: child_out.overflow_bottom,
      }
      let contrib = compute_scrollable_overflow_contribution(
        x - offset_x,
        y - offset_y,
        w,
        h,
        child_ov,
        cs.border,
        cs.overflow_x,
        cs.overflow_y,
        ov_c,
        { top: rm_t, right: rm_r, bottom: rm_b, left: rm_l, },
      )
      ov_acc = ov_acc.union(contrib)
      // Bubble any surfaced unclaimed candidates (e.g. Fixed inside an Absolute CB).
      for sc in child_out.oof_candidates {
        if sc.position is Absolute {
          unclaimed.push(oof_candidate_translate(sc, x, y))
        } else {
          unclaimed.push(sc)
        }
      }
    } else {
      unclaimed.push(cand)
    }
  }
  tree.set_hoisted(node, hoisted)
  if any_claimed {
    let (fov, scw, sch) = finalize_scrollable_overflow(
      ov_acc, area_w, area_h, is_rtl, false, cb_is_sc,
    )
    let cur = tree.unrounded_layout(node)
    if cur.width > 0.0 || cur.height > 0.0 {
      tree.set_unrounded_layout(node, {
        ..cur,
        content_width: scw,
        content_height: sch,
      })
    }
    output
    .with_overflow_rect(fov.left, fov.top, fov.right, fov.bottom, scw, sch)
    .with_oof(unclaimed)
  } else {
    output.with_oof(unclaimed)
  }
}
