# Pictures of the README

| File | What |
|---|---|
| `home.png` | Home |
| `map.png` | Map |
| `calendar.png` | Calendar |

Use only the made-up year of `SampleData`, never a real history. `Tools/run-simulator.sh path/to/Threshold.app` takes the pictures of the screens and leaves them in `build/shots/`; with `iPad` as its second argument, it also takes the widgets. They come from a page of the debug app (`App/Debug/WidgetGallery.swift`) that draws each one at its real size.

To make the three files from `build/shots/`, with ImageMagick:

```sh
for s in home map calendar; do magick build/shots/iPhone-$s.png -shave 6x6 -resize 600x +dither -colors 256 docs/screens/$s.png; done
```

The three pictures must have the same size, because the README shows them side by side.
