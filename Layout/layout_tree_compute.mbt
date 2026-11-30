/// - **Overlay**: higher-order — Root and incremental dirty-boundary layout dispatch (`compute_layout_with_measure`, `compute_child_layout`, `default_leaf_measure`).

///|
/// LeafMeasurer callback shape used by [`LayoutTree::compute_layout_with_measure`].
/// Inline fn type (no `pub type Fn` / typealias):
/// `(input, node, context, style) -> output`.
/// After layout, [`LayoutTree::measure`] / [`LayoutTree::compute_layout_then_measure`]
/// expose host-layout `Measurement` (frame + page) from unrounded boxes.

///|
/// Record a leaf measure answer into `measured` history (cap [`MEASURED`]).
fn LayoutTree::record_measured(
  self : LayoutTree,
  node : NodeId,
  input : LayoutInput,
  output : LayoutOutput,
) -> Unit {
  let n = self.require(node)
  match n.measured {
    None => ()
    Some(measured) => {
      for pair in measured {
        let (asked, _) = pair
        if asked == input {
          return
        }
      }
      if measured.length() < MEASURED {
        measured.push((input, output))
      } else {
        n.measured = None
      }
    }
  }
}

///|
/// Assign unrounded layout, rewriting through holders (taffy
/// `LayoutPartialTree::set_unrounded_layout`).
pub fn LayoutTree::set_unrounded_layout(
  self : LayoutTree,
  node : NodeId,
  layout : LayoutBox,
) -> Unit {
  let mut at = node
  let mut own = layout
  for ;; {
    match self.require(at).parent {
      None => {
        self.set_unrounded(at, own)
        return
      }
      Some(parent) =>
        if self.through(parent) {
          own = {
            order: layout.order,
            z_index: layout.z_index,
            x: 0.0,
            y: 0.0,
            width: layout.width,
            height: layout.height,
            clip: layout.clip,
          }
          self.set_unrounded(at, own)
          at = parent
          own = {
            order: layout.order,
            z_index: layout.z_index,
            x: layout.x,
            y: layout.y,
            width: layout.width,
            height: layout.height,
            clip: layout.clip,
          }
        } else {
          self.set_unrounded(at, own)
          return
        }
    }
  }
}

///|
/// Cache helpers (taffy `CacheTree`).
pub fn LayoutTree::cache_get(
  self : LayoutTree,
  node : NodeId,
  input : LayoutInput,
) -> LayoutOutput? {
  self.require(node).cache.get(input)
}

///|
/// `LayoutTree::cache_store` layout helper.
pub fn LayoutTree::cache_store(
  self : LayoutTree,
  node : NodeId,
  input : LayoutInput,
  output : LayoutOutput,
) -> Unit {
  self.require(node).cache.store(input, output)
}

///|
/// `LayoutTree::cache_clear` layout helper.
pub fn LayoutTree::cache_clear(self : LayoutTree, node : NodeId) -> Unit {
  self.require(node).clear_cache()
}

///|
/// Child id as laid out (holders skipped) — taffy `TraversePartialTree::get_child_id`.
pub fn LayoutTree::get_child_id(
  self : LayoutTree,
  parent : NodeId,
  index : Int32,
) -> NodeId {
  self.laid_out(self.require(parent).children[index])
}

///|
/// `LayoutTree::child_count` layout helper.
pub fn LayoutTree::child_count(self : LayoutTree, parent : NodeId) -> Int32 {
  self.require(parent).children.length()
}

///|
/// taffy `compute_hidden_layout` — zero this node and recurse hidden on children.
fn compute_hidden_layout(
  tree : LayoutTree,
  node : NodeId,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> LayoutOutput {
  tree.cache_clear(node)
  tree.require(node).last = None
  tree.set_unrounded_layout(node, LayoutBox::with_order(0U))
  let n = tree.child_count(node)
  let mut i = 0
  while i < n {
    let child = tree.get_child_id(node, i)
    let _ = tree.compute_child_layout(child, LayoutInput::hidden(), measure)
    i = i + 1
  }
  LayoutOutput::hidden()
}

///|
/// Child count helper above; container dispatch calls `compute_flexbox_layout`,
/// `compute_grid_layout`, `compute_block_layout`, and `compute_table_layout` directly.

///|
/// Block container layout — see `block_compute.mbt` (taffy 0.15 first slice).
fn compute_block_layout_stub(
  tree : LayoutTree,
  node : NodeId,
  inputs : LayoutInput,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> LayoutOutput {
  compute_block_layout(tree, node, inputs, measure)
}

///|
/// taffy `compute_oof_layout` claim pass + full Absolute/Fixed place lite:
/// style/intrinsic size → shrink-to-fit measure when Auto → `oof_scaffold_place`
/// (Length/% insets, auto-inset stretch) → child PerformLayout → CB-relative box.
fn compute_oof_layout_stub(
  tree : LayoutTree,
  node : NodeId,
  output : LayoutOutput,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> LayoutOutput {
  // Claim Absolute on every CB; Fixed at root or transform/filter ancestor.
  let style = tree.require(node).style
  let is_root = match tree.parent(node) {
    None => true
    Some(_) => false
  }
  let claims = layout_style_containing_block_claims(style, is_root)
  let area = {
    width: output.width,
    height: output.height,
    offset_x: 0.0,
    offset_y: 0.0,
  }
  let hoisted : Array[NodeId] = []
  let unclaimed : Array[OofCandidate] = []
  for cand in output.oof_candidates {
    if containing_block_claims_accepts(claims, cand.position) {
      hoisted.push(cand.node)
      let child_style = tree.require(cand.node).style
      let inset = child_style.inset
      let margin = child_style.margin
      let left = inset_resolve(inset.left, Some(area.width))
      let right = inset_resolve(inset.right, Some(area.width))
      let top = inset_resolve(inset.top, Some(area.height))
      let bottom = inset_resolve(inset.bottom, Some(area.height))
      // Max content box available for shrink-to-fit (CB − resolved insets − margins).
      fn axis_avail(
        cb : Double,
        start : Double?,
        end : Double?,
        ms : Double,
        me : Double,
      ) -> Double {
        let s = match start {
          Some(v) => v
          None => 0.0
        }
        let e = match end {
          Some(v) => v
          None => 0.0
        }
        let inner = cb - s - e - ms - me
        if inner > 0.0 {
          inner
        } else {
          0.0
        }
      }
      let avail_w = axis_avail(
        area.width,
        left,
        right,
        margin.left,
        margin.right,
      )
      let avail_h = axis_avail(
        area.height,
        top,
        bottom,
        margin.top,
        margin.bottom,
      )
      let known_w0 = inset_resolve(child_style.width, Some(area.width))
      let known_h0 = inset_resolve(child_style.height, Some(area.height))
      let known_w1 = match known_w0 {
        Some(v) => Some(v)
        None => child_style.intrinsic_width
      }
      let known_h1 = match known_h0 {
        Some(v) => Some(v)
        None => child_style.intrinsic_height
      }
      let (known_w2, known_h2) = size_apply_aspect_ratio(
        known_w1,
        known_h1,
        child_style.aspect_ratio,
      )
      // Shrink-to-fit lite: size Auto and at most one inset on that axis. Both
      // insets set → oof_scaffold_place stretch path.
      let needs_measure_w = match (left, right, known_w2) {
        (_, _, Some(_)) => false
        (Some(_), Some(_), None) => false
        _ => true
      }
      let needs_measure_h = match (top, bottom, known_h2) {
        (_, _, Some(_)) => false
        (Some(_), Some(_), None) => false
        _ => true
      }
      let (known_w, known_h) = if needs_measure_w || needs_measure_h {
        let measured = tree.compute_child_layout(
          cand.node,
          LayoutInput::compute_size(
            SizeSpace::definite(width=avail_w, height=avail_h),
          ),
          measure,
        )
        let mw = match known_w2 {
          Some(v) => Some(v)
          None =>
            if needs_measure_w {
              let v = measured.width
              Some(if v > avail_w && avail_w > 0.0 { avail_w } else { v })
            } else {
              None
            }
        }
        let mh = match known_h2 {
          Some(v) => Some(v)
          None =>
            if needs_measure_h {
              let v = measured.height
              Some(if v > avail_h && avail_h > 0.0 { avail_h } else { v })
            } else {
              None
            }
        }
        size_apply_aspect_ratio(mw, mh, child_style.aspect_ratio)
      } else {
        (known_w2, known_h2)
      }
      let (x0, y, w, h) = oof_scaffold_place(
        area, cand, inset, margin, known_w, known_h,
      )
      let x = oof_float_avoid_x(x0, w, cand.avoid_left, cand.avoid_right)
      // Full place: lay out OOF subtree under the resolved border box.
      let _ = tree.compute_child_layout(
        cand.node,
        LayoutInput::perform_layout_known(
          SizeSpace::definite(width=w, height=h),
          Some(w),
          Some(h),
        ),
        measure,
      )
      let oof_clip : ClipRect? = if layout_style_clips(child_style) {
        Some({ x: 0.0, y: 0.0, w, h, })
      } else {
        None
      }
      // Re-stamp CB-relative position (child PerformLayout writes local 0,0).
      tree.set_unrounded_layout(cand.node, {
        order: 0U,
        z_index: child_style.z_index,
        x,
        y,
        width: w,
        height: h,
        clip: oof_clip,
      })
    } else {
      unclaimed.push(cand)
    }
  }
  tree.set_hoisted(node, hoisted)
  output.with_oof(unclaimed)
}

///|
/// Central child layout dispatch (taffy `View::compute_child_layout` + cache).
/// Container algorithms are stubs; leaves call `measure`.
pub fn LayoutTree::compute_child_layout(
  self : LayoutTree,
  node : NodeId,
  inputs : LayoutInput,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> LayoutOutput {
  if inputs.run_mode == PerformHiddenLayout {
    return compute_hidden_layout(self, node, measure)
  }
  match self.cache_get(node, inputs) {
    Some(hit) => {
      if inputs.run_mode == PerformLayout {
        self.require(node).last = Some((inputs, hit))
      }
      return hit
    }
    None => ()
  }
  if inputs.run_mode == PerformLayout {
    self.compute_count += 1
  }
  let style = self.require(node).style
  let has_children = self.require(node).children.length() > 0
  let output = match (style.display, has_children) {
    (DisplayNone, _) => compute_hidden_layout(self, node, measure)
    (Block, true) => compute_block_layout_stub(self, node, inputs, measure)
    (FlowRoot, true) => compute_block_layout_stub(self, node, inputs, measure)
    (Flex, true) => compute_flexbox_layout(self, node, inputs, measure)
    (Grid, true) => compute_grid_layout(self, node, inputs)
    (Table, _) => compute_table_layout(self, node, inputs, measure)
    (TableRow, true) => compute_table_row_layout(self, node, inputs, measure)
    (TableCell, true) => compute_block_layout_stub(self, node, inputs, measure)
    (TableCaption, true) =>
      compute_block_layout_stub(self, node, inputs, measure)
    (TableHeaderGroup, true) =>
      compute_block_layout_stub(self, node, inputs, measure)
    (TableRowGroup, true) =>
      compute_block_layout_stub(self, node, inputs, measure)
    (TableFooterGroup, true) =>
      compute_block_layout_stub(self, node, inputs, measure)
    // table-column / colgroup: no principal box (width consumed by table_compute).
    (TableColumn, _) => compute_hidden_layout(self, node, measure)
    (TableColumnGroup, _) => compute_hidden_layout(self, node, measure)
    (_, false) => {
      let n = self.require(node)
      let out = measure(inputs, node, n.context, n.style)
      self.record_measured(node, inputs, out)
      out
    }
  }
  let output = if inputs.run_mode == PerformLayout {
    compute_oof_layout_stub(self, node, output, measure)
  } else {
    output
  }
  self.cache_store(node, inputs, output)
  if inputs.run_mode == PerformLayout {
    self.require(node).last = Some((inputs, output))
    // Write a simple unrounded box for leaves / stubs so callers can read frames.
    if !has_children || (style.display != Flex && style.display != DisplayNone) {
      let stub_style = self.require(node).style
      let stub_clip : ClipRect? = if layout_style_clips(stub_style) {
        Some({ x: 0.0, y: 0.0, w: output.width, h: output.height, })
      } else {
        None
      }
      self.set_unrounded_layout(node, {
        order: 0U,
        z_index: stub_style.z_index,
        x: 0.0,
        y: 0.0,
        width: output.width,
        height: output.height,
        clip: stub_clip,
      })
    }
  }
  output
}

///|
fn clips_both_axes(style : LayoutStyle) -> Bool {
  style.overflow_x != Visible && style.overflow_y != Visible
}

///|
fn same_clipped(a : LayoutOutput, b : LayoutOutput) -> Bool {
  a.width == b.width &&
  a.height == b.height &&
  a.oof_candidates == b.oof_candidates
}

///|
/// Relayout dirty boundaries with frozen last inputs; return tags that stood.
pub fn LayoutTree::relayout_boundaries(
  self : LayoutTree,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Array[UInt32] {
  let relaid : Array[UInt32] = []
  if self.dirty_boundaries.is_empty() {
    return relaid
  }
  for ;; {
    match self.dirty_boundaries.pop() {
      None => break
      Some(node) => {
        self.require(node).queued = false
        let parent = self.require(node).parent
        if !self.is_boundary(node) {
          match parent {
            Some(p) => self.mark_dirty(p)
            None => ()
          }
          continue
        }
        let last = self.require(node).last
        match last {
          None =>
            abort("LayoutTree::relayout_boundaries: boundary without last")
          Some(pair) => {
            let (input, before) = pair
            // Child compute as a sub-root writes location 0,0; keep the
            // parent-relative frame when the boundary's output stands.
            let prev_box = self.unrounded_layout(node)
            let prev_overflow = self.require(node).overflow
            let style = self.require(node).style
            let after = self.compute_child_layout(node, input, measure)
            let stands = after == before ||
              (clips_both_axes(style) && same_clipped(after, before))
            if stands {
              if clips_both_axes(style) &&
                prev_overflow != self.require(node).overflow {
                self.mark_stale(node)
              }
              self.set_unrounded_layout(node, {
                order: prev_box.order,
                z_index: prev_box.z_index,
                x: prev_box.x,
                y: prev_box.y,
                width: after.width,
                height: after.height,
                clip: prev_box.clip,
              })
              match self.require(node).tag {
                Some(tag) => relaid.push(tag)
                None => ()
              }
            } else {
              match parent {
                Some(p) => self.mark_dirty(p)
                None => ()
              }
            }
          }
        }
      }
    }
  }
  relaid
}

///|
/// Root layout entry (taffy `compute_layout_with_measure` / `compute_root_layout`).
///
/// **Stubbed containers:** flex/grid/block compute are TODO. Leaf roots run
/// `measure` and store unrounded size. For full flex trees prefer the façade
/// [`measure`] / [`measure_with`] on [`FlexNode`] until taffy algorithms port.
pub fn LayoutTree::compute_layout_with_measure(
  self : LayoutTree,
  root : NodeId,
  available : SizeSpace,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> LayoutOutput {
  // TODO(taffy): compute_root_layout — full tree walk with known dimensions.
  // Minimal entry: treat available definite sizes as the root input and
  // dispatch through compute_child_layout (leaf measure / container stubs).
  let inputs = LayoutInput::perform_layout(available)
  let output = self.compute_child_layout(root, inputs, measure)
  // If available is definite and container stub returned zeros, still seed
  // root unrounded from available so mount paths have a box.
  match (available.width, available.height, output.width, output.height) {
    (Definite(w), Definite(h), 0.0, 0.0) =>
      // Do not reseed DisplayNone / hidden roots (taffy compute_hidden_layout).
      if self.child_count(root) > 0 &&
        self.require(root).style.display != DisplayNone {
        let seeded = LayoutOutput::new(width=w, height=h)
        let root_style = self.require(root).style
        let root_clip : ClipRect? = if layout_style_clips(root_style) {
          Some({ x: 0.0, y: 0.0, w, h, })
        } else {
          None
        }
        self.set_unrounded_layout(root, {
          order: 0U,
          z_index: root_style.z_index,
          x: 0.0,
          y: 0.0,
          width: w,
          height: h,
          clip: root_clip,
        })
        self.require(root).last = Some((inputs, seeded))
        seeded
      } else {
        output
      }
    _ => output
  }
}

///|
/// Convenience: leaf measure from [`LeafContext`] text length × 8pt height 16 —
/// host should pass a real measurer. Bridges toward façade `measure_with`.
pub fn default_leaf_measure(
  input : LayoutInput,
  _node : NodeId,
  context : LeafContext?,
  style : LayoutStyle,
) -> LayoutOutput {
  let parent_w = flex_available_definite(input.available.width)
  let parent_h = flex_available_definite(input.available.height)
  // Replaced / aspect: prefer style+intrinsic+aspect when either axis resolves.
  let (sw, sh) = style_sized_axes(style, parent_w, parent_h)
  let (stub_w, stub_h) = style_content_size_stub(
    style,
    input.available.width,
    input.available.height,
  )
  let styled_w = match sw {
    Some(v) => Some(v)
    None => stub_w
  }
  let styled_h = match sh {
    Some(v) => Some(v)
    None => stub_h
  }
  match (styled_w, styled_h) {
    (Some(w), Some(h)) => return LayoutOutput::new(width=w, height=h)
    _ => ()
  }
  let (tw0, th0) = match (style.width, style.height) {
    (Length(w), Length(h)) => (w, h)
    (Length(w), _) => (w, 16.0)
    (_, Length(h)) => {
      let text_w = match context {
        Some(c) => c.text.length().to_double() * 8.0
        None => 0.0
      }
      (text_w, h)
    }
    (_, _) =>
      match context {
        Some(c) => (c.text.length().to_double() * 8.0, 16.0)
        None => (0.0, 0.0)
      }
  }
  let tw1 = match styled_w {
    Some(v) => v
    None => tw0
  }
  let th1 = match styled_h {
    Some(v) => v
    None => th0
  }
  let (tw, th) = size_apply_aspect_ratio(
    Some(tw1),
    Some(th1),
    style.aspect_ratio,
  )
  LayoutOutput::new(
    width=match tw {
      Some(v) => v
      None => tw1
    },
    height=match th {
      Some(v) => v
      None => th1
    },
  )
}
