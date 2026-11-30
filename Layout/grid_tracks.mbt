/// - **Overlay**: builder-values — CSS Grid track definitions (`GridTrackSize`), `minmax` bounds, and preferred-size helpers.

///|
/// First slices of taffy 0.15 `compute/grid/mod.rs` into `LayoutTree`.
/// Source mirror: `taffy 0.15 src/compute/grid/**`.
/// Length + Percent + Fr + Auto + minmax explicit tracks + row-major auto-place;
/// Auto track size = max preferred of 1×1 items in that track;
/// uniform `LayoutStyle.gap` gutters between consecutive tracks (both axes);
/// item align-items / justify-items lite inside 1×1 cells (Stretch default);
/// place-content / align-content lite distributes free space across tracks;
/// span/dense still TODO.

///|
/// Grid track sizing function: plain `Dimension` or CSS `minmax(min, max)`.
/// Kept local so `Dimension` matches in flex/block/oof stay exhaustive.
#derive(Eq, Debug)
pub(all) enum GridTrackSize {
  /// Auto / Length / Percent / Fr track.
  Simple(Dimension)
  /// CSS `minmax(min, max)` — Length/Percent/Fr-lite bounds.
  MinMax(Dimension, Dimension)
}

///|
/// `GridTrackSize::simple` layout helper.
pub fn GridTrackSize::simple(dim : Dimension) -> GridTrackSize {
  Simple(dim)
}

///|
/// `GridTrackSize::length` layout helper.
pub fn GridTrackSize::length(v : Double) -> GridTrackSize {
  Simple(Length(v))
}

///|
/// `GridTrackSize::percent` layout helper.
pub fn GridTrackSize::percent(v : Double) -> GridTrackSize {
  Simple(Percent(v))
}

///|
/// `GridTrackSize::fr` layout helper.
pub fn GridTrackSize::fr(v : Double) -> GridTrackSize {
  Simple(Fr(v))
}

///|
/// `GridTrackSize::auto` layout helper.
pub fn GridTrackSize::auto() -> GridTrackSize {
  Simple(Auto)
}

///|
/// `GridTrackSize::minmax` layout helper.
pub fn GridTrackSize::minmax(min : Dimension, max : Dimension) -> GridTrackSize {
  MinMax(min, max)
}

///|
/// Map a plain Dimension template entry into a track sizing function.
pub fn GridTrackSize::from_dimension(dim : Dimension) -> GridTrackSize {
  Simple(dim)
}

///|
/// Map Dimension template arrays (LayoutStyle setters) → track sizes.
pub fn grid_tracks_from_dimensions(
  dims : ArrayView[Dimension],
) -> Array[GridTrackSize] {
  let out : Array[GridTrackSize] = []
  for d in dims {
    out.push(Simple(d))
  }
  out
}

///|
/// Resolve a style Dimension against an optional parent axis size
/// (taffy `MaybeResolve` subset used by grid container constants).
/// `Fr` needs a free-space pass → always None here.
pub fn grid_resolve_dimension(dim : Dimension, parent : Double?) -> Double? {
  match dim {
    Fr(_) => None
    Auto | Length(_) | Percent(_) => flex_resolve_dimension(dim, parent)
  }
}

///|
/// Resolve a minmax **min** bound to px (Fr/Auto → 0 lite).
fn grid_minmax_min_px(dim : Dimension, basis : Double?) -> Double {
  match dim {
    Length(v) => v
    Percent(p) =>
      match basis {
        Some(b) => p * b
        None => 0.0
      }
    Auto | Fr(_) => 0.0
  }
}

///|
/// Resolve a minmax **max** bound to px. `None` = unlimited (Auto) or Fr
/// (handled as flexible separately). Percent without basis → None.
fn grid_minmax_max_px(dim : Dimension, basis : Double?) -> Double? {
  match dim {
    Length(v) => Some(v)
    Percent(p) =>
      match basis {
        Some(b) => Some(p * b)
        None => None
      }
    Auto | Fr(_) => None
  }
}

///|
/// CSS: if max < min, max is floored by min (minmax(min, min)).
fn grid_minmax_floor_max(min_px : Double, max_px : Double) -> Double {
  if max_px < min_px {
    min_px
  } else {
    max_px
  }
}

///|
/// Clamp `size` into [min, max] when present.
pub fn grid_clamp_size(size : Double?, min : Double?, max : Double?) -> Double? {
  flex_clamp_size(size, min, max)
}

///|
/// Edges sum on both axes → (horizontal, vertical) padding/border contribution.
pub fn grid_edges_sum_axes(e : Edges) -> (Double, Double) {
  flex_edges_sum_axes(e)
}

///|
/// Parent available axis → optional definite px.
pub fn grid_available_definite(space : AvailableSpace) -> Double? {
  flex_available_definite(space)
}

///|
/// Style-based preferred outer size for a grid container (length/% against
/// parent available; Auto → None). Aspect-ratio / box-sizing still TODO.
pub fn grid_styled_known_size(
  style : LayoutStyle,
  parent_w : Double?,
  parent_h : Double?,
) -> (Double?, Double?) {
  style_sized_axes(style, parent_w, parent_h)
}

///|
/// taffy `outer_node_size`: known_dimensions.or(preferred).clamp(min,max).max(pad).
pub fn grid_outer_node_size(
  known_w : Double?,
  known_h : Double?,
  styled_w : Double?,
  styled_h : Double?,
  pad_w : Double,
  pad_h : Double,
) -> (Double?, Double?) {
  let raw_w = match known_w {
    Some(v) => Some(v)
    None => styled_w
  }
  let raw_h = match known_h {
    Some(v) => Some(v)
    None => styled_h
  }
  let width = match raw_w {
    Some(v) => Some(if v < pad_w { pad_w } else { v })
    None => None
  }
  let height = match raw_h {
    Some(v) => Some(if v < pad_h { pad_h } else { v })
    None => None
  }
  (width, height)
}

///|
/// Fallback outer size when tracks are not yet sized: known → available → pad.
fn grid_fallback_axis(
  known : Double?,
  available : Double?,
  pad : Double,
) -> Double {
  match known {
    Some(v) => v
    None =>
      match available {
        Some(v) => v
        None => pad
      }
  }
}

///|
/// True when every template entry is supported (Simple Length/Percent/Fr/Auto
/// or MinMax). Empty ⇒ true. Other keywords stay TODO.
fn grid_tracks_length_percent_or_fr(tracks : Array[GridTrackSize]) -> Bool {
  for track in tracks {
    match track {
      Simple(Length(_) | Percent(_) | Fr(_) | Auto) => ()
      MinMax(_, _) => ()
    }
  }
  true
}

///|
/// True when any template entry is Auto (needs item preferred contribution).
fn grid_tracks_any_auto(tracks : Array[GridTrackSize]) -> Bool {
  for track in tracks {
    match track {
      Simple(Auto) => return true
      Simple(Length(_) | Percent(_) | Fr(_)) | MinMax(_, _) => ()
    }
  }
  false
}

///|
/// True when any template needs a definite content-box basis (Percent bound).
fn grid_tracks_any_percent(tracks : Array[GridTrackSize]) -> Bool {
  for track in tracks {
    match track {
      Simple(Percent(_)) => return true
      MinMax(min_d, max_d) =>
        match (min_d, max_d) {
          (Percent(_), _) | (_, Percent(_)) => return true
          (Auto | Length(_) | Fr(_), Auto | Length(_) | Fr(_)) => ()
        }
      Simple(Auto | Length(_) | Fr(_)) => ()
    }
  }
  false
}

///|
/// True when any template is `minmax(...)`.
fn grid_tracks_any_minmax(tracks : Array[GridTrackSize]) -> Bool {
  for track in tracks {
    match track {
      MinMax(_, _) => return true
      Simple(_) => ()
    }
  }
  false
}

///|
/// Pack track origins sequentially from the first offset, inserting `gap`.
/// Keeps `offsets[0]` (alignment start) and rewrites the rest after a size clamp.
fn grid_repack_track_offsets(
  offsets : Array[Double],
  sizes : Array[Double],
  gap : Double,
) -> Unit {
  let n = sizes.length()
  if n == 0 || offsets.length() < n {
    return
  }
  let mut cursor = offsets[0] + sizes[0]
  for i in 1..<n {
    cursor = cursor + gap
    offsets[i] = cursor
    cursor = cursor + sizes[i]
  }
}

///|
/// True when any template is Fr or minmax(_, Fr) (flexes into free space).
fn grid_tracks_any_fr(tracks : Array[GridTrackSize]) -> Bool {
  for track in tracks {
    match track {
      Simple(Fr(_)) => return true
      MinMax(_, Fr(_)) => return true
      Simple(Auto | Length(_) | Percent(_))
      | MinMax(_, Auto | Length(_) | Percent(_)) => ()
    }
  }
  false
}

///|
/// Sum of fixed Length contributions; Percent/Auto/Fr contribute 0.
/// MinMax non-fr → min Length (when min is Length); callers gate Percent.
fn grid_sum_length_tracks(tracks : Array[GridTrackSize]) -> Double {
  let mut sum = 0.0
  for track in tracks {
    match track {
      Simple(Length(v)) => sum = sum + v
      MinMax(Length(v), Fr(_)) => sum = sum + v
      MinMax(Length(v), Auto | Length(_) | Percent(_)) => sum = sum + v
      Simple(Auto | Percent(_) | Fr(_))
      | MinMax(Auto | Percent(_) | Fr(_), _) => ()
    }
  }
  sum
}

///|
/// Skip DisplayNone / OOF / floated children during 1×1 auto-place.
fn grid_child_skips_auto_place(style : LayoutStyle) -> Bool {
  let skip_float = match style.css_float {
    FloatNone => false
    FloatLeft | FloatRight => true
  }
  style.display == DisplayNone || style.position.is_out_of_flow() || skip_float
}

///|
/// Preferred outer size of a grid item: style Length/% first, else
/// `ComputeSize` via `tree.compute_child_layout` (+ `default_leaf_measure`).
fn grid_item_preferred(
  tree : LayoutTree,
  child : NodeId,
  parent_w : Double?,
  parent_h : Double?,
) -> (Double, Double) {
  let style = tree.require(child).style
  let (sw, sh) = style_sized_axes(style, parent_w, parent_h)
  match (sw, sh) {
    (Some(w), Some(h)) => (w, h)
    (ow, oh) => {
      let avail_w = match parent_w {
        Some(v) => Definite(v)
        None => MaxContent
      }
      let avail_h = match parent_h {
        Some(v) => Definite(v)
        None => MaxContent
      }
      let out = tree.compute_child_layout(
        child,
        {
          run_mode: ComputeSize,
          available: { width: avail_w, height: avail_h, },
          known_width: ow,
          known_height: oh,
        },
        default_leaf_measure,
      )
      let w = match ow {
        Some(v) => v
        None => out.width
      }
      let h = match oh {
        Some(v) => v
        None => out.height
      }
      (w, h)
    }
  }
}
