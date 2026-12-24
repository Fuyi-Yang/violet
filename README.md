# Violet

Play a video behind your Mac’s desktop icons and give each wallpaper its own animated menu bar.

<p align="center">
  <img src="docs/images/violet-reverie.gif" width="100%" alt="Violet Reverie with purple light swirling around a figure beneath the Starlight menu bar">
  <br>
  <em>Violet Reverie with Starlight. The menu labels are simulated.</em>
</p>

<p align="center">
  <img src="docs/images/starlight.gif" width="100%" alt="A shooting star crosses the Starlight menu bar above swaying ornaments and a constellation">
  <br>
  <em>Starlight up close. A shooting star crosses the menu bar every four seconds.</em>
</p>

To try this effect on either included wallpaper or your own video, open **Customize Overlay…** and choose **Starlight** under **Design**. The full Violet Reverie movie is separate from the app.

## Build and run

Violet targets **macOS 14 or later**. Apple Silicon is the primary platform. Intel support is experimental. See the [test record](docs/testing.md) for the configurations checked so far.

This release builds from source. Install Apple’s Command Line Tools with `xcode-select --install` if needed. From the repository root, run the following commands.

```sh
make build
open .build/build/Violet.app
```

The first command compiles both architectures, assembles the app and signs it locally. It uses the included movies and Apple frameworks. No package downloads, developer account or external media are required for the build. The local signature is intended for use on the Mac that built it.

Click the crescent in the menu bar. Violet has no Dock icon. [**Ember Coast**](docs/images/ember-coast.gif) starts automatically. Choose **Backgrounds → Jade Mist** to switch to the forest scene. Violet keeps playback in sync across displays. Quit to reveal your system wallpaper again.

For a permanent installation, quit Violet first and copy the built app into Applications. Check for an existing copy before replacing anything.

## Make it yours

1. **Add a video.** Choose **Backgrounds → Add Background…** and select a self-contained MP4, MOV or M4V that your Mac can decode. Choose an initial design in the picker. Violet copies the file, mutes playback and crops the picture to fill each display.
2. **Customize the overlay.** Choose **Customize Overlay…** to change the design, three accent colors, opacity or animation speed. Edits save to the wallpaper named in the window, even if a group advances. Speed affects the artwork only. **Reset to Original** restores that wallpaper’s defaults.
3. **Rotate wallpapers.** Choose **Groups → New Group…**. Add backgrounds, set seconds per entry and choose **Save and Play**. Pause holds the timer and any fade. **Stop Group** keeps the current background playing.
4. **Remove an import.** Use **Backgrounds → Remove Current Background…**. Violet returns to Ember Coast and deletes its copy, saved overlay edits and group entries for that import. The source file stays where it was.

The nine designs are Starlight, Tides, Canopy, Silk Gradient, Petals, Rain, Snowfall, Embers and Moonlit Lotus.

**Menu Bar Style** applies across wallpapers. Choose **Theme · Animated** for movement or **Theme · Still**, **Gradient Only**, **Line Only** or **Off** for less decoration. The overlay tints system menu text and can extend just below it. It ignores clicks and hides when macOS reserves no menu bar space.

Pause, Reduce Motion and Low Power Mode keep the artwork still. Increase Contrast limits it to a line. The video can pause separately on battery or in Low Power Mode. Playback pauses when all desktops are covered. Translucent windows and exposed edges can keep a desktop visible.

## Create a theme

Use the [copyable prompt](PROMPT.md), the optional [Violet Theme skill](skills/violet-theme/SKILL.md) or the [step-by-step workshop](skills/violet-theme/references/workshop.md). The workshop starts with an included video and shows how to turn a still image into an ambient loop. The app plays finished movies. Theme creation tools run separately.

Open a `.violettheme` package through **Add Background…**. Its design and optional colors become the defaults. Your later edits stay on your Mac. Check the source rights, metadata and audio before sharing a package. Muted playback leaves any embedded audio in the file.

## Privacy and removal

Violet runs in the App Sandbox with read-only access to files you select. It has no network entitlement, tracking service or account. Animated highlights use the pointer position without recording it. The app does not capture the screen. Check the privacy settings of any separate assistant before giving it media.

**Launch at Login** is optional. Use a stable installed copy for login and check the setting after rebuilding. To uninstall, turn off login, quit Violet and move the app to Trash. To also erase imported copies and preferences, remove `~/Library/Containers/com.fuyi-yang.Violet` in Finder. This last step permanently removes the library if you empty the Trash.

## Development

Run `make test` for palette, rendering and preference checks. Read the [live test instructions](docs/testing.md) before running `make validate`. See [Contributing](CONTRIBUTING.md) for artwork provenance and [third-party notices](THIRD_PARTY_NOTICES.md) for upstream credits.

## License

Violet’s original code, theme prompt, documentation and included landscape examples are available under the [MIT License](LICENSE). The Violet Reverie wallpaper artwork is shown here for preview and is excluded from that license. See [third-party notices](THIRD_PARTY_NOTICES.md) for upstream credits and terms. Importing a file into Violet leaves its license unchanged.
