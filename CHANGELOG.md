# Changelog

## 0.3.10 (2026-12-10)

- **Flex-wrap IEEE-754 ULP tolerance (`1.0e-6`)**: `flex_collect_lines` (`Taffy/flexbox_flexible.mbt`) and `flex_balanced_line_item_counts` (`Taffy/flexbox_balance.mbt`) now tolerate `1.0e-6` rounding drift when comparing accumulated line main size against `limit`, preventing spurious second-line wrapping when a parent's `(content + padding) - padding` roundtrip drops 1–2 ULPs across a power-of-2 boundary.

## 0.3.9 (2026-12-09)

- **Negative `row_gap` / `column_gap` are honoured** by `resolve_style_row_gap` / `resolve_style_column_gap`. They are not CSS `gap` values: style lowering uses them for Tailwind `-space-x-*` / `-space-y-*` (negative sibling margins), so overlapping dot clusters and avatar stacks lay out like the browser.

## 0.3.2 (2026-12-03)

- **CSS Grid `%` & `calc()` Edge Resolution**: Resolved `padding_dim`, `border_dim`, and `margin_dim` via `resolve_padding_border_axes`, `resolve_box_sizing_adjustment`, `resolve_style_padding`, `resolve_style_border`, and `resolve_style_margin` with `tree.calc_resolver` across Grid track sizing (`grid_item.mbt`), baseline shimming (`grid_distribute.mbt`), overflow/client box & OOF static positioning (`grid_compute.mbt`), and item border/overflow calculation (`grid_align.mbt`).
- **Grid `minmax(auto, calc(...))` & `active_calc_resolver` Unwind Safety**: Added the missing `Calc(id)` arm to `grid_dim_definite_limit` (`grid_tracks.mbt`) and scoped `active_calc_resolver` restoration with `defer` in `LayoutTree::compute_child_layout` (`layout_tree_compute.mbt`) and `compute_grid_layout_with_measure` (`grid_compute.mbt`).
- **Zero-Alloc `layout_style_is_unstyled`**: Replaced the 60-field `LayoutStyle::clone_with` allocation on every `set_style`/`set_holder` call in `layout_style_is_unstyled` (`layout_style_box.mbt`) with pre-allocated `(WritingDirection, WritingMode)` singletons and a `physical_equal` fast path.

## 0.3.1 (2026-12-03)

- **Virtualized List `ListState::set_count` Fix**: Unbind out-of-range active slots, clear stale `requested`/`rendered` state (for indices `>= count` and all slots when `count == 0`), and prune `kept`/`moved` entries when shrinking `count`, fixing bind suppression across `set_count(0) -> update_window() -> set_count(N)` cycles.
- **Dangling / Aliased `NodeId` Safety in `hoisted` & `paint_order`**: Purge detached nodes (and detached subtrees) from `parent.paint_order` and ancestor `hoisted` lists on `remove`, `remove_child`, and `set_children`—walking across `is_boundary` relayout boundaries to dirty claiming ancestors; clear `hoisted`/`paint_order` in `compute_hidden_layout`; detach existing parent before reparenting in `insert_child_at_index`.
- **`LayoutCache` & `record_measured` Edge-Case Fixes**: Clamp `+Infinity` / `> f32::MAX` keys to `f32::MAX` (`0x7F7FFFFFU`) and map `NaN` to `0U` in `f64_to_nonneg_f32_bits` so `Definite(+Infinity)` never collides with `MinContent` and `Some(+Infinity)` never collides with `None`/`MaxContent`; use `NaN`-safe `LayoutInput` equality in `record_measured` to avoid measure history thrashing.
- **Hot-Path Layout & Virtualizer Optimizations**:
  - Removed dead `flex_styled_known_size` call in `flexbox_place.mbt` and avoided empty `Array` allocations in `flexbox_compute.mbt` (`collapsed_items`, `bubbled_oof`) and `grid_compute.mbt` (`oof_list`).
  - Guarded Pass 1 & Pass 2 of `compute_table_layout` so `1x1` cells do not recompute and discard `table_cell_preferred`.
  - Replaced `O(N^2)` deduplication/insertion in `LayoutScopeBook` with `push` + `sort()`/`dedup()` in `take_scopes`.
  - Upgraded `Fenwick::from_sizes` to `O(N)` linear construction and populated `ListState::rebuild_offsets` directly without allocating an intermediate `sizes` array.
  - Honored `capacity` in `LayoutTree::with_capacity`.
- **CI Script Hygiene**: Added `--git-common-dir` worktree fallback and prior-semver API diff fallback to `scripts/ci.sh`.

## 0.3.0 (2026-12-01)

- **Module Rename to `opraying/taffy` (`mbt-taffy`)**: Renamed module from `opraying/layout` to `opraying/taffy` with packages `Taffy` and `TaffyVirtual` and unified CLI `./scripts/taffy-build.sh`.
- **`Position::Static` & `LayoutStyle::css_default()`**: Added `Position::Static` (does not trap `position: absolute` descendants unless root, `transform`/`filter`, or `contain: layout | paint`) while preserving backwards-compatible `LayoutStyle::default()`, plus `LayoutStyle::css_default()` matching upstream `taffy-0.16.0` `Style::DEFAULT`.
- **Percentage & `calc()` Edges/Gaps + `Dimension::Calc(Int)`**: Added `Dimension::Calc(Int)` + `LayoutTree::set_calc_resolver`, and dimension-typed `padding_dim` / `margin_dim` / `border_dim` / `row_gap_dim` / `column_gap_dim` with ergonomic `%` & `Dimension` builders and a zero-overhead pixel-only fast path across Flexbox, Grid, Block, and Out-of-Flow.
- **Alignment, `BalanceReverse`, `TextAlign`, `Contain`, and Item Flags**:
  - `AlignItems`: added `Start`, `End`, `SelfStart`, `SelfEnd`, and `Safe*` overflow-protection variants (`SafeStart`, `SafeEnd`, `SafeFlexStart`, `SafeFlexEnd`, `SafeCenter`, `SafeSelfStart`, `SafeSelfEnd`) respected in Flexbox (with single-line definite cross-size fix), Grid, and OOF.
  - `AlignContent`: added `Normal` and `Safe*` overflow-protection variants.
  - `FlexWrap::BalanceReverse`: balanced line breaking with reversed cross-axis stacking.
  - `TextAlign` (`Auto | LegacyLeft | LegacyRight | LegacyCenter`) applied in Block layout.
  - `Contain` bitflags (`size`, `inline_size`, `layout`, `style`, `paint`) + `item_is_table` / `item_is_replaced` flags.
- **Grid OOF Grid-Area Containing Block (`DetailedGridInfo`), Hoisted OOF Rounding & `print_tree`**:
  - Stored computed track positions (`DetailedLayoutInfo::DetailedGrid(DetailedGridInfo)`) on Grid containers and resolved `position: absolute` children's `grid-column` / `grid-row` / `grid-area` containing blocks per W3C CSS Grid §9.1.
  - Updated `LayoutTree::round_tree_cumulative` to visit hoisted OOF boxes via their containing block's `hoisted` list so rounding is relative to the actual containing block.
  - Added `LayoutTree::print_tree(self, root)` debug tree formatter.
- **Expanded Live Dual Differential Parity Oracle**: Stage 1 Rust `taffy-0.16.0` (`153/153` trees, `1154` node checks across `native + js`, `0.0000px` max unrounded diff, `0.0px` rounded diff) and Stage 2 Headless Chromium W3C (`72/72` scenes, `566` node checks across `native + js`, `0.005px` max diff).

## 0.2.0 (2026-12-01)

- **Full CSS Grid Engine (`taffy-0.16.0` port)**: Upgraded from the `0.1.0` 1x1 lite subset to the complete OriginZero `CellOccupancyMatrix` (`Row`, `Column`, `RowDense`, `ColumnDense` auto-placement, negative grid lines `-1`/`-2`, negative & positive implicit track expansion, `grid-auto-rows`/`grid-auto-columns` cycling, multi-track `span N`, named lines & areas), full §11.4–11.8 Track Sizing Algorithm (intrinsic sizing across both `span = 1` and `span > 1` items via water-filling extra-space distribution, `minmax`, `fit-content`, iterative `fr` solver, `repeat(auto-fill)` & `repeat(auto-fit)` empty-track collapse, §11.8 `auto`-only stretch, `%` track indefinite re-run), grid item baseline shimming, container `BoxSizing::ContentBox`, `aspect_ratio`, and RTL track/item alignment.
- **Intrinsic Sizing Keywords, `BoxSizing`, Scrollbar Gutters & Scrollable Overflow**: Added `Dimension::{MinContent, MaxContent, FitContent, FitContentPercent, FitContentKeyword, Stretch}`, `BoxSizing::{BorderBox, ContentBox}`, `scrollbar_width` gutter reservation (`overflow: scroll`), and W3C `scrollWidth`/`scrollHeight` + Taffy `content_size` scrollable overflow tracking (`LayoutBox.content_width` / `content_height`) across Flexbox, Grid, Block, and Out-of-Flow.
- **Flexbox, Block/Float & Out-of-Flow Spec Accuracy**:
  - Flexbox: `RowReverse`/`ColumnReverse`, `FlexWrap::Balanced` DP (`flex_line_count`), `visibility: collapse` cross-axis struts, automatic minimum size (`min-width: auto`/`min-height: auto` clamped by specified/max/transferred `aspect_ratio`, suppressed on scroll containers), Taffy #696/#937/#1151 `margin: auto` + `gap` & overflow alignment preservation, `wrap-reverse` cross-axis inversion, and container baseline.
  - Block & Float: CSS2 §9.4.1 `block_establishes_new_bfc` rules (`FlowRoot`, scroll containers, floats, OOF), empty self-collapsing block margin propagation across nested blocks, multi-float `FloatBands` horizontal-fit wrapping + `clear: left | right | both` + BFC float avoidance.
  - Out-of-Flow: Full CSS Position 3 IMCB resolution, static-position rectangle & alignment in Flex/Grid/Block when both insets are `Auto`, `inset` + `margin: auto` centering, transferred `aspect_ratio`, sizing keywords, CB border/gutter offset, and scrollable overflow merge.
- **Performance & 9-Slot Bit-Packed `LayoutCache`**: Replaced the unbounded linear-scan cache with Taffy 0.16.0's O(1) bounded 9-slot cache (1 `PerformLayout` + 8 `ComputeSize` measure slots with inline slot-0 scalars, packed overflow arrays, bit-packed `UInt64` keys, per-slot 3-bit `CacheMode`, `RequestedAxis` single-axis/dual-axis reuse, and second-chance clock eviction), plus zero-allocation hot-loop singletons (`OverflowAcc`, immutable default style/empty arrays, 1x1 auto-grid fast path) and expanded `bench/` with `grid_multispan_dense_autofit` and `flex_in_grid_deep`.
- **Live Dual Differential Parity Oracle (`./scripts/verify-parity.sh`)**: Added automated verification against both upstream Rust `taffy-0.16.0` (`141/141` trees, `0.0000px` max unrounded diff, `0.0px` rounded diff on `native + js`) and real Headless Chromium via `playwright-core` (`64/64` W3C CSS scenes including `scrollWidth`/`scrollHeight`, `<= 0.005px` max diff), plus distilled parity & cache tests baked into `moon test`.

## 0.1.0 (2026-11-30)

- Initial release of standalone pure-MoonBit (`native + js`, zero-FFI) CSS layout engine and virtual geometry module `opraying/layout`.
- `Layout`: Consumer-neutral geometry (`Point`, `Size`, `Rect`, `ClipRect`, `Edges`, `NodeFlags`), `LayoutStyle` (Flexbox, CSS Grid, Block, Table, Out-of-Flow, Sticky, writing modes, aspect ratio, CSS shorthand parsers), slab-allocated `LayoutTree` with dirty relayout boundaries and 8-slot leaf measure caching, Flexbox/Grid/Block/Table/OOF/Sticky compute engines, cumulative 1/64-pixel zero-seam rounding (`round_tree_cumulative`), layout scope transition tracking, and measurement/caret page walks.
- `LayoutVirtual`: Headless O(log N) Fenwick tree variable-height prefix sums (`Fenwick`), virtualized list windowing + overscan + cell recycling + sticky headers + anchor preservation (`ListState`), and viewport-clamped flip/shift/cover overlay placement (`overlay_place`, `overlay_place_fitted`, `overlay_cover_origin`, `OverlayBook`).
