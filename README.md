<div align="center">

# nofear

Cursor-tracking eye shaders for [Ghostty 1.3+](https://ghostty.org/), inspired by `cowsay -f eyes` and the 90s NO FEAR brand.<br>
Follows your cursor smoothly, blinks naturally, and adapts to dark and light themes.

</div>

https://github.com/user-attachments/assets/5ed99e67-1bda-4457-bf8f-dc679f145938

<p align="center">
  <strong><a href="https://www.threerockstudios.com/nofear">Try all 8 styles live in your browser → threerockstudios.com/nofear</a></strong>
  <br>
  <sub><a href="#nofear-for-macos">macOS App</a> · <a href="#shaders">All 8 Shaders</a> · <a href="#manual-install-linux--cli">Manual Install</a></sub>
</p>

## NoFear for macOS

The easiest way to use these shaders on macOS is **NoFear** — a free, open-source, native macOS app that switches styles in one click and customizes everything live without editing GLSL or touching your Ghostty config by hand.

<div align="center">
  <a href="https://www.threerockstudios.com/nofear/download/macos">
    <img src="previews/app-icon.png" alt="NoFear for macOS" width="84">
  </a>
  <br>
  <a href="https://www.threerockstudios.com/nofear/download/macos">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="previews/download-macos-white.svg">
      <source media="(prefers-color-scheme: light)" srcset="previews/download-macos-black.svg">
      <img src="previews/download-macos-black.svg" alt="Download for macOS" height="44">
    </picture>
  </a>
  <br>
  <sub>Free · <a href="macos/">Open Source</a> · macOS 13+ Universal · Apple Notarized · <a href="https://www.threerockstudios.com/nofear">Website</a></sub>
</div>

<br>

![NoFear macOS Studio and all 8 eye styles](previews/studio.png)

- **Instant 1-click switching** across all 8 eye styles with safe automatic config backup.
- **Live customization** for iris & brow colors, ASCII pupil style (`None` / `*` / `·` / `█`), intensity, size, opacity, and blink cadence (`Off` / `Rare` / `Normal`).
- **Separate Dark & Light presets** compiled into a single adaptive Ghostty shader that follows your terminal theme automatically.

## Shaders

All 8 shaders are self-contained, zero-dependency GLSL files that render cleanly behind terminal text and never tint your active cursor.

| # | Shader | Character | Preview |
| :-: | :--- | :--- | :---: |
| 1 | [`cowsay-eyes-red.glsl`](shaders/cowsay-eyes-red.glsl) | Classic `eyes.cow` 3/4 scowl with ruby-red irises | [png](previews/cowsay-eyes-red.png) · [gif](previews/cowsay-eyes-red.gif) |
| 2 | [`cowsay-eyes.glsl`](shaders/cowsay-eyes.glsl) | Classic `eyes.cow` silhouette with cool teal irises | [png](previews/cowsay-eyes.png) · [gif](previews/cowsay-eyes.gif) |
| 3 | [`cowsay-eyes-nofear.glsl`](shaders/cowsay-eyes-nofear.glsl) | `eyes.cow` proportions with obsidian NO FEAR brows | [png](previews/cowsay-eyes-nofear.png) · [gif](previews/cowsay-eyes-nofear.gif) |
| 4 | [`nofear-twin.glsl`](shaders/nofear-twin.glsl) | Symmetric V-angled 90s NO FEAR brush-ink eyes | [png](previews/nofear-twin.png) · [gif](previews/nofear-twin.gif) |
| 5 | [`nofear-perspective.glsl`](shaders/nofear-perspective.glsl) | Left-dominant 3/4 perspective with sweeping horn-hook brow | [png](previews/nofear-perspective.png) · [gif](previews/nofear-perspective.gif) |
| 6 | [`nofear-perspective-right.glsl`](shaders/nofear-perspective-right.glsl) | Right-dominant 3/4 perspective with outer-right horn-hook brow | [png](previews/nofear-perspective-right.png) · [gif](previews/nofear-perspective-right.gif) |
| 7 | [`nofear-cocked.glsl`](shaders/nofear-cocked.glsl) | Asymmetric raised-brow skeptic glare | [png](previews/nofear-cocked.png) · [gif](previews/nofear-cocked.gif) |
| 8 | [`cowsay-eyes-ascii.glsl`](shaders/cowsay-eyes-ascii.glsl) | Classic 48×9 `cowsay -f eyes` in Retina vector SDF CRT phosphor green | [png](previews/cowsay-eyes-ascii.png) · [gif](previews/cowsay-eyes-ascii.gif) |

<details>
<summary>All 8 animated previews (GIFs)</summary>

> [!NOTE]
> GIFs are limited to 256 colors — open the **png** links above for full Retina quality, or try all 8 live at [threerockstudios.com/nofear](https://www.threerockstudios.com/nofear).

#### 1. `cowsay-eyes-red`
![cowsay-eyes-red](previews/cowsay-eyes-red.gif)

#### 2. `cowsay-eyes`
![cowsay-eyes](previews/cowsay-eyes.gif)

#### 3. `cowsay-eyes-nofear`
![cowsay-eyes-nofear](previews/cowsay-eyes-nofear.gif)

#### 4. `nofear-twin`
![nofear-twin](previews/nofear-twin.gif)

#### 5. `nofear-perspective`
![nofear-perspective](previews/nofear-perspective.gif)

#### 6. `nofear-perspective-right`
![nofear-perspective-right](previews/nofear-perspective-right.gif)

#### 7. `nofear-cocked`
![nofear-cocked](previews/nofear-cocked.gif)

#### 8. `cowsay-eyes-ascii`
![cowsay-eyes-ascii](previews/cowsay-eyes-ascii.gif)

</details>

## Manual Install (Linux / CLI)

Copy the shaders to your Ghostty config directory:

```bash
git clone https://github.com/threerockstudios/nofear.git
mkdir -p ~/.config/ghostty/shaders
cp nofear/shaders/*.glsl ~/.config/ghostty/shaders/
```

Enable one in `~/.config/ghostty/config`:

```ini
custom-shader = shaders/cowsay-eyes-red.glsl
# custom-shader = shaders/cowsay-eyes.glsl
# custom-shader = shaders/cowsay-eyes-nofear.glsl
# custom-shader = shaders/nofear-twin.glsl
# custom-shader = shaders/nofear-perspective.glsl
# custom-shader = shaders/nofear-perspective-right.glsl
# custom-shader = shaders/nofear-cocked.glsl
# custom-shader = shaders/cowsay-eyes-ascii.glsl
custom-shader-animation = true
```

Reload Ghostty with `⌘⇧,` (macOS) or `Ctrl+Shift+,` (Linux). For motion curves, compositing, and SPIR-V details, see [TECHNICAL.md](TECHNICAL.md).

## Inspiration

This pack started from the classic `cowsay -f eyes` ASCII art (`eyes.cow`), combined with the 90s NO FEAR brand's eye geometry and `watchful-eyes.glsl`.

<p align="center">
  <img src="previews/inspiration-cowsay.png" alt="cowsay -f eyes" width="360">
  <img src="previews/inspiration-nofear.jpg" alt="90s NO FEAR eyes" width="288">
</p>

## Credits

- **[@cmgriffing](https://x.com/cmgriffing)** for sharing the original [watchful-eyes](https://github.com/cmgriffing/ghostty-shaders/blob/main/watchful-eyes.glsl) shader live on stream when asked.
- [MIT License](LICENSE).
