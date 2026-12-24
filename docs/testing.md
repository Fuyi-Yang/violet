# Testing Violet

## Compatibility

Violet targets macOS 14 and later. The build creates a Universal executable. Each architecture has a macOS 14.0 deployment target. Building a slice verifies that it compiles and links. Run the app on the target Mac to verify playback.

| Configuration | Evidence |
| --- | --- |
| Apple Silicon, macOS 26.6.2, Swift 6.3.3 | Local build, signature verification, both starter palettes, overlay rendering and preference tests |
| macOS 14 and 15 | Runtime behavior needs confirmation |
| Intel | Experimental. Cross-compiled on Apple Silicon. No native Intel playback test yet |

The local check used an M4 Pro with a 1920 × 1080 display and a built-in display at 1512 × 982 points. The Mac was locked. The regular build launched, and the first live test reported a locked session with playback paused. Unlocked visual behavior still needs a manual check.

With desktop visibility and session activity simulated, the diagnostics app passed 95 checks across both displays. It played three complete loops without a stalled sample, switched and removed imports, advanced through groups, relaunched with two distinct overlays and reset one independently. The test opened the editor from the menu and applied values through the app’s settings handler. Use the manual steps below to check the actual controls.

A clean export of the staged files built both architectures, passed signature verification and produced a package and preview using only Ember Coast. The six still effects were also tested locally. The optional still renderer requires a Metal device and a hardware H.264 encoder.

The GitHub Actions workflow builds both slices and runs the noninteractive checks on Intel and Apple Silicon runners. Check the Actions tab for results after publication.

## Automated checks

Run `make test` for the following checks.

- Sample both movies, solid colors, gray frames and unreadable input.
- Render all nine designs in animated and still modes. Check dimensions, opacity, animation speed, spacing and menu text contrast.
- Write, reload, reset and remove settings for two independent wallpaper IDs. Check recovery from invalid preferences.

Run `make theme-tool preview-theme animate-still` and follow the [theme workshop](../skills/violet-theme/references/workshop.md) for packaging, still animation and preview checks.

## Desktop tests

The validation app uses a separate sandbox, `com.fuyi-yang.Violet.Validation`, and has no file associations. It clears only its own preferences on the first pass. Both commands below can briefly display wallpapers, menu bar decorations and the editor. Quit any other live wallpaper app for the clearest result.

- `make validate` needs an unlocked graphical session, at least one exposed desktop and a visible menu bar. Leave part of the desktop visible for the entire run. For the full animation checks, use normal motion and contrast settings, with Low Power Mode off.
- `make simulate` uses the same app and test suite with an active session and visible desktop simulated inside the validation process. It needs a graphical session. This test mode is compiled out of the regular app.

The suite runs three video loops and exercises menu geometry, overlays, pause policies, import errors, group changes, deletion and transitions. It launches the diagnostics app a second time to check that customizations persist and that resetting one wallpaper preserves the other.

## Manual checks on another Mac

1. From a new clone, build and open Violet. Confirm Ember Coast plays behind the icons and the menu bar remains readable and clickable.
2. Add a local video. Change all four controls under **Customize Overlay…**. Switch to Jade Mist and give it different settings. Add both to a short group and let it rotate twice.
3. Quit and reopen Violet. Reset one wallpaper. Confirm the other keeps its settings. Remove the import and check that the original video remains in place.
4. Try switching Spaces, covering both desktops, connecting or removing a display and locking and waking the Mac. Check Reduce Motion, contrast and battery preferences separately.
5. Report the Mac chip, OS version, display arrangement and steps to reproduce unexpected behavior. Use the bundled examples when attaching previews.
