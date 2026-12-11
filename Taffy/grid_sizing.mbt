/// - **Overlay**: c-procedural — Full CSS Grid Track Sizing Algorithm (§11.4–11.8: intrinsic sizing across span=1 & span>1 items, flex expansion, auto stretch).

///|
/// Full CSS Grid Track Sizing Algorithm (§11.4–11.8) for one axis (`is_inline = true` for columns,
/// `false` for rows). Mutates `axis_tracks` in place.
fn grid_track_sizing_algorithm(
  tree : LayoutTree,
  is_inline : Bool,
  axis_min : Double?,
  axis_max : Double?,
  axis_alignment : AlignContent,
  avail_axis : AvailableSpace,
  inner_w : Double?,
  inner_h : Double?,
  axis_tracks : Array[GridTrack],
  other_tracks : Array[GridTrack],
  items : Array[GridItemState],
  use_base_size : Bool,
  has_baseline_item : Bool,
  measure : (LayoutInput, NodeId, LeafContext?, LayoutStyle) -> LayoutOutput,
) -> Unit {
  let axis_inner = if is_inline { inner_w } else { inner_h }
  let pct_basis = match axis_inner {
    Some(_) => axis_inner
    None => axis_min
  }
  // §11.4 Initialize Track Sizes.
  let mut all_fixed = true
  for trk in axis_tracks {
    let min_v = grid_dim_definite(trk.min_fn, pct_basis)
    trk.base_size = match min_v {
      Some(v) => v
      None => 0.0
    }
    let max_v = grid_dim_definite(trk.max_fn, pct_basis)
    trk.growth_limit = match max_v {
      Some(v) => v
      None => GRID_INF
    }
    if trk.growth_limit < trk.base_size {
      trk.growth_limit = trk.base_size
    }
    trk.resolve_fit_content_limit(axis_inner)
    if !(trk.base_size == trk.growth_limit && min_v is Some(_)) {
      all_fixed = false
    }
  }
  if has_baseline_item && is_inline {
    grid_resolve_item_baselines(tree, items, inner_w, inner_h, measure)
  }
  if all_fixed {
    return
  }
  // §11.5 Resolve Intrinsic Track Sizes: partition non-flex items (sorted by ascending span) + flex items.
  let non_flex_idx : Array[Int32] = Array(capacity=items.length())
  let flex_idx : Array[Int32] = []
  for idx in 0..<items.length() {
    if items[idx].crosses_flex(is_inline) {
      flex_idx.push(idx)
    } else {
      non_flex_idx.push(idx)
    }
  }
  // Insertion sort non_flex_idx by ascending span.
  let mut a = 1
  while a < non_flex_idx.length() {
    let mut b = a
    while b > 0 &&
          items[non_flex_idx[b]].span(is_inline) <
          items[non_flex_idx[b - 1]].span(is_inline) {
      let tmp = non_flex_idx[b - 1]
      non_flex_idx[b - 1] = non_flex_idx[b]
      non_flex_idx[b] = tmp
      b = b - 1
    }
    a = a + 1
  }
  // Process span == 1 non-flex items fast path, then each distinct span > 1 batch, then flex batch.
  let mut nf_pos = 0
  // Span == 1 non-flex fast path.
  if nf_pos < non_flex_idx.length() &&
    items[non_flex_idx[nf_pos]].span(is_inline) == 1 {
    while nf_pos < non_flex_idx.length() &&
          items[non_flex_idx[nf_pos]].span(is_inline) == 1 {
      let item = items[non_flex_idx[nf_pos]]
      let (ts, _) = item.idx_range(is_inline)
      if ts >= 0 && ts < axis_tracks.length() {
        let trk = axis_tracks[ts]
        let style = tree.style(item.node)
        let ov_sc = (if is_inline {
          style.overflow_x
        } else {
          style.overflow_y
        }).is_scroll_container()
        // Base size increase.
        if grid_dim_is_min_content(trk.min_fn) {
          let c = grid_item_min_content_contrib(
            tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
            measure,
          )
          if c > trk.base_size {
            trk.base_size = c
          }
        } else if grid_dim_is_max_content(trk.min_fn) {
          let c = grid_item_max_content_contrib(
            tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
            measure,
          )
          if c > trk.base_size {
            trk.base_size = c
          }
        } else if grid_dim_behaves_as_auto(trk.min_fn, axis_inner) {
          let space = match avail_axis {
            MinContent | MaxContent if !ov_sc => {
              let min_c = grid_item_minimum_contrib(
                tree, item, is_inline, axis_tracks, other_tracks, inner_w, inner_h,
                use_base_size, measure,
              )
              let mc = grid_item_min_content_contrib(
                tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
                measure,
              )
              let lim_mc = match
                grid_dim_definite_limit(trk.max_fn, axis_inner) {
                Some(lim) => if mc > lim { lim } else { mc }
                None => mc
              }
              if lim_mc > min_c {
                lim_mc
              } else {
                min_c
              }
            }
            _ =>
              grid_item_minimum_contrib(
                tree, item, is_inline, axis_tracks, other_tracks, inner_w, inner_h,
                use_base_size, measure,
              )
          }
          if space > trk.base_size {
            trk.base_size = space
          }
        }
        // Growth limit planned increase.
        let planned : Double? = if grid_dim_is_fit_content(trk.max_fn) {
          let max_c = grid_item_max_content_contrib(
            tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
            measure,
          )
          let lim_max = if max_c > trk.fit_content_limit {
            trk.fit_content_limit
          } else {
            max_c
          }
          if !ov_sc && trk.has_intrinsic_sizing() {
            let mc = grid_item_min_content_contrib(
              tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
              measure,
            )
            Some(if mc > lim_max { mc } else { lim_max })
          } else {
            Some(lim_max)
          }
        } else if grid_dim_is_max_content_alike(trk.max_fn) ||
          (grid_dim_uses_percentage(trk.max_fn) && axis_inner is None) {
          Some(
            grid_item_max_content_contrib(
              tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
              measure,
            ),
          )
        } else if grid_dim_is_intrinsic(trk.max_fn) &&
          trk.has_intrinsic_sizing() {
          Some(
            grid_item_min_content_contrib(
              tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
              measure,
            ),
          )
        } else {
          None
        }
        match planned {
          Some(p) =>
            if p > trk.growth_limit_planned_increase {
              trk.growth_limit_planned_increase = p
            }
          None => ()
        }
      }
      nf_pos = nf_pos + 1
    }
    for trk in axis_tracks {
      if trk.growth_limit_planned_increase > 0.0 {
        if grid_is_inf(trk.growth_limit) {
          trk.growth_limit = trk.growth_limit_planned_increase
        } else if trk.growth_limit_planned_increase > trk.growth_limit {
          trk.growth_limit = trk.growth_limit_planned_increase
        }
      }
      trk.infinitely_growable = false
      trk.growth_limit_planned_increase = 0.0
      if trk.growth_limit < trk.base_size {
        trk.growth_limit = trk.base_size
      }
    }
  }
  // Helper to run multi-span / flex batch (6 sub-steps).
  let run_batch = fn(batch_indices : Array[Int32], is_flex : Bool) -> Unit {
    if batch_indices.length() == 0 {
      return
    }
    // 1. Intrinsic minimums.
    for bi in batch_indices {
      let item = items[bi]
      if !item.crosses_intrinsic(is_inline) {
        continue
      }
      let style = tree.style(item.node)
      let ov_sc = (if is_inline { style.overflow_x } else { style.overflow_y }).is_scroll_container()
      let (rs, re) = item.idx_range(is_inline)
      let space = match avail_axis {
        MinContent | MaxContent if !ov_sc => {
          let min_c = grid_item_minimum_contrib(
            tree, item, is_inline, axis_tracks, other_tracks, inner_w, inner_h, use_base_size,
            measure,
          )
          let mc = grid_item_min_content_contrib(
            tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
            measure,
          )
          let lim_mc = match
            grid_spanned_track_limit(item, is_inline, axis_tracks, axis_inner) {
            Some(lim) => if mc > lim { lim } else { mc }
            None => mc
          }
          let lim_min = if lim_mc > min_c { lim_mc } else { min_c }
          if is_flex {
            let mut inflex_sum = 0.0
            let mut fr_sum = 0.0
            let mut k = rs
            while k < re && k < axis_tracks.length() {
              if axis_tracks[k].is_flexible() {
                fr_sum = fr_sum + axis_tracks[k].flex_factor()
              } else {
                inflex_sum = inflex_sum + axis_tracks[k].base_size
              }
              k = k + 1
            }
            let scale = if fr_sum < 1.0 { fr_sum } else { 1.0 }
            let excess = if lim_min > inflex_sum {
              lim_min - inflex_sum
            } else {
              0.0
            }
            let scaled = inflex_sum + excess * scale
            if scaled > min_c {
              scaled
            } else {
              min_c
            }
          } else {
            lim_min
          }
        }
        _ =>
          grid_item_minimum_contrib(
            tree, item, is_inline, axis_tracks, other_tracks, inner_w, inner_h, use_base_size,
            measure,
          )
      }
      if re - rs == 1 && rs >= 0 && rs < axis_tracks.length() {
        let t = axis_tracks[rs]
        if (!is_flex || t.is_flexible()) &&
          grid_dim_definite(t.min_fn, axis_inner) is None {
          let extra = space - t.base_size
          if extra > 0.0 {
            let lim = if ov_sc {
              t.fit_content_limited_growth_limit()
            } else {
              t.growth_limit
            }
            let capped = if !grid_is_inf(lim) && t.base_size + extra > lim {
              let room = lim - t.base_size
              if room > 0.0 {
                room
              } else {
                0.0
              }
            } else {
              extra
            }
            if capped > t.base_size_planned_increase {
              t.base_size_planned_increase = capped
            }
          }
        }
      } else {
        grid_distribute_to_base_size(
          is_flex,
          space,
          axis_tracks,
          rs,
          re,
          fn(t) { grid_dim_definite(t.min_fn, axis_inner) is None },
          if ov_sc {
            fn(t) { t.fit_content_limited_growth_limit() }
          } else {
            fn(t) { t.growth_limit }
          },
          true,
        )
      }
    }
    grid_flush_planned_base(axis_tracks)
    // 2. Content-based minimums (min-content or max-content min track sizing).
    for bi in batch_indices {
      let item = items[bi]
      let (rs, re) = item.idx_range(is_inline)
      let mut any_mc = false
      let mut k = rs
      while k < re && k < axis_tracks.length() {
        if grid_dim_is_min_content(axis_tracks[k].min_fn) ||
          grid_dim_is_max_content(axis_tracks[k].min_fn) {
          any_mc = true
          break
        }
        k = k + 1
      }
      if !any_mc {
        continue
      }
      let style = tree.style(item.node)
      let ov_sc = (if is_inline { style.overflow_x } else { style.overflow_y }).is_scroll_container()
      let space = grid_item_min_content_contrib(
        tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size, measure,
      )
      grid_distribute_to_base_size(
        is_flex,
        space,
        axis_tracks,
        rs,
        re,
        fn(t) {
          grid_dim_is_min_content(t.min_fn) || grid_dim_is_max_content(t.min_fn)
        },
        if ov_sc {
          fn(t) { t.fit_content_limited_growth_limit() }
        } else {
          fn(t) { t.growth_limit }
        },
        true,
      )
    }
    grid_flush_planned_base(axis_tracks)
    // 3a. Max-content minimums under MaxContent constraint.
    if avail_axis == MaxContent {
      let is_auto_min = fn(t : GridTrack) -> Bool {
        grid_dim_is_auto(t.min_fn) && !grid_dim_is_min_content(t.max_fn)
      }
      let is_max_min = fn(t : GridTrack) -> Bool {
        grid_dim_is_max_content(t.min_fn)
      }
      for bi in batch_indices {
        let item = items[bi]
        let (rs, re) = item.idx_range(is_inline)
        let mut has_max = false
        let mut has_auto = false
        let mut k = rs
        while k < re && k < axis_tracks.length() {
          if is_max_min(axis_tracks[k]) {
            has_max = true
          }
          if is_auto_min(axis_tracks[k]) {
            has_auto = true
          }
          k = k + 1
        }
        if !has_max && !has_auto {
          continue
        }
        let max_c = grid_item_max_content_contrib(
          tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size, measure,
        )
        let mut space = match
          grid_spanned_track_limit(item, is_inline, axis_tracks, axis_inner) {
          Some(lim) => if max_c > lim { lim } else { max_c }
          None => max_c
        }
        if is_flex {
          let mut inflex_sum = 0.0
          let mut fr_sum = 0.0
          let mut m = rs
          while m < re && m < axis_tracks.length() {
            if axis_tracks[m].is_flexible() {
              fr_sum = fr_sum + axis_tracks[m].flex_factor()
            } else {
              inflex_sum = inflex_sum + axis_tracks[m].base_size
            }
            m = m + 1
          }
          let scale = if fr_sum < 1.0 { fr_sum } else { 1.0 }
          let excess = if space > inflex_sum { space - inflex_sum } else { 0.0 }
          space = inflex_sum + excess * scale
        }
        if has_max {
          grid_distribute_to_base_size(
            is_flex,
            space,
            axis_tracks,
            rs,
            re,
            is_max_min,
            fn(_) { GRID_INF },
            false,
          )
        } else {
          grid_distribute_to_base_size(
            is_flex,
            space,
            axis_tracks,
            rs,
            re,
            is_auto_min,
            fn(t) { t.fit_content_limited_growth_limit() },
            false,
          )
        }
      }
      grid_flush_planned_base(axis_tracks)
    }
    // 3b. Unconditional max-content minimums for max-content min tracks.
    for bi in batch_indices {
      let item = items[bi]
      let (rs, re) = item.idx_range(is_inline)
      let mut has_max = false
      let mut k = rs
      while k < re && k < axis_tracks.length() {
        if grid_dim_is_max_content(axis_tracks[k].min_fn) {
          has_max = true
          break
        }
        k = k + 1
      }
      if !has_max {
        continue
      }
      let space = grid_item_max_content_contrib(
        tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size, measure,
      )
      grid_distribute_to_base_size(
        is_flex,
        space,
        axis_tracks,
        rs,
        re,
        fn(t) { grid_dim_is_max_content(t.min_fn) },
        fn(t) { t.growth_limit },
        false,
      )
    }
    grid_flush_planned_base(axis_tracks)
    // 4. Floor growth_limit >= base_size.
    for trk in axis_tracks {
      if trk.growth_limit < trk.base_size {
        trk.growth_limit = trk.base_size
      }
    }
    // 5 & 6. Intrinsic & max-content growth limits (non-flex only).
    if !is_flex {
      for bi in batch_indices {
        let item = items[bi]
        let (rs, re) = item.idx_range(is_inline)
        let mut any_im = false
        let mut k = rs
        while k < re && k < axis_tracks.length() {
          if grid_dim_definite(axis_tracks[k].max_fn, axis_inner) is None {
            any_im = true
            break
          }
          k = k + 1
        }
        if !any_im {
          continue
        }
        let space = grid_item_min_content_contrib(
          tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size, measure,
        )
        grid_distribute_to_growth_limit(space, axis_tracks, rs, re, fn(t) {
          grid_dim_definite(t.max_fn, axis_inner) is None
        })
      }
      grid_flush_planned_growth(axis_tracks, true)
      for bi in batch_indices {
        let item = items[bi]
        let (rs, re) = item.idx_range(is_inline)
        let mut any_mm = false
        let mut k = rs
        while k < re && k < axis_tracks.length() {
          let t = axis_tracks[k]
          if grid_dim_is_max_content_alike(t.max_fn) ||
            (grid_dim_uses_percentage(t.max_fn) && axis_inner is None) {
            any_mm = true
            break
          }
          k = k + 1
        }
        if !any_mm {
          continue
        }
        let space = grid_item_max_content_contrib(
          tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size, measure,
        )
        grid_distribute_to_growth_limit(space, axis_tracks, rs, re, fn(t) {
          grid_dim_is_max_content_alike(t.max_fn) ||
          (grid_dim_uses_percentage(t.max_fn) && axis_inner is None)
        })
      }
      grid_flush_planned_growth(axis_tracks, false)
    }
  }
  while nf_pos < non_flex_idx.length() {
    let sp = items[non_flex_idx[nf_pos]].span(is_inline)
    let batch : Array[Int32] = []
    while nf_pos < non_flex_idx.length() &&
          items[non_flex_idx[nf_pos]].span(is_inline) == sp {
      batch.push(non_flex_idx[nf_pos])
      nf_pos = nf_pos + 1
    }
    run_batch(batch, false)
  }
  run_batch(flex_idx, true)
  // Step 5 of §11.5: finite-ize remaining infinite growth limits to base_size.
  for trk in axis_tracks {
    if grid_is_inf(trk.growth_limit) {
      trk.growth_limit = trk.base_size
    }
  }
  // §11.6 Maximise Tracks.
  let mut used_11_6 = 0.0
  for trk in axis_tracks {
    used_11_6 = used_11_6 + trk.base_size
  }
  match avail_axis {
    MaxContent =>
      for trk in axis_tracks {
        trk.base_size = trk.growth_limit
      }
    MinContent => ()
    Definite(avail_v) => {
      let free = avail_v - used_11_6
      if free > 0.0 {
        ignore(
          grid_distribute_up_to_limits(
            free,
            axis_tracks,
            0,
            axis_tracks.length(),
            fn(_) { true },
            fn(_) { 1.0 },
            fn(t) { t.base_size },
            fn(t) { t.fit_content_limited_growth_limit() },
          ),
        )
        for trk in axis_tracks {
          trk.base_size = trk.base_size + trk.item_incurred_increase
          trk.item_incurred_increase = 0.0
        }
      }
    }
  }
  // §11.7 Expand Flexible Tracks.
  let avail_for_exp : AvailableSpace = match axis_inner {
    Some(v) => Definite(v)
    None =>
      match avail_axis {
        MinContent if is_inline => MinContent
        _ => MaxContent
      }
  }
  let mut any_flex_track = false
  for trk in axis_tracks {
    if trk.is_flexible() {
      any_flex_track = true
      break
    }
  }
  if any_flex_track {
    let flex_fraction = match avail_for_exp {
      Definite(space_v) => {
        let mut u = 0.0
        for trk in axis_tracks {
          u = u + trk.base_size
        }
        if space_v - u <= 0.0 {
          0.0
        } else {
          grid_find_size_of_fr(axis_tracks, 0, axis_tracks.length(), space_v)
        }
      }
      MinContent => 0.0
      MaxContent => {
        let mut best_fr = 0.0
        for trk in axis_tracks {
          if trk.is_flexible() {
            let f = trk.flex_factor()
            let cand = if f > 1.0 { trk.base_size / f } else { trk.base_size }
            if cand > best_fr {
              best_fr = cand
            }
          }
        }
        for item in items {
          if item.crosses_flex(is_inline) {
            let max_c = grid_item_max_content_contrib(
              tree, item, is_inline, other_tracks, inner_w, inner_h, use_base_size,
              measure,
            )
            let (rs, re) = item.idx_range(is_inline)
            let cand = grid_find_size_of_fr(axis_tracks, rs, re, max_c)
            if cand > best_fr {
              best_fr = cand
            }
          }
        }
        let mut hyp_sum = 0.0
        for trk in axis_tracks {
          if trk.is_flexible() {
            let prod = trk.flex_factor() * best_fr
            hyp_sum = hyp_sum +
              (if prod > trk.base_size { prod } else { trk.base_size })
          } else {
            hyp_sum = hyp_sum + trk.base_size
          }
        }
        let mn = match axis_min {
          Some(v) => v
          None => 0.0
        }
        let mx = match axis_max {
          Some(v) => v
          None => GRID_INF
        }
        if hyp_sum < mn {
          grid_find_size_of_fr(axis_tracks, 0, axis_tracks.length(), mn)
        } else if hyp_sum > mx {
          grid_find_size_of_fr(axis_tracks, 0, axis_tracks.length(), mx)
        } else {
          best_fr
        }
      }
    }
    for trk in axis_tracks {
      if trk.is_flexible() {
        let prod = trk.flex_factor() * flex_fraction
        if prod > trk.base_size {
          trk.base_size = prod
        }
      }
    }
  }
  // §11.8 Stretch auto Tracks (only tracks with `Auto` max sizing function!).
  // Upstream resolves `normal` to `stretch` for grid containers
  // (`grid_align_content`), so the default alignment must stretch too.
  if axis_alignment == Stretch || axis_alignment == Normal {
    let mut auto_count = 0
    let mut used = 0.0
    for trk in axis_tracks {
      used = used + trk.base_size
      if trk.kind is Track && !trk.is_collapsed && grid_dim_is_auto(trk.max_fn) {
        auto_count = auto_count + 1
      }
    }
    if auto_count > 0 {
      let free = match avail_for_exp {
        Definite(v) => v - used
        _ =>
          match axis_min {
            Some(mn) => mn - used
            None => 0.0
          }
      }
      if free > 0.0 {
        let add = free / auto_count.to_double()
        for trk in axis_tracks {
          if trk.kind is Track &&
            !trk.is_collapsed &&
            grid_dim_is_auto(trk.max_fn) {
            trk.base_size = trk.base_size + add
          }
        }
      }
    }
  }
}
