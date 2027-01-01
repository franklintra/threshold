# Borders and time zones

`Tools/build-geo.py` builds `world.bin` and `zones.bin` (in `ThresholdKit/Sources/ThresholdKit/Resources`) from open data. It needs Python 3 only, 1.3 GB of memory, and two minutes after the downloads (350 MB, kept in `~/.cache/threshold-geo`).

## Sources

| Source | Used for | Licence |
|---|---|---|
| [geoBoundaries CGAZ](https://www.geoboundaries.org), ADM0. Runfola D. et al. (2020), "geoBoundaries: A global database of political administrative boundaries", PLoS ONE 15(4): e0231866 | Every border and nearly every coast | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| [Large Scale International Boundaries](https://geodata.state.gov) v11.4, Office of the Geographer, U.S. Department of State | The borders of Hong Kong and Macau. The land borders of CGAZ come from it too | Public domain |
| [Natural Earth](https://www.naturalearthdata.com) 5.1.2, 1:10 m map subunits and populated places | The code of each territory, some 300 small islands, towns with their time zone | Public domain |
| [tz database](https://www.iana.org/time-zones), `zone.tab` and `backward` | Time-zone places | Public domain |

CC BY asks the app to name geoBoundaries and its licence: the list of the Map tab ends with them. The files were changed: cut, relabelled and simplified.

Natural Earth alone is not enough: its borders are some hundred metres off at 1:10 m, so a place near a border can fall in the wrong country.

## What the script does

1. It gives each polygon its ISO 3166-1 alpha-2 code. A territory with a code of its own keeps it: Guadeloupe is `GP`, not `FR`; Åland is `AX`, Svalbard is `SJ`. Kosovo is `XK`.
2. It cuts the rings into arcs, one for each pair of neighbours. An arc knows the country on each side, so neighbours cannot gap or overlap.
3. It simplifies each arc once (Douglas-Peucker). Land borders keep 25 m, coasts 90 m when another country is within some 60 km, else 700 m. Each point carries the coarsest map level that needs it.
4. It lists the time-zone places: those of the tz database, and the towns of the countries that have several zones.

## Disputed places

The app must name one country for each place. This is no opinion on a claim.

- CGAZ decides in most cases: Crimea is in Ukraine, Western Sahara is `EH`, the Golan Heights are in Syria.
- The West Bank with East Jerusalem, and Gaza, are `PS`. Somaliland is `SO`.
- Northern Cyprus, the buffer zone and the British bases are `CY`.
- CGAZ keeps some small areas apart. `DISPUTED` in the script lists the country given to each.

The user can always correct a day by hand.

## Known limits

- The border in a river or a lake is the official line, but a position near it can be wrong by the accuracy of the phone. `Match.borderDistance` tells how near it is.
- The land borders of Belgium, Luxembourg and the Netherlands have fewer points in the source than the others.
- Land won from the sea after the source was made counts through the 25 km coast rule.
