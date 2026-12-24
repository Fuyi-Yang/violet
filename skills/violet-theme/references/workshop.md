# Violet theme workshop

Run these commands from a Violet checkout on a Mac with Apple’s Command Line Tools. The preview and still animation tools use Metal. The still animation tool also needs a hardware H.264 encoder. You can create and preview themes without installing Violet.

## Try the lighthouse scene

This example packages the included Ember Coast movie with the Tides design. Each run uses a new directory. Run the commands in one terminal session.

```sh
make theme-tool preview-theme
work=$(mktemp -d "$PWD/.build/author.XXXXXX")
movie="$PWD/Resources/Themes/ember-coast.mp4"
theme="$work/Afterglow.violettheme"
.build/theme-tool check "$movie"
.build/theme-tool pack "$movie" "$theme" "Afterglow" tides D76158 FFA849 F25E78
.build/theme-tool check "$theme"
.build/preview-theme "$theme" "$work/proof"
```

To use your own video, change `movie` to the path of a self-contained MP4, MOV or M4V. Choose a short title, a new package filename and a design from the table below. Use only media you have permission to share when distributing a package.

**Check the audio count.** A package holds a copy of the entire movie, including audio tracks and metadata. Violet mutes playback. Use a silent source for a silent package.

## Choose the menu bar

The three optional colors are left, center and right RGB highlights in six-digit hex. Omit all three to let Violet sample the movie. The design name uses lowercase letters.

| Design | Works well with |
| --- | --- |
| `tides` | Coasts, reflected light and open skies |
| `canopy` | Forests and mist |
| `silk` | Busy scenes that need a quiet gradient |
| `lotus` | Moonlit water and hanging blossoms |
| `petals` | Spring gardens |
| `rain` | Rainy windows and city lights |
| `snow` | Winter scenes |
| `embers` | Fires and lanterns |
| `starlight` | Stars and night skies |

A theme is a directory ending in `.violettheme`. It contains `theme.json`, a movie named `video` with its original extension, and `preview.jpg`. For example, the lighthouse package stores these defaults.

```json
{"name":"Afterglow","art":"tides","colors":["D76158","FFA849","F25E78"]}
```

Violet saves later changes to design, colors, opacity and animation speed separately for each imported background. The package keeps its original defaults.

## Try a still image

After the lighthouse example, use the middle frame as a still. This study adds a four-second loop of water glints below the horizon and leaves the scenery still.

```sh
make animate-still
input="$work/proof/middle.png"
.build/animate-still "$input" "$work/study.mp4" --effect water \
  --region 0,0.62,1,0.38 --color FFC58E --intensity 0.8 --seconds 4 --fps 30
.build/theme-tool check "$work/study.mp4"
.build/theme-tool pack "$work/study.mp4" "$work/Study.violettheme" "Study" silk
.build/preview-theme "$work/Study.violettheme" "$work/study-preview"
```

Replace `input` with an opaque image for your own scene. Choose `motes`, `petals`, `rain`, `embers`, `snow` or `water`. Use `--region` to limit the effect or `--protect` to exclude an area. Both take x, y, width and height as fractions of the image from its upper left. Run `.build/animate-still --help` for all options.

## Review and keep the theme

1. Open `proof/desktop.png` and `proof/bar.png`. The wallpaper, artwork and Violet icon are rendered from the theme and app code. The menu labels and clock are simulated. Check the crop, text contrast and detail near the top edge.
2. Inspect `first.png`, `middle.png`, `last.png` and `seam.png` inside `proof`. The four-second `preview.gif` crosses the movie’s loop boundary at two seconds. The GIF restarts at a different point. Watch the full movie through several loops if possible. A small seam difference alone does not rule out a visible jump.
3. Review the poster inside the package. Save the finished package and any previews you want to keep outside `.build` before cleaning the checkout. Use a fresh name to avoid overwriting a previous theme.
4. To use the theme, choose **Backgrounds → Add Background…** in Violet and select the package once. Violet makes a private copy. Check that switching away and back restores the right artwork.
