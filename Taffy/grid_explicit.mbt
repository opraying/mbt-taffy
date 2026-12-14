/// - **Overlay**: c-procedural — CSS Grid explicit grid expansion (`repeat(auto-fill/auto-fit)`) and implicit track initialization (`grid-auto-rows/columns`).

///|
fn grid_track_has_fixed_component(ts : GridTrackSize) -> Bool {
  let (lo, hi) = grid_track_min_max_fns(ts)
  let lo_fixed = match lo {
    Length(_) | Percent(_) => true
    _ => false
  }
  let hi_fixed = match hi {
    Length(_) | Percent(_) => true
    _ => false
  }
  lo_fixed || hi_fixed
}

///|
fn grid_track_definite_for_auto_repeat(
  ts : GridTrackSize,
  basis : Double?,
) -> Double {
  let (lo, hi) = grid_track_min_max_fns(ts)
  let min_v = grid_dim_definite(lo, basis)
  let max_v = grid_dim_definite(hi, basis)
  match (max_v, min_v) {
    (Some(mx), Some(mn)) => if mx < mn { mn } else { mx }
    (Some(mx), None) => mx
    (None, Some(mn)) => mn
    (None, None) => 0.0
  }
}

///|
/// Compute `(auto_repetition_count, explicit_template_track_count)` per CSS Grid §7.2.3.2
/// (`taffy/compute/grid/explicit_grid.rs`).
fn grid_compute_explicit_size(
  template : Array[GridTrackSize],
  auto_fit_container_size : Double?,
  max_reps_no_overflow : Bool,
  gap : Double,
) -> (Int32, Int32) {
  if template.length() == 0 {
    return (0, 0)
  }
  let mut non_auto_tracks = 0
  let mut auto_rep_defs = 0
  let mut all_fixed = true
  let mut auto_rep_tracks : Array[GridTrackSize] = []
  let mut auto_rep_insert_at = 0
  for comp in template {
    match comp {
      Simple(_) | MinMax(_, _) => {
        non_auto_tracks = non_auto_tracks + 1
        if auto_rep_defs == 0 {
          auto_rep_insert_at = auto_rep_insert_at + 1
        }
        if !grid_track_has_fixed_component(comp) {
          all_fixed = false
        }
      }
      Repeat(cnt, sub) => {
        if sub.length() == 0 {
          return (0, 0)
        }
        for s in sub {
          if !grid_track_has_fixed_component(s) {
            all_fixed = false
          }
        }
        match cnt {
          Count(k) => {
            let add = k * sub.length()
            non_auto_tracks = non_auto_tracks + add
            if auto_rep_defs == 0 {
              auto_rep_insert_at = auto_rep_insert_at + add
            }
          }
          AutoFill | AutoFit => {
            auto_rep_defs = auto_rep_defs + 1
            auto_rep_tracks = sub
          }
        }
      }
    }
  }
  if non_auto_tracks > MAX_GRID_TRACKS {
    non_auto_tracks = MAX_GRID_TRACKS
  }
  if auto_rep_defs > 1 || (auto_rep_defs == 1 && !all_fixed) {
    return (0, 0)
  }
  if auto_rep_defs == 0 {
    return (0, non_auto_tracks)
  }
  let rep_track_count = auto_rep_tracks.length()
  let num_reps_raw = match auto_fit_container_size {
    None => 1
    Some(inner_size) => {
      let basis = Some(inner_size)
      let mut non_rep_space = 0.0
      for comp in template {
        match comp {
          Simple(_) | MinMax(_, _) =>
            non_rep_space = non_rep_space +
              grid_track_definite_for_auto_repeat(comp, basis)
          Repeat(Count(k), sub) => {
            let mut sum = 0.0
            for s in sub {
              sum = sum + grid_track_definite_for_auto_repeat(s, basis)
            }
            non_rep_space = non_rep_space + sum * k.to_double()
          }
          Repeat(AutoFill | AutoFit, _) => ()
        }
      }
      let mut per_rep_space = 0.0
      for s in auto_rep_tracks {
        per_rep_space = per_rep_space +
          grid_track_definite_for_auto_repeat(s, basis)
      }
      let first_count = non_auto_tracks + rep_track_count
      let first_gaps = if first_count > 1 {
        (first_count - 1).to_double() * gap
      } else {
        0.0
      }
      let first_used = non_rep_space + per_rep_space + first_gaps
      if first_used > inner_size {
        1
      } else {
        let per_rep_total = per_rep_space + rep_track_count.to_double() * gap
        if per_rep_total <= 0.0 {
          MAX_GRID_TRACKS
        } else {
          let extra = (inner_size - first_used) / per_rep_total
          let n = if max_reps_no_overflow {
            extra.floor().to_int() + 1
          } else {
            extra.ceil().to_int() + 1
          }
          if n < 1 {
            1
          } else {
            n
          }
        }
      }
    }
  }
  let remaining = MAX_GRID_TRACKS - auto_rep_insert_at
  let num_reps = if remaining <= 0 {
    0
  } else {
    let max_reps = (remaining + rep_track_count - 1) / rep_track_count
    if num_reps_raw < 1 {
      1
    } else if num_reps_raw > max_reps {
      max_reps
    } else {
      num_reps_raw
    }
  }
  let total_raw = non_auto_tracks + rep_track_count * num_reps
  let total = if total_raw > MAX_GRID_TRACKS {
    MAX_GRID_TRACKS
  } else {
    total_raw
  }
  (num_reps, total)
}

///|
/// Initialize interleaved `[Gutter, Track, Gutter, ..., Gutter]` array for one grid axis,
/// handling negative/positive implicit track cycling (`grid_auto_*`) and `auto-fit` collapse.
#locals(track_has_items)
fn grid_initialize_tracks(
  counts : GridTrackCounts,
  template : Array[GridTrackSize],
  auto_tracks : Array[GridTrackSize],
  gap : Dimension,
  auto_rep_count : Int32,
  track_has_items : (Int32) -> Bool,
) -> Array[GridTrack] {
  let tracks : Array[GridTrack] = []
  tracks.push(GridTrack::gutter_dim(gap))
  let auto_len = auto_tracks.length()
  fn push_track_def(
    arr : Array[GridTrack],
    ts : GridTrackSize,
    g : Dimension,
  ) -> Unit {
    let (lo, hi) = grid_track_min_max_fns(ts)
    arr.push(GridTrack::new(lo, hi))
    arr.push(GridTrack::gutter_dim(g))
  }
  // 1. Negative implicit tracks (cycled backwards from line 0).
  if counts.negative_implicit > 0 {
    if auto_len == 0 {
      for _ in 0..<counts.negative_implicit {
        tracks.push(GridTrack::new(Auto, Auto))
        tracks.push(GridTrack::gutter_dim(gap))
      }
    } else {
      let rem = counts.negative_implicit % auto_len
      let mut idx = if rem == 0 { 0 } else { auto_len - rem }
      for _ in 0..<counts.negative_implicit {
        push_track_def(tracks, auto_tracks[idx], gap)
        idx = idx + 1
        if idx >= auto_len {
          idx = 0
        }
      }
    }
  }
  // 2. Explicit tracks.
  let mut cur_idx = counts.negative_implicit
  let explicit_limit = counts.negative_implicit + counts.explicit
  if counts.explicit > 0 {
    for comp in template {
      match comp {
        Simple(_) | MinMax(_, _) =>
          if cur_idx < explicit_limit {
            push_track_def(tracks, comp, gap)
            cur_idx = cur_idx + 1
          }
        Repeat(Count(k), sub) => {
          let sub_len = sub.length()
          if sub_len > 0 {
            let mut want = k * sub_len
            let avail = explicit_limit - cur_idx
            if want > avail {
              want = avail
            }
            for j in 0..<want {
              push_track_def(tracks, sub[j % sub_len], gap)
              cur_idx = cur_idx + 1
            }
          }
        }
        Repeat(AutoFill, sub) => {
          let sub_len = sub.length()
          if sub_len > 0 {
            let mut want = auto_rep_count * sub_len
            let avail = explicit_limit - cur_idx
            if want > avail {
              want = avail
            }
            for j in 0..<want {
              push_track_def(tracks, sub[j % sub_len], gap)
              cur_idx = cur_idx + 1
            }
          }
        }
        Repeat(AutoFit, sub) => {
          let sub_len = sub.length()
          if sub_len > 0 {
            let mut want = auto_rep_count * sub_len
            let avail = explicit_limit - cur_idx
            if want > avail {
              want = avail
            }
            for j in 0..<want {
              let (lo, hi) = grid_track_min_max_fns(sub[j % sub_len])
              let trk = GridTrack::new(lo, hi)
              let gut = GridTrack::gutter_dim(gap)
              if !track_has_items(cur_idx) {
                trk.collapse()
                gut.collapse()
              }
              tracks.push(trk)
              tracks.push(gut)
              cur_idx = cur_idx + 1
            }
            // If auto-fit is at the very end of the track list, collapse trailing gutters
            // back to the last non-collapsed track (taffy explicit_grid.rs lines 340-347).
            if cur_idx == counts.len() {
              let mut k = tracks.length() - 1
              while k >= 0 {
                if tracks[k].kind is Track && !tracks[k].is_collapsed {
                  break
                }
                tracks[k].collapse()
                k = k - 1
              }
            }
          }
        }
      }
    }
  }
  // 3. Remaining explicit area tracks + positive implicit tracks.
  let area_extra = if explicit_limit > cur_idx {
    explicit_limit - cur_idx
  } else {
    0
  }
  let pos_count = counts.positive_implicit + area_extra
  if pos_count > 0 {
    if auto_len == 0 {
      for _ in 0..<pos_count {
        tracks.push(GridTrack::new(Auto, Auto))
        tracks.push(GridTrack::gutter_dim(gap))
      }
    } else {
      for j in 0..<pos_count {
        push_track_def(tracks, auto_tracks[j % auto_len], gap)
      }
    }
  }
  // Collapse outer boundary gutters.
  if tracks.length() > 0 {
    tracks[0].collapse()
    tracks[tracks.length() - 1].collapse()
  }
  tracks
}

///|
/// Skip DisplayNone / OOF / floated children during grid item collection.
fn grid_child_skips_auto_place(style : LayoutStyle) -> Bool {
  let skip_float = match style.css_float {
    FloatNone => false
    FloatLeft | FloatRight => true
  }
  style.display == DisplayNone || style.position.is_out_of_flow() || skip_float
}
