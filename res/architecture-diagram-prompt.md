# Prompt: openlogi-flow architecture diagram

This is the brief that produced `architecture-diagram.svg` in this folder, so it can be
regenerated (by Claude or another model) if the project changes shape. It assumes an
SVG-capable chat/artifact environment with `connection-types-legend.png`, `mx-keys-s.webp`,
`mx-master-4.webp`, `openlogi-icon.png`, `bolt-icon.png` and `bluetooth-icon.png` (this same
folder) available to read.

## What to draw

One schematic figure, no surrounding prose, showing: a single Logitech mouse and keyboard
that pairs with only **one** machine's Easy-Switch channel at a time, with every real machine
running its own local OpenLogi agent + API, and openlogi-flow adding a tray icon on top of
that which tells the currently-active machine's OpenLogi API to switch the device to a
different channel.

Top to bottom:

1. **No title inside the figure.** This diagram is meant to sit directly under a page's own
   "openlogi-flow" heading (the README's `# openlogi-flow`, or an artifact page with the same
   title elsewhere) — repeating the name inside the figure itself would be redundant. Keep
   only the one-line subtitle: "one mouse & keyboard, switched between machines over
   Logitech Easy-Switch", right at the top.
2. **Connection-type legend** — `connection-types-legend.png` (HID++ / Bolt / Unifying /
   Bluetooth / USB icons), cropped tight to its content, placed above the device photos so
   a reader knows what interfaces are possible. No separate text needed for this — the image
   carries it, so the caption below the devices must *not* repeat "(Bolt or Bluetooth)" or
   similar.
3. **Device photos** — `mx-keys-s.webp` (keyboard) and `mx-master-4.webp` (mouse), each
   trimmed to its content and with its near-white background made transparent, placed side
   by side. Keep the mouse's displayed height equal to the keyboard's (not its real-world
   proportion to the keyboard) so the pair reads as one evenly-sized group. Render both at
   reduced opacity (~0.6) — at full strength these dark product photos visually dominate the
   rest of the (line-art) figure; dimmed, they read as supporting imagery instead. One small
   caption under them: "Logi keyboard + Logi mouse - paired via Easy-Switch" (keep it generic,
   not the exact model names, since any Easy-Switch mouse/keyboard pair works here).
4. **Fan-out lines** from the device cluster down to the machine boxes: one solid, in the
   one accent color, with an arrowhead, to whichever machine is "active now"; the rest
   dashed and muted (~45% opacity for "available", ~25% opacity and a tighter dash for
   "not supported yet").
5. **Three machine boxes**, same internal layout for all three so they read as directly
   comparable, placed with little to no dead space between the device cluster above them and
   the line-style legend (step 6) right below them — this is a compact technical figure, not
   a poster, so don't spread it out with generous margins. Arrange them left to right so the
   Easy-Switch channel numbers ascend: 1 on the left, 2 in the middle, 3 on the right —
   every box gets a channel number (even macOS, which doesn't physically have one yet; this
   figure numbers it anyway for a clean, parallel 1-2-3 reading, not as a literal claim about
   current hardware):
   - a small status tag top-left ("ACTIVE NOW" / "AVAILABLE" / "NOT BUILT YET", in the
     accent color only for the active one)
   - the OS's own logo top-right, at a fixed offset from the box's left edge so every box's
     icon lines up — **use real vector logos** (e.g. Simple Icons, CC0: Linux/Tux, Windows,
     Apple), not a hand-drawn approximation; they stay crisp at any size and are instantly
     recognizable
   - the OS name top-left, bold. If there's extra OS/environment detail worth keeping (this
     project's Linux box has "Ubuntu · GNOME · Wayland"), put it **inline, right after the
     name, on the same line** — not on the subtitle line below, which is reserved for the
     channel + connection type (see next bullet). That inline text reuses the subtitle's
     style (small, muted opacity) but likely needs a *smaller* font-size than the subtitle to
     fit before the OS logo at top-right without overlapping it (SVG text doesn't reflow or
     wrap, so this has to be sized and measured by hand, empirically — see the next bullet);
     don't force it to stay at the subtitle's exact font-size if it doesn't fit.
   - a one-line subtitle below the name: the Easy-Switch channel + connection type, e.g.
     `channel 2 · [bolt-icon]/[bluetooth-icon]`. Don't spell out "Bolt" / "Bluetooth" as
     words — crop the matching glyph out of `connection-types-legend.png` (same source as
     the legend row above the device photos) into its own small transparent-background PNG,
     and place both icons inline after the channel number, separated by a "/". This is a
     generic "pairs over Bolt or Bluetooth" badge, the same on every box — it is not meant to
     show which *specific* radio that one machine actually uses. When cropping the glyph,
     check the crop's right/left edges aren't catching a stray pixel of the *next* word's
     first letter (a crop boundary chosen to end exactly where a letter starts will grab a
     sliver of it, silently adding a wide patch of trailing transparent-but-not-tight
     whitespace to the "tight" bbox-trimmed icon) — scan a column of pixels just past the
     icon's visible edge to confirm it's genuinely empty before trusting a bbox crop.
     SVG text doesn't flow around inline images, so place the icon/slash/icon cluster by
     hand: render the box's subtitle text first, measure (empirically, via a local
     headless-Chrome screenshot — see "Where this is used" below, and render the bare
     `<svg>` at its exact pixel size with no surrounding page padding/max-width, or the
     measurement will be off by whatever scale factor the page applies) the pixel x where
     that text ends, then position the two icon `<image>`s and the "/" `<text>` starting a
     few pixels after that, sized to the text's line-height (same sizing mistake to avoid as
     the OpenLogi icon below: an icon sized to a container instead of to the text it sits
     next to balloons). Leave a few pixels of clearance before the box's right border (or,
     for the inline OS/environment detail above, before the OS logo).
   - a thin divider
   - a chip reading "OpenLogi agent + API", with `openlogi-icon.png` inline before the text,
     sized to match the text's line-height (not the chip's full height — a common mistake is
     sizing an icon to the container instead of the text, which makes it balloon)
   - a muted down-arrow to a second chip, "openlogi-flow tray"
   - a small monospace line at the bottom naming the install script (`install.sh` /
     `install.ps1`)
6. **A small legend** right under the boxes (not floating far below them) explaining the
   three line styles from step 4.
7. One closing caption paragraph (kept *outside* the SVG, e.g. in a `<figcaption>` — see
   "Where this is used" below) restating the mechanism in prose.

### Platforms, concretely (adjust if the project's machines change)

- Linux — channel 2, active now, solid real agent + real tray (`install.sh`); the one box
  with the extra inline OS/environment detail ("Ubuntu · GNOME · Wayland" next to the name).
- Windows — channel 1, one box (only one Windows machine in this project's own setup);
  "Windows" + the channel/connection subtitle, no machine name, since the point is the
  platform, not which physical computer it is.
- macOS — channel 3 (see the note above: assigned for a clean 1-2-3 reading, not a literal
  current-hardware claim), same box layout as the others (title top-left, logo top-right,
  both chips present, since OpenLogi itself *does* run on macOS), but dashed/grayed
  throughout, the second chip ("openlogi-flow tray") dashed instead of solid, and the bottom
  line reading `install.sh (not tested yet)` — because what's actually missing is
  openlogi-flow's own tray and install script, not OpenLogi.

## Style rules

- Hand-authored inline `<svg>`, no charting/diagramming library.
- Theme with `currentColor` plus CSS custom properties (`--fg`, `--bg`, `--accent`) and a
  `prefers-color-scheme: dark` override, so the figure works on both a light and a dark
  page without a second copy.
- Reserve the one literal accent color for the one meaningful thing: the active link. Every
  other state is `currentColor` at a lower opacity — don't invent extra hues for "available"
  vs "not supported", vary opacity and dash pattern instead.
- Grid-align the boxes and their internal elements (same relative x/y offsets in every box,
  only the box's own x position shifting) — that consistency is what makes separate boxes
  read as one comparable set.
- Label every arrow/line that needs it (the three link styles get an explicit legend); don't
  rely on color alone, since that's lost for anyone reading a static screenshot of it.
- Set an explicit `font-family` on the `<svg>` root (e.g.
  `-apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif`).
  Inside a page with its own CSS this is inherited for free and easy to forget, but a
  **standalone** `.svg` file (no surrounding page) has no font-family to inherit, and
  browsers' default font for SVG `<text>` is a serif face — GitHub rendered this diagram's
  first version in Times New Roman because of exactly that. Set it once on the root `<svg>`,
  not on every `<text>`.

## Where this is used

- The full artifact (this SVG plus a longer prose `<figcaption>` below it) lives as a private
  Claude artifact for interactive viewing.
- Only the `<svg>...</svg>` itself — no caption — is embedded in `README.md`, directly under
  the `# openlogi-flow` title, as a standalone, self-contained `.svg` file
  (`res/architecture-diagram.svg`) so it renders correctly on GitHub:
  - all six images (keyboard, mouse, legend, OpenLogi icon, Bolt icon, Bluetooth icon) are
    inlined as base64 `data:image/png;base64,...` URIs — GitHub serves a referenced `.svg` as
    a plain image, so it can't resolve further relative file paths inside it;
  - the `:root { --fg; --bg; --accent }` variables and the dark-mode `@media` query live in
    an internal `<style>` inside the SVG's own `<defs>`, not in a surrounding HTML page's
    `<style>` — GitHub's markdown sanitizer strips `<style>` tags from the README's own HTML,
    but a `.svg` referenced via `![](res/architecture-diagram.svg)` is rendered by the browser
    as its own document, where an internal `<style>` (including the media query) works fine.

## Asset provenance (for this project specifically)

- `mx-keys-s.webp`, `mx-master-4.webp`, `connection-types-legend.png` — Logitech product
  photos / support-site screenshots, supplied by the project owner for this diagram.
- `openlogi-icon.png` — downloaded from `https://openlogi.org/icon-square.png`.
- `bolt-icon.png`, `bluetooth-icon.png` — cropped directly out of
  `connection-types-legend.png` itself (its Bolt and Bluetooth glyphs), trimmed to content
  with a near-white-to-transparent pass, same technique as the device photos in step 3.
  Not a separate download — same source image, same provenance as the legend row above it.

All of this is Logitech's / OpenLogi's own imagery, reused here only as small, cropped,
non-commercial illustrations of the exact hardware and software this project integrates
with — not redistributed as standalone assets. Worth re-checking before reusing this prompt
for a project where that framing wouldn't hold.
