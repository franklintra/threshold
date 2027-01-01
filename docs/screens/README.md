# Pictures of the README

| File | What |
|---|---|
| `home.png` | Home |
| `calendar.png` | Calendar |
| `limits.png` | Limits |
| `widgets.png` | The widgets, in one wide picture |

Use only the made-up year of `SampleData`, never a real history. `Tools/run-simulator.sh path/to/Threshold.app` takes the pictures of the screens and leaves them in `build/shots/`; with `iPad` as its second argument, it also takes the widgets. They come from a page of the debug app (`App/Debug/WidgetGallery.swift`) that draws each one at its real size.

To make the four files from `build/shots/`, with ImageMagick:

```sh
for s in home calendar limits; do magick build/shots/iPhone-$s.png -shave 6x6 -resize 600x +dither -colors 256 docs/screens/$s.png; done
magick build/shots/iPad-widgets.png -crop 1476x788+286+426 +repage -resize 1200x +dither -colors 256 docs/screens/widgets.png
```
The three phone pictures must have the same size, because the README shows them side by side.
