/// - **Overlay**: c-procedural — CSS Block formatting context layout engine (margin collapse, BFC rules, floats/clear, intrinsic sizing, scrollable overflow, `compute_block_layout`).

///|
/// Fallback outer axis when unknown: parent available, else padding+border floor.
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
/// CSS2 §9.4.1 Block Formatting Context predicate (Taffy `block.rs`).
/// Returns `true` for `FlowRoot`, scroll/clipped containers (`overflow != Visible`),
/// floated or out-of-flow boxes, or non-Block display modes (Flex, Grid, Table, TableCell).
/// Plain in-flow `display: block` returns `false` (unless it is the document root).
pub fn block_establishes_new_bfc(style : LayoutStyle) -> Bool {
  if style.display != Block {
    return true
  }
  if style.overflow_x.is_scroll_container() ||
    style.overflow_y.is_scroll_container() {
    return true
  }
  if style.css_float != FloatNone {
    return true
  }
  if style.position.is_out_of_flow() {
    return true
  }
  if style.contain.establishes_independent_formatting_context() {
    return true
  }
  false
}

///|
/// Whether this container's block-start/end margins can collapse with its children
/// (CSS2 §8.3.1 / Taffy `own_margins_collapse_with_children`).
fn block_own_margins_collapse_with_children(
  style : LayoutStyle,
  establishes_new_bfc : Bool,
  inputs : LayoutInput,
) -> (Bool, Bool) {
  let has_min_h = match style.min_height {
    Length(v) => v > 0.0
    Percent(p) => p > 0.0
    _ => false
  }
  let has_explicit_h = style.height != Auto
  let start = !establishes_new_bfc &&
    inputs.collapsible_top &&
    style.padding.top == 0.0 &&
    style.border.top == 0.0
  let end = !establishes_new_bfc &&
    inputs.collapsible_bottom &&
    style.padding.bottom == 0.0 &&
    style.border.bottom == 0.0 &&
    !has_min_h &&
    !has_explicit_h
  (start, end)
}

///|
/// Core Block Formatting Context layout (`compute_inner`):
/// stacks in-flow children top-to-bottom with CSS2 margin collapsing, empty self-collapsing
/// block margin propagation, multi-float placement + clearance + BFC float avoidance,
/// `BoxSizing::ContentBox`, `scrollbar_width` gutters, and scrollable overflow.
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
  let style = tree.style(node)
  let is_root = match tree.parent(node) {
    None => true
    Some(_) => false
  }
  let establishes_new_bfc = is_root || block_establishes_new_bfc(style)
  let (collapse_start, collapse_end) = block_own_margins_collapse_with_children(
    style, establishes_new_bfc, inputs,
  )
  let parent_w = match inputs.parent_width {
    Some(_) => inputs.parent_width
    None => flex_available_definite(inputs.available.width)
  }
  let (cbi_l, cbi_r, cbi_t, cbi_b) = resolve_content_box_inset(
    style,
    parent_w,
    tree.calc_resolver,
  )
  let cbi_w = cbi_l + cbi_r
  let cbi_h = cbi_t + cbi_b
  let (adj_w, adj_h) = resolve_box_sizing_adjustment(
    style,
    parent_w,
    tree.calc_resolver,
  )
  let outer_w0 = match known_w {
    Some(v) => v
    None =>
      match inputs.available.width {
        Definite(av) => if av > pb_w { av } else { pb_w }
        MinContent | MaxContent => {
          let cw_in = block_content_based_width(
            tree,
            node,
            inputs.available.width,
            measure,
          )
          let cand = cw_in + cbi_w
          if cand > pb_w {
            cand
          } else {
            pb_w
          }
        }
      }
  }
  let outer_w = match
    flex_clamp_size(
      Some(outer_w0),
      match flex_resolve_dimension(style.min_width, parent_w) {
        Some(v) => Some(if v + adj_w > pb_w { v + adj_w } else { pb_w })
        None => Some(pb_w)
      },
      match flex_resolve_dimension(style.max_width, parent_w) {
        Some(v) => Some(v + adj_w)
        None => None
      },
    ) {
    Some(v) => v
    None => outer_w0
  }
  let content_w = if outer_w - cbi_w > 0.0 { outer_w - cbi_w } else { 0.0 }
  let is_rtl = style.writing_direction.is_rtl()
  let is_sc = style.overflow_x.is_scroll_container() ||
    style.overflow_y.is_scroll_container()
  let (gx, gy) = style_scrollbar_gutter(style)
  let pb_inset_l = style.border.left + (if is_rtl { gx } else { 0.0 })
  let pb_inset_t = style.border.top
  let client_w = if outer_w - style.border.horizontal() - gx > 0.0 {
    outer_w - style.border.horizontal() - gx
  } else {
    0.0
  }
  let mut y = cbi_t
  let mut active = CollapsibleMarginSet::zero()
  let mut first_top_margin = CollapsibleMarginSet::zero()
  let mut collapsing_with_first = true
  let mut has_inflow_non_collapsing = false
  let mut active_has_clearance = false
  let bands = FloatBands::new(cbi_l, content_w)
  let oof_acc : Array[OofCandidate] = []
  let mut ov_acc = OverflowRect::zero()
  let ov_c : ScrollableOverflowContainer = {
    parent_is_scroll_container: is_sc,
    parent_width: client_w,
    parent_height: 0.0,
    reversed_x: is_rtl,
    reversed_y: false,
    padding: style.padding,
  }
  let mut first_baseline : Double? = None
  let mut i : Int32 = 0
  let n = tree.child_count(node)
  while i < n {
    let child = tree.get_child_id(node, i)
    let child_style = tree.style(child)
    if child_style.display == DisplayNone {
      if inputs.run_mode == PerformLayout {
        let _ = compute_hidden_layout(tree, child, measure)
      }
      i = i + 1
      continue
    }
    let margin = resolve_style_margin(
      child_style,
      Some(content_w),
      tree.calc_resolver,
    )
    let ma = child_style.margin_auto
    if child_style.position.is_out_of_flow() {
      let static_y = y +
        (if collapsing_with_first && collapse_start {
          0.0
        } else {
          active.resolve()
        })
      let (al, ar) = bands.avoid_edges_at(static_y)
      let static_x_edge = if is_rtl { outer_w - cbi_r } else { cbi_l }
      oof_acc.push({
        node: child,
        position: child_style.position,
        static_x: cbi_l + (if ma.left { 0.0 } else { margin.left }),
        static_y,
        static_x_pos: AxisStaticPosition::new(
          area_start=static_x_edge,
          area_end=static_x_edge,
          edge=if is_rtl { End } else { Start },
        ),
        static_y_pos: AxisStaticPosition::point(static_y),
        avoid_left: al,
        avoid_right: ar,
      })
      i = i + 1
      continue
    }
    let is_float = child_style.css_float != FloatNone
    let child_establishes_bfc = block_establishes_new_bfc(child_style)
    let same_bfc = !is_float && !child_establishes_bfc
    let ml_for_stretch = if ma.left { 0.0 } else { margin.left }
    let mr_for_stretch = if ma.right { 0.0 } else { margin.right }
    let mt_non_auto = if ma.top { 0.0 } else { margin.top }
    let mb_non_auto = if ma.bottom { 0.0 } else { margin.bottom }
    let content_h_basis = match known_h {
      Some(h) => {
        let inner = h - cbi_h
        Some(if inner > 0.0 { inner } else { 0.0 })
      }
      None => None
    }
    let (child_known_w, child_known_h, width_from_style) = block_child_known_axes(
      tree, child, child_style, content_w, content_h_basis, is_float, ml_for_stretch,
      mr_for_stretch, same_bfc, measure,
    )
    let child_avail : SizeSpace = {
      width: Definite(content_w),
      height: MaxContent,
    }
    let child_in = if inputs.run_mode == ComputeSize {
      {
        ..LayoutInput::compute_size_axis(
          child_avail,
          Both,
          known_width=child_known_w,
          known_height=child_known_h,
          parent_width=Some(content_w),
          parent_height=content_h_basis,
        ),
        collapsible_top: same_bfc,
        collapsible_bottom: same_bfc,
      }
    } else {
      {
        ..LayoutInput::perform_layout_known(
          child_avail, child_known_w, child_known_h,
        ),
        parent_width: Some(content_w),
        parent_height: content_h_basis,
        collapsible_top: same_bfc,
        collapsible_bottom: same_bfc,
      }
    }
    let child_out = tree.compute_child_layout(child, child_in, measure)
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
      let min_y_float = y +
        (if collapsing_with_first && collapse_start {
          0.0
        } else {
          active.resolve()
        })
      let mbox_w = placed_w + ml_for_stretch + mr_for_stretch
      let mbox_h = placed_h + mt_non_auto + mb_non_auto
      let (mx, my) = bands.place_float(
        dir,
        child_style.clear,
        mbox_w,
        mbox_h,
        min_y_float,
      )
      let fx = mx + ml_for_stretch
      let fy = my + mt_non_auto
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
          content_width: if child_out.content_width > 0.0 {
            child_out.content_width
          } else {
            placed_w
          },
          content_height: if child_out.content_height > 0.0 {
            child_out.content_height
          } else {
            placed_h
          },
          clip: fclip,
        })
        let contrib = compute_scrollable_overflow_contribution(
          fx - pb_inset_l,
          fy - pb_inset_t,
          placed_w,
          placed_h,
          {
            left: child_out.overflow_left,
            top: child_out.overflow_top,
            right: child_out.overflow_right,
            bottom: child_out.overflow_bottom,
          },
          child_style.border,
          child_style.overflow_x,
          child_style.overflow_y,
          ov_c,
          {
            top: mt_non_auto,
            right: mr_for_stretch,
            bottom: mb_non_auto,
            left: ml_for_stretch,
          },
        )
        ov_acc = ov_acc.union(contrib)
      }
      for c in child_out.oof_candidates {
        if c.position is Absolute {
          oof_acc.push(oof_candidate_translate(c, fx, fy))
        } else {
          oof_acc.push(c)
        }
      }
      i = i + 1
      continue
    }
    // In-flow child: collapse child's own + bubbled top/bottom margins.
    let child_top_set = CollapsibleMarginSet::from_parts(
      child_out.top_margin_pos,
      child_out.top_margin_neg,
    ).collapse_with_margin(mt_non_auto)
    let child_bottom_set = CollapsibleMarginSet::from_parts(
      child_out.bottom_margin_pos,
      child_out.bottom_margin_neg,
    ).collapse_with_margin(mb_non_auto)
    let combined_top = active.collapse_with_set(child_top_set)
    let hypothetical_y = y + combined_top.resolve()
    let clear_threshold = bands.cleared_y(
      child_style.clear,
      y,
      respect_ceiling=false,
    )
    let mut has_clearance = false
    let mut child_y0 = if collapsing_with_first && collapse_start {
      y
    } else {
      hypothetical_y
    }
    if child_style.clear != ClearNone && clear_threshold > hypothetical_y {
      has_clearance = true
      let escaped = if collapsing_with_first && collapse_start {
        active.resolve()
      } else {
        0.0
      }
      child_y0 = clear_threshold - escaped
    }
    // BFC child avoids overlapping floats when floats exist in this BFC.
    let mut bfc_slot_x : Double? = None
    let mut bfc_slot_w = content_w
    if child_establishes_bfc && bands.has_floats() {
      let need_w = if width_from_style { placed_w } else { placed_w }
      let (sx, sw, sy) = bands.find_bfc_slot(
        child_y0, need_w, ml_for_stretch, mr_for_stretch,
      )
      if sy > child_y0 {
        child_y0 = sy
        has_clearance = true
      }
      if sx > cbi_l + ml_for_stretch ||
        sw < content_w - ml_for_stretch - mr_for_stretch {
        bfc_slot_x = Some(sx)
        bfc_slot_w = sw
      }
    }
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
      (ml_for_stretch, mr_for_stretch)
    }
    let mut child_x0 = match bfc_slot_x {
      Some(sx) => {
        ignore(bfc_slot_w)
        sx
      }
      None => inline_start_x(content_w, cbi_l, placed_w, ml, mr, is_rtl)
    }
    if bfc_slot_x is None && !ma.left && !ma.right {
      let free_x = content_w - placed_w - ml - mr
      if free_x > 0.0 {
        match (style.text_align, is_rtl) {
          (Auto, _) => ()
          (LegacyLeft, false) => ()
          (LegacyLeft, true) => child_x0 = child_x0 - free_x
          (LegacyRight, false) => child_x0 = child_x0 + free_x
          (LegacyRight, true) => ()
          (LegacyCenter, false) => child_x0 = child_x0 + free_x / 2.0
          (LegacyCenter, true) => child_x0 = child_x0 - free_x / 2.0
        }
      }
    }
    let (rdx, rdy) = if child_style.position.is_relative() {
      oof_relative_offset(child_style.inset, Some(content_w), content_h_basis)
    } else {
      (0.0, 0.0)
    }
    let child_x = child_x0 + rdx
    let child_y = child_y0 + rdy
    if first_baseline is None {
      match child_out.first_baseline {
        Some(b) => first_baseline = Some(child_y + b)
        None => ()
      }
    }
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
        content_width: if child_out.content_width > 0.0 {
          child_out.content_width
        } else {
          placed_w
        },
        content_height: if child_out.content_height > 0.0 {
          child_out.content_height
        } else {
          placed_h
        },
        clip: iclip,
      })
      let contrib = compute_scrollable_overflow_contribution(
        child_x - pb_inset_l,
        child_y - pb_inset_t,
        placed_w,
        placed_h,
        {
          left: child_out.overflow_left,
          top: child_out.overflow_top,
          right: child_out.overflow_right,
          bottom: child_out.overflow_bottom,
        },
        child_style.border,
        child_style.overflow_x,
        child_style.overflow_y,
        ov_c,
        { top: mt_non_auto, right: mr, bottom: mb_non_auto, left: ml, },
      )
      ov_acc = ov_acc.union(contrib)
    }
    for c in child_out.oof_candidates {
      if c.position is Absolute {
        oof_acc.push(oof_candidate_translate(c, child_x0, child_y0))
      } else {
        oof_acc.push(c)
      }
    }
    let child_collapses_through = (
        placed_h == 0.0 &&
        child_style.padding.vertical() == 0.0 &&
        child_style.border.vertical() == 0.0 &&
        !child_establishes_bfc &&
        (tree.child_count(child) == 0 || child_out.margins_can_collapse_through)
      ) &&
      !has_clearance
    if child_collapses_through {
      active = combined_top.collapse_with_set(child_bottom_set)
      if has_clearance {
        active_has_clearance = true
      }
    } else {
      if collapsing_with_first {
        first_top_margin = combined_top
        collapsing_with_first = false
      }
      has_inflow_non_collapsing = true
      active_has_clearance = false
      y = child_y0 + placed_h
      active = child_bottom_set
    }
    i = i + 1
  }
  let can_collapse_through = !establishes_new_bfc &&
    style.padding.vertical() == 0.0 &&
    style.border.vertical() == 0.0 &&
    !has_inflow_non_collapsing &&
    !bands.has_floats() &&
    known_h is None &&
    style.height == Auto
  let (out_top_m, out_bot_m, trailing) = if can_collapse_through {
    (active, CollapsibleMarginSet::zero(), 0.0)
  } else {
    let top_out = if collapse_start {
      if collapsing_with_first {
        active
      } else {
        first_top_margin
      }
    } else {
      CollapsibleMarginSet::zero()
    }
    let bot_out = if collapse_end && !active_has_clearance {
      active
    } else {
      CollapsibleMarginSet::zero()
    }
    let tr = if collapse_end && !active_has_clearance {
      0.0
    } else {
      active.resolve()
    }
    (top_out, bot_out, tr)
  }
  let inflow_h = y + trailing + cbi_b
  let float_bottom = if establishes_new_bfc && bands.has_floats() {
    bands.max_bottom() + cbi_b
  } else {
    0.0
  }
  let intrinsic_h = if float_bottom > inflow_h {
    float_bottom
  } else {
    inflow_h
  }
  let parent_h = match inputs.parent_height {
    Some(_) => inputs.parent_height
    None => flex_available_definite(inputs.available.height)
  }
  let outer_h0 = match known_h {
    Some(v) => v
    None =>
      match flex_resolve_dimension(style.height, parent_h) {
        Some(v) => v + adj_h
        None => if intrinsic_h > pb_h { intrinsic_h } else { pb_h }
      }
  }
  let outer_h = match
    flex_clamp_size(
      Some(outer_h0),
      match flex_resolve_dimension(style.min_height, parent_h) {
        Some(v) => Some(if v + adj_h > pb_h { v + adj_h } else { pb_h })
        None => Some(pb_h)
      },
      match flex_resolve_dimension(style.max_height, parent_h) {
        Some(v) => Some(v + adj_h)
        None => None
      },
    ) {
    Some(v) => v
    None => outer_h0
  }
  let client_h = if outer_h - style.border.vertical() - gy > 0.0 {
    outer_h - style.border.vertical() - gy
  } else {
    0.0
  }
  let (fov, scw, sch) = finalize_scrollable_overflow(
    ov_acc, client_w, client_h, is_rtl, false, is_sc,
  )
  let out = {
    ..layout_output_box(
      outer_w,
      outer_h,
      first_baseline,
      fov.left,
      fov.top,
      fov.right,
      fov.bottom,
      scw,
      sch,
      oof_acc,
    ),
    top_margin_pos: out_top_m.positive,
    top_margin_neg: out_top_m.negative,
    bottom_margin_pos: out_bot_m.positive,
    bottom_margin_neg: out_bot_m.negative,
    margins_can_collapse_through: can_collapse_through,
  }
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
      content_width: scw,
      content_height: sch,
      clip: node_clip,
    })
    let mut j : Int32 = 0
    let n2 = tree.child_count(node)
    while j < n2 {
      let child = tree.get_child_id(node, j)
      tree.refresh_sticky_range(child)
      j = j + 1
    }
    tree.refresh_paint_order(node)
  }
  out
}

///|
/// Taffy `compute_block_layout` entry.
pub fn compute_block_layout(
  tree : LayoutTree,
  node : NodeId,
  inputs : LayoutInput,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> LayoutOutput {
  let style = tree.style(node)
  let (known_w, known_h, pb_w, pb_h) = block_known_axes(style, inputs)
  if inputs.run_mode == ComputeSize {
    match (known_w, known_h) {
      (Some(width), Some(height)) => return LayoutOutput::new(width~, height~)
      _ => ()
    }
  }
  let child_count = tree.child_count(node)
  if child_count == 0 {
    let parent_w = match inputs.parent_width {
      Some(_) => inputs.parent_width
      None => flex_available_definite(inputs.available.width)
    }
    let parent_h = match inputs.parent_height {
      Some(_) => inputs.parent_height
      None => flex_available_definite(inputs.available.height)
    }
    let width = block_axis_or_parent(known_w, parent_w, pb_w)
    let height = block_axis_or_parent(known_h, parent_h, pb_h)
    let (gx, gy) = style_scrollbar_gutter(style)
    let cw = if width - style.border.horizontal() - gx > 0.0 {
      width - style.border.horizontal() - gx
    } else {
      0.0
    }
    let ch = if height - style.border.vertical() - gy > 0.0 {
      height - style.border.vertical() - gy
    } else {
      0.0
    }
    let is_root = match tree.parent(node) {
      None => true
      Some(_) => false
    }
    let can_collapse = !is_root &&
      !block_establishes_new_bfc(style) &&
      height == 0.0 &&
      style.padding.vertical() == 0.0 &&
      style.border.vertical() == 0.0
    let out = {
      ..layout_output_box(
        width,
        height,
        None,
        0.0,
        0.0,
        0.0,
        0.0,
        cw,
        ch,
        empty_oof_candidates[:],
      ),
      margins_can_collapse_through: can_collapse,
    }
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
        content_width: cw,
        content_height: ch,
        clip: leaf_clip,
      })
    }
    return out
  }
  block_compute_inner(tree, node, inputs, measure, known_w, known_h, pb_w, pb_h)
}
