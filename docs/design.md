# Threshold: design

Threshold counts the days you spend in each country, from your iPhone's location and from the photos you already have. It is free and open source, it has no server, no account and no analytics. What it knows stays on the phone, and in the user's own iCloud account when they turn that on.

## Principles

1. **Never guess in silence.** Threshold chooses the most likely answer, and it always shows that it is one. It tells apart the days that it saw, those that it inferred and those to check, and it says how far a doubt could change a count.
2. **The user wins.** A correction by hand always beats the evidence, and one tap goes back to the evidence.
3. **Every number can be opened.** From a count to its days, from a day to its proofs.
4. **It informs, it does not advise.** A day count is one test among others in most tax laws. Every preset names its official source and the date on which it was read.

## How a day is decided

- A day is a civil date at the place where you were, not where the phone is now. A photo taken at 23:50 in New York belongs to that date in New York.
- **Manual**: an override exists. It gives the countries, in the order of the day. An empty list means the day counts nowhere.
- **Observed**: at least one sighting. The countries are those of the sightings, in order of time, without repeats next to each other; a return the same day keeps the last position (CH, FR, CH gives FR, CH), because the end of the day matters for midnight rules.
- **Inferred**: a gap of at most `longestInferredGap` days (14 by default), with the same country on both sides: the last country of the day before, and the first country of the day after. It counts.
- **Unresolved**: any other gap, and a day that only a lone photo places (see below). It counts in its most likely country and stays **to check** until the user confirms or corrects it, which writes an override.
  - The same country A on both sides: A, however long the gap is.
  - A before and B after: the days nearer to A take A, the days nearer to B take B, and exactly one day, in the middle, holds both. When the number of days is even, it is the first day of the second half.
  - Next to an override that counts nowhere, or with no candidate: no guess, and the day counts nowhere.
  - `candidates` holds every country where the day may have been, the guess included.
- **From the last evidence to today**, the days repeat the last country as inferred, for at most `longestInferredGap` days, then as a guess. Location tracking confirms them. A guess never says where the user is now.
- **Empty**: before the first evidence, and after today.
- An override is evidence for the gaps next to it. International waters is a country code of its own (`XZ`); it never counts for a rule.

`assumed` holds the countries of a day that no proof gives: all of them on an unresolved day, and one on the day of a journey.

### The day of a journey

Two days in a row have evidence, the first ends in A, and A is not among the countries of the second, which begins in B. The journey was on one of these two days, and that day had a part in both countries. So one of them gets the country that it misses, as `assumed`; its status stays observed.

- The day with more room takes the journey: the time from the last proof in A to the end of its day, against the time from 06:00 to the first proof in B on the next day, on the clocks of each place. A tie goes to the second day.
- A day with an override never changes: the other day then takes the journey. Between two overrides nothing is added.
- When the day that takes the journey already has both countries, nothing is added.
- It never concerns international waters, nor a day next to a gap.

## Impossible sightings

A photo someone sent, or a wrong clock, must not create a trip. The reducer drops a photo sighting that would need more than 1,100 km/h from both the sighting before and the one after it, when these two agree with each other. Live fixes with an accuracy worse than 5 km, and fixes within their own accuracy of a border, are not used to add a country to a day that already has one.

A photo with an accuracy worse than 25 km was taken in a plane, or far from any antenna. The reducer drops it.

**A lone photo** can also come from a friend without looking impossible. `LedgerBuilder` sets it apart, not the reducer, so that the user still sees it. It is lone when all of this is true:

- At most two photos, within one hour, place these days in X. No live fix, no visit and no override does.
- The same other country Y is seen both in the three days before and in the three days after.
- The photo is more than 300 km from every sighting in Y around it, so a day trip over a border is never concerned.
- The user has no other days there: two other days with proofs within 50 km, not lone themselves, make it a place where one photo is enough.

The day is then to check. It takes the country that the days around it give, and X is only a candidate. When the day also has a proof of its own, it stays observed in that country, and X is a candidate there too. The reducer keeps only the two ends of a series, so a few photos taken within an hour can be lone too.

PhotoKit does not say who took a photo. One that reached the library more than ten minutes after it was taken counts as **received**. It is dropped when the phone has evidence of its own for that day, and none in that country from the day before to the day after; on a day that a visit covers, only that day itself helps. The reducer judges it again each time evidence arrives, because a visit that ends on Monday is what tells where Saturday was. Photos of 100 days or more that reach the library on one date are not received: they are the library of an older phone, so they are the user's own.

To judge a photo that arrives after its day was reduced, the reducer keeps one sighting for every three hours.

## Rules

- `anyPart`: every country of the day counts. `midnight`: only the last country of the day.
- `used` counts every day in the window that counts in one of the rule's countries, guesses included. A day with two countries of the same rule counts once.
- `unchecked` is the part of `used` that comes from guesses, and `possible` is what the other days to check could add. The count is at least `used - unchecked` and at most `used + possible`. The app shows one number, "116 of 183, 3 to check", and the detail of the rule gives the two ends.
- `near`: `remaining` is at or below the largest alert of the rule that is over 0. `reached`: `used == limit`. `exceeded`: `used > limit`. With `goal == .reach`, `reached` means that the goal is met and there is no `exceeded`.
- `horizon` simulates an unbroken stay from today, day by day, with the window moving.

## Exports

- Every file comes from one `PresenceReport`, so the numbers agree. It covers a period up to today, and can leave countries out: the file then says how many days it leaves out, never where they were.
- A day to check is marked in every file, whether it counts in a country or not.
- Positions are never in a file, except in the PDF when the user asks for them, rounded to two decimals. The picture has no date and no town.
- The PDF is for an official: impersonal, black on white, its own language. It uses Helvetica Neue, because the equal-width digits of the system font do not copy well from a PDF.
- The first three columns of the daily CSV keep their codes in every language: the import reads them. It skips the days that are inferred or unresolved, so that a guess does not come back as a correction.

## Look

The mosaic is the signature: one square per day, in the colour of its country. A full square has a proof, a pale one is inferred, and a pale one with an outline is to check. A day in two countries is cut on the diagonal, and the half without a proof is pale. Without colours, in a tinted widget, a day without a proof is a smaller square, with an outline around it when it is to check. A screen that shows these signs has a line that explains them.

The palette has twelve colours, the clearest first. The twelve countries with the most days each have one of their own, in that order the first time. A country keeps its colour while it stays among the twelve, and one that joins them takes the colour of the one that leaves. Every other country shares the colour that the countries of its years use the least.

Home has one page per year, the past on the left: a swipe or a tap on the row of years changes the page. So a quick swipe over the mosaic belongs to the pages, and a finger must rest for a moment before it reads the days.

The limits are written and tested, and hidden for now (`Shared/Features.swift`).

A country can be **visited** without a date: the user adds it on the map. It has its colour there when the map shows all years, and it counts no day, in no rule and in no export.

Colour belongs to the countries only; the interface itself is ink on ground (`Palette`), and so is the accent colour. Switches and sliders take `Palette.control`, or their white knob would vanish in the dark. Numbers are large and tabular. Native controls and iOS 26 materials everywhere else: `NavigationStack`, `List`, `.glassEffect` only where the system would use it. Light and dark, Dynamic Type up to the accessibility sizes, VoiceOver labels that say the numbers, Reduce Motion respected. No emoji except country flags. No text under 11 pt.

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

## The copy in iCloud

The file on the phone stays the one that the app reads and writes, because iOS can start it for a location without a network. After each write, `CloudStore` puts the whole archive, compressed, in the key-value store of iCloud: one value, 1 MB at most, no container.

`cloudID` in the archive says who writes the copy. A device that gets its days back from iCloud takes a new `cloudID`, so the older one sees a copy that is not its own and stops writing. Home then says it, because a copy that stops in silence is worse than none. Turning the copy on over an existing one asks first, and a new installation starts with the copy off, so an empty app never replaces a full copy.
