# Threshold: design

Threshold counts the days you spend in each country, from your iPhone's location and from the photos you already have. It is free and open source, it has no server, no account and no analytics, and nothing it knows leaves the phone.

## Principles

1. **Never guess in silence.** Other apps assume that you stayed where your last photo was. Threshold shows which days it saw, which it inferred and which it does not know, and it gives a range when a doubt could change a count.
2. **The user wins.** A correction by hand always beats the evidence, and one tap goes back to the evidence.
3. **Every number can be opened.** From a count to its days, from a day to its proofs.
4. **It informs, it does not advise.** A day count is one test among others in most tax laws. Every preset names its official source and the date on which it was read.

## How a day is decided

- A day is a civil date at the place where you were, not where the phone is now. A photo taken at 23:50 in New York belongs to that date in New York.
- **Manual**: an override exists. It gives the countries, in the order of the day. An empty list means the day counts nowhere.
- **Observed**: at least one sighting. The countries are those of the sightings, in order of time, without repeats next to each other; a return the same day keeps the last position (CH, FR, CH gives FR, CH), because the end of the day matters for midnight rules.
- **Inferred**: a gap of at most `longestInferredGap` days (14 by default), with the same country on both sides: the last country of the day before, and the first country of the day after. It counts.
- **Unresolved**: any other gap. It does not count. `candidates` holds the countries of both sides (one when they are the same). Rules show "112, up to 115".
- **From the last evidence to today**, the days repeat the last country as inferred, for at most `longestInferredGap` days, then unresolved. Location tracking confirms them.
- **Empty**: before the first evidence, and after today.
- An override is evidence for the gaps next to it. International waters is a country code of its own (`XZ`); it never counts for a rule.

## Impossible sightings

A photo someone sent, or a wrong clock, must not create a trip. The reducer drops a photo sighting that would need more than 1,100 km/h from both the sighting before and the one after it, when these two agree with each other. Live fixes with an accuracy worse than 5 km, and fixes within their own accuracy of a border, are not used to add a country to a day that already has one.

PhotoKit does not say who took a photo. One that reached the library more than ten minutes after it was taken counts as **received**. It is dropped when the phone has evidence of its own for that day, and none in that country from the day before to the day after; on a day that a visit covers, only that day itself helps. The reducer judges it again each time evidence arrives, because a visit that ends on Monday is what tells where Saturday was. Photos of 100 days or more that reach the library on one date are not received: they are the library of an older phone, so they are the user's own.

To judge a photo that arrives after its day was reduced, the reducer keeps one sighting for every three hours.

## Rules

- `anyPart`: every country of the day counts. `midnight`: only the last country of the day.
- `used` counts manual, observed and inferred days in the window. `possible` counts unresolved days whose candidates include one of the rule's countries. A day with two countries of the same rule counts once.
- `near`: `remaining` is at or below the largest alert of the rule that is over 0. `reached`: `used == limit`. `exceeded`: `used > limit`. With `goal == .reach`, `reached` means that the goal is met and there is no `exceeded`.
- `horizon` simulates an unbroken stay from today, day by day, with the window moving.

## Exports

- Every file comes from one `PresenceReport`, so the numbers agree. It covers a period up to today, and can leave countries out: the file then says how many days it leaves out, never where they were.
- A day to check is marked in every file, whether it counts in a country or not.
- Positions are never in a file, except in the PDF when the user asks for them, rounded to two decimals. The picture has no date and no town.
- The PDF is for an official: impersonal, black on white, its own language. It uses Helvetica Neue, because the equal-width digits of the system font do not copy well from a PDF.
- The first three columns of the daily CSV keep their codes in every language: the import reads them.

## Look

The mosaic is the signature: one square per day, in the colour of its country. Colour belongs to the countries only; the interface itself is ink on ground (`Palette`), and so is the accent colour. Switches and sliders take `Palette.control`, or their white knob would vanish in the dark. Numbers are large and tabular. Native controls and iOS 26 materials everywhere else: `NavigationStack`, `List`, `.glassEffect` only where the system would use it. Light and dark, Dynamic Type up to the accessibility sizes, VoiceOver labels that say the numbers, Reduce Motion respected. No emoji except country flags. No text under 11 pt.

Voice: plain, short, sentence case, the words of the user ("days left", "to check"), never of the code ("ledger", "sighting", "override"). In French, "tu". A button says what it does.

## Parts

| Folder | What |
|---|---|
| `ThresholdKit/` | Models, day ledger, rules, borders, storage. Foundation only, tested on Linux. |
| `App/Core` | `AppModel`, the one source of truth; `Router`; the root view. |
| `App/Services` | Location, photos, alerts, background tasks. |
| `App/<Screen>` | One folder per screen. Views talk to `AppModel` and `Router` only. |
| `Widgets/`, `Shared/` | Widgets; what they share with the app. |
| `Strings/` | English keys and French texts, one file per area. `Tools/strings.py` builds the catalogs. |

The app and the widgets share a snapshot through a keychain group, so a contributor needs no App Group.
