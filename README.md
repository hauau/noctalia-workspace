# Workspace Icons

Workspace Icons adds a Noctalia bar widget for Hyprland. Each workspace gets a pill with the icon of its largest mapped window. Hold either Super key to reveal workspace numbers without moving the labels.

[Offline demo](demo/index.html) · On GitHub, choose **Download raw file**, then open the saved `index.html` in a browser. The demo is self-contained; it does not need Noctalia or a web server.

## Plugin

| Field | Value |
| --- | --- |
| ID | `hau/workspace-icons` |
| Entry | Bar widget: `bar` |

## Usage

Clone the repository somewhere you intend to keep it and build the helper. Register the **checkout root** as a [Noctalia v5 local path source](https://docs.noctalia.dev/noctalia/v5.6.0/plugins/#from-the-command-line):

```sh
mkdir -p "$HOME/src"
git clone https://github.com/hauau/noctalia-workspace-indicator.git "$HOME/src/noctalia-workspace-indicator"
cd "$HOME/src/noctalia-workspace-indicator"
cargo build --release --locked --target-dir target
noctalia msg plugins source add workspace-icons path "$PWD"
noctalia msg plugins enable hau/workspace-icons
```

Use a path source rather than a git source: Noctalia exports only the plugin subdirectory from git sources, but `workspace-icons/widget.luau` looks for `../target/release/noctalia-workspace-icons` beside it. After updating the checkout, rebuild with the same Cargo command and restart the helper by disabling and re-enabling the plugin:

```sh
noctalia msg plugins disable hau/workspace-icons
noctalia msg plugins enable hau/workspace-icons
```

For Super-key hints, add this line to your [Hyprland Lua configuration](https://wiki.hypr.land/configuring/core/#using-multiple-configuration-files), adjusting the path if you cloned elsewhere. Run `hyprctl reload` to load the bridge. It forwards only whether either Super key is held; it does not grab keys or forward other keystrokes.

```lua
dofile(os.getenv("HOME") .. "/src/noctalia-workspace-indicator/hyprland.lua")
```

Add `hau/workspace-icons:bar` from Noctalia's bar widget picker. Click a workspace to switch, scroll to navigate, or right-click for settings. The active pill follows the bar's monitor. By default, slots 1–10 stay visible; occupied or active workspaces outside that range still appear. Empty numbered slots without a custom label always show their number.

The default Hyprland scratchpad (`special:special`) appears last when occupied or open on the bar's monitor. Click it to show or hide it. While open on that monitor it takes the active highlight. Other special workspaces are not shown.

## Requirements

- Noctalia v5 with support for plugin API `52`.
- A running Hyprland session with the Lua dispatcher API and IPC sockets accessible to Noctalia. The Super-key bridge uses `hl.is_key_down` and the `input.keyboard.key` event.
- A Rust toolchain with Cargo and Rust 2024 edition support to build the native helper.

To measure the Rust helper, leave the workspaces at rest and run `python3 tools/measure-idle.py` after the release build. The script samples resident memory once a second for ten seconds and measures scheduled CPU time. It excludes the shell and compositor.

## Settings

Right-click the widget to open its settings. In `config.toml`, these keys belong under `[plugin_settings."hau/workspace-icons"]`.

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `show_empty` | `bool` | `true` | Reserve numbered slots even when no window is open. When off, keep only occupied or active workspaces. |
| `empty_count` | `int` | `10` | Last reserved slot, starting at 1 (1–10). Applies only when `show_empty` is on. |
| `workspace_names` | `string_map` | `{}` | Custom labels keyed by workspace ID or Hyprland name. The ID takes precedence; e.g. `{ "1" = "Web" }`. |
| `number_animation_duration` | `int` | `120` | Super-key hint transition in milliseconds (0–800, step 10); `0` switches instantly. |
| `animation_duration` | `int` | `200` | Focus and hover transition in milliseconds (0–800). |
| `pill_height` | `int` | `26` | Workspace pill height (18–30 px). |
| `active_pill_size` | `double` | `1.65` | Active pill minimum width as a multiple of its height (0.5–4.0). |
| `inactive_pill_size` | `double` | `1.0` | Inactive pill minimum width as a multiple of its height (0.5–4.0). |
| `pill_radius` | `int` | `13` | Workspace corner radius (0–30 px), capped at half the pill height. |
| `pill_gap` | `int` | `4` | Gap between ordinary workspace pills (0–16 px). |
| `active_color` | `color` | `primary` | Active workspace background. |
| `occupied_color` | `color` | `surface_container/0.35` | Inactive occupied workspace background. |
| `empty_color` | `color` | `surface_container/0.15` | Inactive empty workspace background. |
| `active_text_color` | `color` | `on_primary` | Active workspace text and fallback glyph. |
| `text_color` | `color` | `on_surface` | Inactive workspace text and fallback glyph. |

The scratchpad has independent appearance settings:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `scratchpad_label` | `string` | `"Scratchpad"` | Text beside the icon; use an empty string for an icon alone. |
| `scratchpad_gap` | `int` | `8` | Gap after the last ordinary workspace pill (0–24 px). |
| `scratchpad_icon_size` | `int` | `14` | Icon size (8–24 px), limited to the pill height minus 6 px. |
| `scratchpad_pill_height` | `int` | `22` | Scratchpad pill height (18–30 px). |
| `scratchpad_active_pill_size` | `double` | `1.0` | Active minimum width as a multiple of scratchpad height (0.5–4.0). |
| `scratchpad_inactive_pill_size` | `double` | `1.0` | Inactive minimum width as a multiple of scratchpad height (0.5–4.0). |
| `scratchpad_pill_radius` | `int` | `11` | Corner radius (0–30 px), capped at half the scratchpad height. |
| `scratchpad_active_color` | `color` | `primary` | Open scratchpad background. |
| `scratchpad_inactive_color` | `color` | `surface_container` | Inactive scratchpad background. |
| `scratchpad_active_text_color` | `color` | `on_primary` | Open scratchpad text and fallback glyph. |
| `scratchpad_text_color` | `color` | `on_surface` | Inactive scratchpad text and fallback glyph. |

## IPC

Send commands to the widget instance on the focused output:

```sh
noctalia msg plugin hau/workspace-icons:bar focused focus 2
noctalia msg plugin hau/workspace-icons:bar focused next
noctalia msg plugin hau/workspace-icons:bar focused prev
noctalia msg plugin hau/workspace-icons:bar focused refresh
```

`focus` accepts the numeric ID of a displayed pill; `focus 0` toggles the scratchpad when its pill is shown. `refresh` requests a new workspace snapshot without restarting the helper.

## CREDITS

- **[hauau](https://github.com/hauau)** — Workspace Icons. The plugin, Rust helper, bridge and benchmark use [GPL-3.0-only](LICENSE). The separate presentation in `demo/` uses the [MIT license](demo/LICENSE).
- **[Remotion](https://www.remotion.dev/)** — Build tool for the film, under its [own license](https://www.remotion.dev/docs/license). The standalone page contains the exported frames and first-party playback code, not the Remotion or React runtime. To rebuild it, run `npm ci && npm run build` in `demo/`.
