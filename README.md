<p><img src="docs/icon/light.svg" width="96" alt="The icon of Threshold: a globe made of small squares"></p>

# Threshold

Threshold is an iPhone and iPad app that counts the days you spend in each country. It uses the location of your phone and the photos you already have, and it warns you before you reach a limit, such as 183 days in a year or 90 days in the Schengen area.

It is free and open source. It has no server, no account and no analytics.

<p>
  <img src="docs/screens/home.png" width="32%" alt="Home: the days left in large type, above a mosaic with one coloured square per day of the year">
  <img src="docs/screens/calendar.png" width="32%" alt="Calendar: each day in the colour of its country">
  <img src="docs/screens/limits.png" width="32%" alt="Limits: the days used and left for each rule">
</p>
<p><img src="docs/screens/widgets.png" width="98%" alt="Widgets for the Home Screen and the Lock Screen"></p>

The pictures show a made-up year.

## What is different

- **It shows its doubts.** A day is known, inferred, or to check. A day to check counts for the most likely country, and the count says so: "116 of 183, 3 to check".
- **You have the last word.** Your correction always wins over a photo or a location, and you can go back to what the phone found.
- **You can open every number.** A count leads to its days, and a day leads to the photos and the positions behind it.
- **Nobody else gets your days.** They stay on the phone, and in your own iCloud account if you ask for it. The borders are inside the app, so it finds the country of a position without a network call.

## How a day is counted

- A day is the date at the place where you were. A photo taken in New York at 23:50 counts for that date in New York.
- By default, any part of a day counts. On a day with a border, both countries get the day. A rule can instead count only the country where you were at midnight.
- When a gap is short and you were in the same country before and after it, the days in between count for that country, and the app marks them as inferred. The longest gap is 14 days, and you can change it.
- In any other gap, each day counts for the most likely country, and the app asks you to confirm or correct it. Between two countries, the change falls in the middle of the gap.
- When you travel overnight, one day has a part in both countries even if no photo shows it. The app adds the missing country to the more likely of the two days, and marks it.
- When a single photo puts you far away between two days in the same country, someone may have sent it to you. The app asks.

[docs/design.md](docs/design.md) has the full rules.

## Install it on your iPhone

Threshold is not on the App Store. You build it yourself, and a free Apple account is enough. You need a Mac with Xcode 26 or later, and an iPhone or iPad with iOS 26 or later.

1. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`.
2. Clone the repository:

   ```sh
   git clone https://github.com/franklintra/threshold.git
   cd threshold
   ```

3. In Xcode, open Settings, then Accounts, and add your Apple account.
4. Create the file `Config/Local.xcconfig` with an identifier of your own and your team ID. Git ignores this file.

   ```
   APP_BUNDLE_ID = com.example.threshold
   DEVELOPMENT_TEAM = ABCDE12345
   ```

   If you do not know your team ID, leave out the second line. After step 5, choose your team in Xcode for both targets, under Signing & Capabilities.
5. Create the project and open it:

   ```sh
   python3 Tools/strings.py && xcodegen generate
   open Threshold.xcodeproj
   ```

6. Connect the iPhone, select it in Xcode and press Run. The first time, iOS asks you to turn on Developer Mode, then to trust your account in Settings, General, VPN & Device Management.

With a free account, the app stops opening after 7 days. Press Run again to renew it: your days stay in the app. Do not delete the app to reinstall it, because this erases them. The settings of the app can export a backup.

The copy in iCloud needs a paid Apple account. Turn on the iCloud capability of your app identifier, add `com.apple.developer.ubiquity-kvstore-identifier` to `Entitlements/Threshold.entitlements`, and set `THRESHOLD_CLOUD` to `YES` in `project.yml`. Without it, the app hides this setting.

## Privacy

- Your days, positions and limits stay in the app's own storage on your phone. A copy exists elsewhere only if you export one, if you turn on iCloud in the settings of the app, or if the backup of your phone includes the app.
- The app reads the date and the place of your photos. It never opens the pictures.
- iCloud is off at first. When it is on, iOS keeps a compressed copy of everything, places included, in your own iCloud account. Turning it off deletes that copy.
- The app makes no network call of its own. The links to official sources and to this page open in your browser.
- A backup or a CSV file that you export shows where you were. Keep it somewhere safe.

## Limits of the app

Threshold counts days. **It is not tax advice or legal advice.** Most tax laws also look at your home, your family and your work, and laws change. Each preset names its official source and the date on which someone read it. Check that source, or ask an adviser, before you decide anything.

## Roadmap

- Trip planning: see what a future trip does to each limit.
- Imports from other apps and from location histories.
- Apple Watch.
- Regions, such as the states of the United States, for rules that are not about a country.

## Contribute

The most useful contribution is a **rule preset with its official source**, for a country you know. A translation helps too. [CONTRIBUTING.md](CONTRIBUTING.md) explains both, and how to run the tests.

If a rule is wrong or a day lands in the wrong country, [open an issue](https://github.com/franklintra/threshold/issues/new/choose). Never post your real travel history there: issues are public.

## Licence

The code is under the [MIT licence](LICENSE). The border data has its own sources: see [docs/data.md](docs/data.md).
