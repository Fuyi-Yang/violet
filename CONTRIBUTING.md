# Contributing to Violet

For a bug report, include your macOS version, Mac chip, display setup, steps to reproduce the problem and what you expected to happen. Try to reproduce playback issues with Ember Coast or Jade Mist so others can follow along without your personal files.

## Before opening a pull request

1. Build from a fresh checkout with `make build`. Keep local experiments under `.build/`.
2. Run `make test` and check the feature you changed. For a playback change, try importing a local video, changing its menu bar design, pausing, resuming and switching back to a starter theme.
3. Explain the change, the checks you ran and which Mac you used. Call out any behavior you could not test.
4. Review `git diff --cached --stat` and the staged content for private paths, credentials and unintended files. Check screenshots and logs for identifying information.

## Artwork and examples

Use media you created or have permission to redistribute. Keep personal theme libraries, third-party characters, traced artwork and unlicensed images out of patches, examples and issue attachments. If you propose a new asset, include its source, author, redistribution terms and any required notice. Prefer a small example that contributors can reproduce from source.

## Reproducing the starter themes

[Starter.swift](Scripts/Starter.swift) draws the terrain, trees, lighthouse and bird silhouettes. [Starter.metal](Scripts/Starter.metal) renders the light, water, mist and fireflies. Both scenes are generated locally without input images, video or sound.

On a Mac with Metal, run `./Scripts/Starter.sh --preview` to write three sample frames per scene under `.build/starters/`. Running `./Scripts/Starter.sh` without the flag replaces both MP4s in `Resources/Themes/`. Use a separate checkout for that step. The app already includes the movies, so a normal build needs no rendering.

Each silent H.264 loop contains 360 frames at 2560 × 1440 and 30 fps. Compare the rendered frames because encoder metadata can vary. To check the posters, run `make theme-tool`, then generate a fresh JPEG for each movie in a new directory.

```sh
out=$(mktemp -d)
for scene in ember-coast jade-mist; do
    .build/theme-tool poster "Resources/Themes/$scene.mp4" "$out/$scene.jpg"
done
open "$out"
```
