/// - **Overlay**: raii-async — Slab-allocated `LayoutTree` with dirty relayout boundaries, 8-slot leaf measure caching, and scrollport/sticky queries.

///|
/// Marks a node as a sticky scrollport (Scroll / root list lite).
#derive(Eq, Debug)
pub(all) struct ScrollPortInfo {
  horizontal : Bool
}

///|
/// One node in the layout tree slab. Context is concrete [`LeafContext`].
pub(all) struct LayoutNode {
  mut style : LayoutStyle
  mut parent : NodeId?
  mut children : Array[NodeId]
  mut cache : LayoutCache
  mut unrounded : LayoutBox
  mut detailed : DetailedLayoutInfo
  mut context : LeafContext?
  /// Core view key/tag ([`LayoutTree::set_tag`]).
  mut tag : UInt32?
  /// Last full-layout `(input, output)` for boundary relayout.
  mut last : (LayoutInput, LayoutOutput)?
  mut queued : Bool
  mut holder : Bool
  mut unstyled : Bool
  mut stale : Bool
  /// Leaf measure history since cache clear; `None` once over [`MEASURED`].
  mut measured : Array[(LayoutInput, LayoutOutput)]?
  /// Descendants' hit extent outside this node's bounds ([`LayoutTree::update_overflow`]).
  mut overflow : Rect?
  /// Out-of-flow children claimed by this containing block (scaffold).
  mut hoisted : Array[NodeId]
  /// Sticky travel range when `style.position` is Sticky (lite).
  mut sticky_range : ViewStickyRange?
  /// When set, this node is a sticky scrollport (scroller-walk target).
  mut scrollport : ScrollPortInfo?
  /// Consumer-neutral semantic flags (scrollport & page-walk boundary).
  mut flags : NodeFlags
  /// Child paint order within this node's stacking context (lite).
  mut paint_order : Array[NodeId]
}

///|
let empty_node_id_arr : Array[NodeId] = []

///|
let empty_measured_arr : Array[(LayoutInput, LayoutOutput)] = []

///|
let default_layout_box_singleton : LayoutBox = LayoutBox::new()

///|
let default_node_flags_singleton : NodeFlags = NodeFlags::default()

///|
fn LayoutNode::new(style : LayoutStyle, context : LeafContext?) -> LayoutNode {
  {
    style,
    parent: None,
    children: empty_node_id_arr,
    cache: LayoutCache::new(),
    unrounded: default_layout_box_singleton,
    detailed: DetailedNone,
    context,
    tag: None,
    last: None,
    queued: false,
    holder: false,
    unstyled: false,
    stale: true,
    measured: Some(empty_measured_arr),
    overflow: None,
    hoisted: empty_node_id_arr,
    sticky_range: None,
    scrollport: None,
    flags: default_node_flags_singleton,
    paint_order: empty_node_id_arr,
  }
}

///|
fn LayoutNode::clear_cache(self : LayoutNode) -> Unit {
  self.cache.clear()
  self.measured = Some(empty_measured_arr)
}

///|
/// host-layout layout tree: slab of nodes + dirty relayout boundaries.
///
/// Differs from TaffyTree (see Rust module docs): dirty always walks to root
/// or the first boundary; holders laid out through; leaf `measures_as_before`;
/// no hoisted children / no rounding pass.
pub(all) struct LayoutTree {
  mut nodes : Array[LayoutNode?]
  mut free : Array[Int32]
  mut dirty_boundaries : Array[NodeId]
  mut compute_count : Int32
  mut calc_resolver : ((Int32, Double) -> Double)?
}

///|
/// `LayoutTree::with_capacity` layout helper.
pub fn LayoutTree::with_capacity(capacity : Int32) -> LayoutTree {
  let nodes : Array[LayoutNode?] = if capacity > 0 {
    Array(capacity~)
  } else {
    []
  }
  {
    nodes,
    free: [],
    dirty_boundaries: [],
    compute_count: 0,
    calc_resolver: None,
  }
}

///|
/// `LayoutTree::new` layout helper.
pub fn LayoutTree::new() -> LayoutTree {
  LayoutTree::with_capacity(0)
}

///|
fn LayoutTree::insert_node(self : LayoutTree, node : LayoutNode) -> NodeId {
  match self.free.pop() {
    Some(index) => {
      self.nodes[index] = Some(node)
      NodeId::from_index(index)
    }
    None => {
      let index = self.nodes.length()
      self.nodes.push(Some(node))
      NodeId::from_index(index)
    }
  }
}

///|
fn LayoutTree::require(self : LayoutTree, node : NodeId) -> LayoutNode {
  match self.nodes[node.key()] {
    Some(n) => n
    None => abort("LayoutTree: dangling NodeId \{node.key()}")
  }
}

///|
/// A new detached leaf.
pub fn LayoutTree::new_leaf(self : LayoutTree, style : LayoutStyle) -> NodeId {
  self.insert_node(LayoutNode::new(style, None))
}

///|
/// A new detached leaf measured with `context`.
pub fn LayoutTree::new_leaf_with_context(
  self : LayoutTree,
  style : LayoutStyle,
  context : LeafContext,
) -> NodeId {
  self.insert_node(LayoutNode::new(style, Some(context)))
}

///|
/// A new detached node holding `children` (must be detached).
pub fn LayoutTree::new_with_children(
  self : LayoutTree,
  style : LayoutStyle,
  children : ArrayView[NodeId],
) -> NodeId {
  let id = self.insert_node(LayoutNode::new(style, None))
  let arr = children.to_owned()
  for child in arr {
    self.require(child).parent = Some(id)
  }
  self.require(id).children = arr
  id
}

///|
/// `LayoutTree::set_tag` layout helper.
pub fn LayoutTree::set_tag(
  self : LayoutTree,
  node : NodeId,
  tag : UInt32,
) -> Unit {
  self.require(node).tag = Some(tag)
}

///|
fn LayoutTree::collect_subtree_ids(
  self : LayoutTree,
  root : NodeId,
  out : Map[NodeId, Bool],
) -> Unit {
  let stack : Array[NodeId] = [root]
  while stack.pop() is Some(cur) {
    out[cur] = true
    for k in self.require(cur).children {
      stack.push(k)
    }
  }
}

///|
fn LayoutTree::purge_hoisted_in_ancestors(
  self : LayoutTree,
  start_ancestor : NodeId,
  detached_roots : ArrayView[NodeId],
) -> Unit {
  if detached_roots.is_empty() {
    return
  }
  let mut any_hoisted = false
  let mut scan : NodeId? = Some(start_ancestor)
  while scan is Some(cur) {
    let anc = self.require(cur)
    if !anc.hoisted.is_empty() {
      any_hoisted = true
      break
    }
    scan = anc.parent
  }
  if !any_hoisted {
    return
  }
  if detached_roots.length() == 1 &&
    self.require(detached_roots[0]).children.is_empty() {
    let target = detached_roots[0]
    let mut at : NodeId? = Some(start_ancestor)
    while at is Some(cur) {
      let anc = self.require(cur)
      if !anc.hoisted.is_empty() {
        let before = anc.hoisted.length()
        anc.hoisted.retain(fn(h) { !(h == target) })
        if anc.hoisted.length() != before {
          if anc.hoisted.is_empty() {
            anc.hoisted = empty_node_id_arr
          }
          self.mark_dirty(cur)
        }
      }
      at = anc.parent
    }
    return
  }
  let detached : Map[NodeId, Bool] = Map([])
  for r in detached_roots {
    self.collect_subtree_ids(r, detached)
  }
  let mut at : NodeId? = Some(start_ancestor)
  while at is Some(cur) {
    let anc = self.require(cur)
    if !anc.hoisted.is_empty() {
      let before = anc.hoisted.length()
      anc.hoisted.retain(fn(h) { !detached.contains(h) })
      if anc.hoisted.length() != before {
        if anc.hoisted.is_empty() {
          anc.hoisted = empty_node_id_arr
        }
        self.mark_dirty(cur)
      }
    }
    at = anc.parent
  }
}

///|
/// Frees `node`, detaching it from its parent; children are left parentless.
pub fn LayoutTree::remove(self : LayoutTree, node : NodeId) -> Unit {
  let n = self.require(node)
  match n.parent {
    Some(parent) => {
      let p = self.require(parent)
      if !p.children.is_empty() {
        p.children.retain(fn(c) { !(c == node) })
      }
      if !p.paint_order.is_empty() {
        p.paint_order.retain(fn(c) { !(c == node) })
        if p.paint_order.is_empty() {
          p.paint_order = empty_node_id_arr
        }
      }
      self.purge_hoisted_in_ancestors(parent, [node])
      self.mark_dirty(parent)
    }
    None => ()
  }
  if n.queued {
    self.dirty_boundaries.retain(fn(b) { !(b == node) })
  }
  let children = n.children
  self.nodes[node.key()] = None
  self.free.push(node.key())
  for child in children {
    self.require(child).parent = None
  }
}

///|
/// `LayoutTree::style` layout helper.
pub fn LayoutTree::style(self : LayoutTree, node : NodeId) -> LayoutStyle {
  self.require(node).style
}

///|
/// Mark `node` as a JSX holder: unstyled + one child ⇒ laid out through.
pub fn LayoutTree::set_holder(self : LayoutTree, node : NodeId) -> Unit {
  let n = self.require(node)
  if n.holder {
    return
  }
  n.holder = true
  n.unstyled = layout_style_is_unstyled(n.style)
  n.clear_cache()
  match n.parent {
    Some(parent) => self.mark_dirty(parent)
    None => ()
  }
}

///|
fn LayoutTree::through(self : LayoutTree, node : NodeId) -> Bool {
  let n = self.require(node)
  n.holder && n.unstyled && n.children.length() == 1
}

///|
/// What is laid out in `node`'s place (skip through holders).
pub fn LayoutTree::laid_out(self : LayoutTree, node : NodeId) -> NodeId {
  let mut at = node
  while self.through(at) {
    at = self.require(at).children[0]
  }
  at
}

///|
fn LayoutTree::layout_parent(self : LayoutTree, node : NodeId) -> NodeId? {
  match self.require(node).parent {
    None => None
    Some(p0) => {
      let mut parent = p0
      while self.through(parent) {
        match self.require(parent).parent {
          None => return None
          Some(p) => parent = p
        }
      }
      Some(parent)
    }
  }
}

///|
/// `LayoutTree::set_style` layout helper.
pub fn LayoutTree::set_style(
  self : LayoutTree,
  node : NodeId,
  style : LayoutStyle,
) -> Unit {
  let n = self.require(node)
  if n.style == style {
    return
  }
  self.mark_stale(node)
  if n.holder {
    n.unstyled = layout_style_is_unstyled(style)
  }
  n.style = style
  n.clear_cache()
  match n.parent {
    Some(parent) => self.mark_dirty(parent)
    None => ()
  }
}

///|
/// `LayoutTree::set_node_context` layout helper.
pub fn LayoutTree::set_node_context(
  self : LayoutTree,
  node : NodeId,
  context : LeafContext?,
) -> Unit {
  self.require(node).context = context
  self.mark_dirty(node)
}

///|
/// Updates `node`'s leaf context without invalidating its cache or `measured`
/// history so `mark_content_dirty` can check `measures_as_before`.
pub fn LayoutTree::update_context_only(
  self : LayoutTree,
  node : NodeId,
  context : LeafContext?,
) -> Unit {
  self.require(node).context = context
}

///|
/// Content-only dirtying (`measures_as_before`):
/// if every cached measure input still produces the same output, only marks
/// `node` stale (no ancestor relayout) and returns `false`. Otherwise calls
/// `mark_dirty(node)` and returns `true`.
pub fn LayoutTree::mark_content_dirty(
  self : LayoutTree,
  node : NodeId,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Bool {
  if self.measures_as_before(node, measure) {
    self.mark_stale(node)
    false
  } else {
    self.mark_dirty(node)
    true
  }
}

///|
/// `LayoutTree::reset_compute_count` layout helper.
pub fn LayoutTree::reset_compute_count(self : LayoutTree) -> Unit {
  self.compute_count = 0
}

///|
/// `LayoutTree::compute_count` layout helper.
pub fn LayoutTree::compute_count(self : LayoutTree) -> Int32 {
  self.compute_count
}

///|
/// `LayoutTree::get_node_context` layout helper.
pub fn LayoutTree::get_node_context(
  self : LayoutTree,
  node : NodeId,
) -> LeafContext? {
  self.require(node).context
}

///|
/// `LayoutTree::parent` layout helper.
pub fn LayoutTree::parent(self : LayoutTree, node : NodeId) -> NodeId? {
  self.require(node).parent
}

///|
/// `LayoutTree::children` layout helper.
pub fn LayoutTree::children(self : LayoutTree, node : NodeId) -> Array[NodeId] {
  self.require(node).children
}

///|
/// `LayoutTree::add_child` layout helper.
pub fn LayoutTree::add_child(
  self : LayoutTree,
  parent : NodeId,
  child : NodeId,
) -> Unit {
  let index = self.require(parent).children.length()
  self.insert_child_at_index(parent, index, child)
}

///|
/// `LayoutTree::insert_child_at_index` layout helper.
pub fn LayoutTree::insert_child_at_index(
  self : LayoutTree,
  parent : NodeId,
  index : Int32,
  child : NodeId,
) -> Unit {
  match self.require(child).parent {
    Some(old_parent) => self.remove_child(old_parent, child)
    None => ()
  }
  self.require(child).parent = Some(parent)
  let p = self.require(parent)
  if p.children.is_empty() {
    p.children = [child]
  } else {
    let idx = if index > p.children.length() {
      p.children.length()
    } else {
      index
    }
    p.children.insert(idx, child)
  }
  self.mark_dirty(parent)
  self.mark_stale(child)
}

///|
/// `LayoutTree::remove_child` layout helper.
pub fn LayoutTree::remove_child(
  self : LayoutTree,
  parent : NodeId,
  child : NodeId,
) -> Unit {
  let p = self.require(parent)
  if !p.children.is_empty() {
    p.children.retain(fn(c) { !(c == child) })
  }
  if !p.paint_order.is_empty() {
    p.paint_order.retain(fn(c) { !(c == child) })
    if p.paint_order.is_empty() {
      p.paint_order = empty_node_id_arr
    }
  }
  self.purge_hoisted_in_ancestors(parent, [child])
  self.require(child).parent = None
  self.mark_dirty(parent)
}

///|
/// Replace `parent`'s children (detached nodes). Marks dirty.
pub fn LayoutTree::set_children(
  self : LayoutTree,
  parent : NodeId,
  children : ArrayView[NodeId],
) -> Unit {
  let p = self.require(parent)
  let old = p.children
  let arr = children.to_owned()
  if !old.is_empty() {
    if arr.is_empty() {
      if !p.paint_order.is_empty() {
        p.paint_order = empty_node_id_arr
      }
      self.purge_hoisted_in_ancestors(parent, old)
    } else {
      let removed : Array[NodeId] = []
      if arr.length() <= 8 {
        for c in old {
          if !arr.contains(c) {
            removed.push(c)
          }
        }
      } else {
        let keep : Map[NodeId, Bool] = Map([])
        for c in arr {
          keep[c] = true
        }
        for c in old {
          if !keep.contains(c) {
            removed.push(c)
          }
        }
      }
      if !removed.is_empty() {
        if !p.paint_order.is_empty() {
          if removed.length() <= 8 {
            p.paint_order.retain(fn(id) { !removed.contains(id) })
          } else {
            let rem_map : Map[NodeId, Bool] = Map([])
            for r in removed {
              rem_map[r] = true
            }
            p.paint_order.retain(fn(id) { !rem_map.contains(id) })
          }
          if p.paint_order.is_empty() {
            p.paint_order = empty_node_id_arr
          }
        }
        self.purge_hoisted_in_ancestors(parent, removed)
      }
    }
  }
  for c in old {
    self.require(c).parent = None
    self.mark_stale(c)
  }
  for c in arr {
    match self.require(c).parent {
      Some(old_parent) if old_parent != parent =>
        self.remove_child(old_parent, c)
      _ => ()
    }
    self.require(c).parent = Some(parent)
    self.mark_stale(c)
  }
  self.require(parent).children = if arr.is_empty() {
    empty_node_id_arr
  } else {
    arr
  }
  self.mark_dirty(parent)
}

///|
/// Clear caches up to root or the first boundary (queued). Always marks stale.
pub fn LayoutTree::mark_dirty(self : LayoutTree, node : NodeId) -> Unit {
  self.mark_stale(node)
  let mut at : NodeId? = Some(node)
  for ;; {
    match at {
      None => return
      Some(n) => {
        self.require(n).clear_cache()
        if self.is_boundary(n) {
          let entry = self.require(n)
          if !entry.queued {
            entry.queued = true
            self.dirty_boundaries.push(n)
          }
          return
        }
        at = self.require(n).parent
      }
    }
  }
}

///|
fn LayoutTree::set_unrounded(
  self : LayoutTree,
  node : NodeId,
  layout : LayoutBox,
) -> Unit {
  let n = self.require(node)
  if n.unrounded != layout {
    n.unrounded = layout
    self.mark_stale(node)
  }
}

///|
/// `LayoutTree::mark_stale` layout helper.
pub fn LayoutTree::mark_stale(self : LayoutTree, node : NodeId) -> Unit {
  let mut at : NodeId? = Some(node)
  for ;; {
    match at {
      None => return
      Some(n) => {
        let entry = self.require(n)
        entry.stale = true
        at = entry.parent
      }
    }
  }
}

///|
/// `LayoutTree::stale` layout helper.
pub fn LayoutTree::stale(self : LayoutTree, node : NodeId) -> Bool {
  self.require(node).stale
}

///|
/// `LayoutTree::emitted` layout helper.
pub fn LayoutTree::emitted(self : LayoutTree, node : NodeId) -> Unit {
  self.require(node).stale = false
}

///|
fn is_px_or_pct(d : Dimension) -> Bool {
  match d {
    Length(_) | Percent(_) => true
    _ => false
  }
}

///|
fn is_auto_or_px(d : Dimension) -> Bool {
  match d {
    Auto | Length(_) => true
    _ => false
  }
}

///|
/// Reports whether an absolutely positioned box's size and placement follow
/// from its own style alone.
fn placed_by_insets(style : LayoutStyle) -> Bool {
  let ins = style.inset
  style.width.is_fixed_length() &&
  style.height.is_fixed_length() &&
  style.aspect_ratio is None &&
  (is_px_or_pct(ins.left) || is_px_or_pct(ins.right)) &&
  (is_px_or_pct(ins.top) || is_px_or_pct(ins.bottom)) &&
  is_auto_or_px(style.min_width) &&
  is_auto_or_px(style.min_height) &&
  is_auto_or_px(style.max_width) &&
  is_auto_or_px(style.max_height)
}

///|
/// Relayout boundary check: either a fixed-size non-shrinking flex item or an
/// `Absolute` box placed by insets.
fn LayoutTree::is_boundary(self : LayoutTree, node : NodeId) -> Bool {
  let n = self.require(node)
  if n.last is None {
    return false
  }
  let style = n.style
  if style.position == Absolute {
    return style.display != DisplayNone && placed_by_insets(style)
  }
  match self.layout_parent(node) {
    None => false
    Some(parent_id) => {
      let parent = self.require(parent_id).style
      let baseline_self = match style.align_self {
        Some(a) => a.is_baseline()
        None => false
      }
      parent.display == Flex &&
      style.display != DisplayNone &&
      style.position == Relative &&
      style.width.is_fixed_length() &&
      style.height.is_fixed_length() &&
      style.flex_shrink == 0.0 &&
      style.flex_basis == Auto &&
      !parent.align_items.is_baseline() &&
      !baseline_self
    }
  }
}

///|
/// Whether leaf `node` still measures as every stored input (caller dirties if false).
pub fn LayoutTree::measures_as_before(
  self : LayoutTree,
  node : NodeId,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Bool {
  let n = self.require(node)
  match n.measured {
    None => false
    Some(measured) => {
      for pair in measured {
        let (input, output) = pair
        let again = measure(input, node, n.context, n.style)
        if again != output {
          return false
        }
      }
      true
    }
  }
}

///|
/// `LayoutTree::dirty` layout helper.
pub fn LayoutTree::dirty(self : LayoutTree, node : NodeId) -> Bool {
  self.require(node).cache.is_empty()
}

///|
/// `LayoutTree::unrounded_layout` layout helper.
pub fn LayoutTree::unrounded_layout(
  self : LayoutTree,
  node : NodeId,
) -> LayoutBox {
  self.require(node).unrounded
}

///|
/// `LayoutTree::detailed` layout helper.
pub fn LayoutTree::detailed(
  self : LayoutTree,
  node : NodeId,
) -> DetailedLayoutInfo {
  self.require(node).detailed
}

///|
/// `LayoutTree::set_detailed` layout helper.
pub fn LayoutTree::set_detailed(
  self : LayoutTree,
  node : NodeId,
  detailed : DetailedLayoutInfo,
) -> Unit {
  self.require(node).detailed = detailed
}

///|
/// `LayoutTree::is_holder` layout helper.
pub fn LayoutTree::is_holder(self : LayoutTree, node : NodeId) -> Bool {
  self.require(node).holder
}

///|
/// `LayoutTree::dirty_boundary_count` layout helper.
pub fn LayoutTree::dirty_boundary_count(self : LayoutTree) -> Int32 {
  self.dirty_boundaries.length()
}

///|
/// `LayoutTree::hoisted` layout helper.
pub fn LayoutTree::hoisted(self : LayoutTree, node : NodeId) -> Array[NodeId] {
  self.require(node).hoisted
}

///|
/// `LayoutTree::clear_hoisted` layout helper.
pub fn LayoutTree::clear_hoisted(self : LayoutTree, node : NodeId) -> Unit {
  self.require(node).hoisted = []
}

///|
/// `LayoutTree::set_hoisted` layout helper.
pub fn LayoutTree::set_hoisted(
  self : LayoutTree,
  node : NodeId,
  kids : ArrayView[NodeId],
) -> Unit {
  self.require(node).hoisted = kids.to_owned()
}

///|
/// `LayoutTree::sticky_range` layout helper.
pub fn LayoutTree::sticky_range(
  self : LayoutTree,
  node : NodeId,
) -> ViewStickyRange? {
  self.require(node).sticky_range
}

///|
/// `LayoutTree::set_sticky_range` layout helper.
pub fn LayoutTree::set_sticky_range(
  self : LayoutTree,
  node : NodeId,
  range : ViewStickyRange?,
) -> Unit {
  self.require(node).sticky_range = range
}

///|

///|
/// Mark `node` as an explicit sticky scrollport along the vertical or horizontal axis.
pub fn LayoutTree::set_scrollport(
  self : LayoutTree,
  node : NodeId,
  horizontal : Bool,
) -> Unit {
  let n = self.require(node)
  n.scrollport = Some({ horizontal, })
  n.flags = { ..n.flags, is_scrollport: true, }
}

///|
/// Set consumer-neutral `NodeFlags` on `node` (scrollport & page-walk boundary).
pub fn LayoutTree::set_flags(
  self : LayoutTree,
  node : NodeId,
  flags : NodeFlags,
) -> Unit {
  self.require(node).flags = flags
}

///|
/// Return the `NodeFlags` currently set on `node`.
pub fn LayoutTree::flags(self : LayoutTree, node : NodeId) -> NodeFlags {
  self.require(node).flags
}

///|
/// Clear any scrollport annotation on `node`.
pub fn LayoutTree::clear_scrollport(self : LayoutTree, node : NodeId) -> Unit {
  let n = self.require(node)
  n.scrollport = None
  n.flags = { ..n.flags, is_scrollport: false, }
}

///|
/// `LayoutTree::scrollport` layout helper.
pub fn LayoutTree::scrollport(
  self : LayoutTree,
  node : NodeId,
) -> ScrollPortInfo? {
  self.require(node).scrollport
}

///|
/// Walk parents for the nearest scrollport (Rust `sticky_scroller`). `None` at
/// root / no scrollport. Does not treat the tree root itself as a scroller.
pub fn LayoutTree::sticky_scroller(
  self : LayoutTree,
  node : NodeId,
) -> (NodeId, Bool)? {
  match self.parent(node) {
    None => None
    Some(start) => {
      let mut k : NodeId? = Some(start)
      while k is Some(cur) {
        let n = self.require(cur)
        match n.scrollport {
          Some(sp) => return Some((cur, sp.horizontal))
          None =>
            // Kind::Scroll auto-detect (Rust sticky_scroller Kind::Scroll).
            // Horizontal defaults false until ScrollPortInfo / ScrollConfig lands.
            if n.flags.is_scrollport {
              return Some((cur, false))
            } else {
              k = self.parent(cur)
            }
        }
      }
      None
    }
  }
}

///|
/// Content-coordinate offset of `node` inside `view` along the scrollport axis
/// (Rust `offset_in`): sum unrounded origins on the walk up to `view`.
pub fn LayoutTree::sticky_offset_in_tree(
  self : LayoutTree,
  node : NodeId,
  view : NodeId,
  horizontal : Bool,
) -> Double? {
  let origins : Array[Double] = []
  let mut k = node
  while k != view {
    let lay = self.unrounded_layout(k)
    let o = if horizontal { lay.x } else { lay.y }
    origins.push(o)
    match self.parent(k) {
      None => return None
      Some(p) => k = p
    }
  }
  sticky_offset_in(origins)
}

///|
/// Parent content-box end along the axis, in `view` content coords (sticky
/// bound lite). Uses unrounded border box minus padding on the trailing edge.
pub fn LayoutTree::sticky_parent_bound(
  self : LayoutTree,
  sticky : NodeId,
  view : NodeId,
  horizontal : Bool,
) -> Double? {
  match self.parent(sticky) {
    None => None
    Some(parent) => {
      let at_parent = self.sticky_offset_in_tree(parent, view, horizontal)
      match at_parent {
        None => None
        Some(at_p) => {
          let play = self.unrounded_layout(parent)
          let pad = self.require(parent).style.padding
          let end = if horizontal {
            play.width - pad.right
          } else {
            play.height - pad.bottom
          }
          Some(at_p + end)
        }
      }
    }
  }
}

///|
/// Full sticky range against the real scrollport (no animated offset).
/// Returns `None` when not sticky, no scroller, or offset/bound missing.
pub fn LayoutTree::compute_sticky_range(
  self : LayoutTree,
  node : NodeId,
) -> ViewStickyRange? {
  let style = self.require(node).style
  if !style.position.is_sticky() {
    return None
  }
  match self.sticky_scroller(node) {
    None => None
    Some((view, horizontal)) => {
      let vlay = self.unrounded_layout(view)
      let vstyle = self.require(view).style
      let sp = vstyle.scroll_padding
      let sm = style.scroll_margin
      let (pad_lead, pad_trail) = if horizontal {
        (sp.left, sp.right)
      } else {
        (sp.top, sp.bottom)
      }
      let (mar_lead, mar_trail) = if horizontal {
        (sm.left, sm.right)
      } else {
        (sm.top, sm.bottom)
      }
      // scroll-padding insets the sticky viewing region (CSS scrollport pad).
      let viewport_raw = if horizontal { vlay.width } else { vlay.height }
      let viewport = (viewport_raw - pad_lead - pad_trail).max(0.0)
      match self.sticky_offset_in_tree(node, view, horizontal) {
        None => None
        Some(at) => {
          let lay = self.unrounded_layout(node)
          let size = if horizontal { lay.width } else { lay.height }
          match self.sticky_parent_bound(node, view, horizontal) {
            None => None
            Some(bound) => {
              // Content `at` relative to padded scrollport origin; scroll-margin
              // expands the sticky target (reduces travel / shifts start).
              let at_adj = at - pad_lead + mar_lead
              let bound_adj = bound - pad_lead - mar_trail
              oof_sticky_range(
                node.key(),
                horizontal,
                viewport,
                style.inset,
                at_adj,
                size,
                bound_adj,
              )
            }
          }
        }
      }
    }
  }
}

///|
/// Refresh sticky_range for `node` from scroller-walk (clears when not sticky /
/// no scrollport).
pub fn LayoutTree::refresh_sticky_range(
  self : LayoutTree,
  node : NodeId,
) -> Unit {
  self.set_sticky_range(node, self.compute_sticky_range(node))
}

///|
/// Cached paint order of `node`'s children (empty until refresh).
pub fn LayoutTree::paint_order(
  self : LayoutTree,
  node : NodeId,
) -> Array[NodeId] {
  self.require(node).paint_order
}

///|
/// Recompute paint order for `parent`'s children (block+OOF siblings lite).
pub fn LayoutTree::refresh_paint_order(
  self : LayoutTree,
  parent : NodeId,
) -> Unit {
  let pn = self.require(parent)
  let kids = pn.children
  let order = stack_paint_order_walk(kids, fn(id) { self.style(id) })
  pn.paint_order = order
}
