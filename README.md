# opraying/taffy

CSS layout for MoonBit, on `native` and `js`, with no FFI. Flex, grid, and block layout produce geometry a renderer can paint. There is no DOM and no dependency on a platform binding.

`opraying/ui-native` uses this module for the native hosts. A browser host can ignore it and let CSS do the layout.

## Scripts

`./scripts/taffy-build.sh` is the entry point: `check` and `test`. `./scripts/ci.sh` is the full gate and includes the differential oracle. `./scripts/new-app.sh` scaffolds an example. Commands and invariants are in `AGENTS.md`.

## Design

The algorithm follows the Rust [taffy](https://github.com/DioxusLabs/taffy) crate and the W3C CSS specifications. `./scripts/verify-parity.sh` compares layout trees with that crate and with a headless browser. The crate pin lives with the oracle, not in this introduction.

## Example

`examples/hello` builds a row with a fixed sidebar and a flexible content leaf:

```moonbit
fn main {
  let tree = @Taffy.LayoutTree::new()
  let sidebar = tree.new_leaf(@Taffy.LayoutStyle::fixed(200.0, 480.0))
  let content = tree.new_leaf({
    ..@Taffy.LayoutStyle::default(),
    flex_grow: 1.0,
    height: @Taffy.Length(480.0),
  })
  let root = tree.new_with_children(
    { ..@Taffy.LayoutStyle::flex_row(), width: @Taffy.Length(800.0), height: @Taffy.Length(480.0) },
    [sidebar, content],
  )
  let _ = tree.compute_layout_with_measure(
    root,
    @Taffy.SizeSpace::definite(width=800.0, height=480.0),
    @Taffy.default_leaf_measure,
  )
  println(tree.unrounded_layout(content).width.to_string())
}
```

Run it with `moon run examples/hello` on `native` or `js`.

## What it returns

A layout pass fills a box for each node: position and size, plus scrollable overflow when the style asks for it. `TaffyVirtual` places overlays and indexes variable row heights. It does not paint.

## License

Apache-2.0. Copyright the opraying contributors.

taffy is MIT, copyright the taffy authors.
