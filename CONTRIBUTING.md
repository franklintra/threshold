# Contribute to Threshold

Read [docs/design.md](docs/design.md) first. It decides how a day is counted and how the app looks.

This repository is public. Do not put personal data, a team ID or a real travel history in code, tests, pictures, commits or issues. Use `SampleData` for examples.

## Add or correct a rule preset

The presets are in `ThresholdKit/Sources/ThresholdKit/Rules/RuleCatalog.swift`.

1. Find the **official source**: the law, the tax office or the immigration office. A blog, an adviser's page or Wikipedia is not enough.
2. Read these points in the source:
   - the number of days, and whether the limit itself is still allowed. "More than 183 days" and "183 days or more" differ by one day: `limit` is the last number of days that is still within the rule.
   - the window: a calendar year, another tax year, or the last days or months.
   - the days that count: any part of a day, or only midnights.
3. Add a `RulePreset`. Copy the form of the presets around it.
   - `id`: short and permanent. The rules that people saved refer to it, so never rename one.
   - `name` and `summary`: plain English. The summary has two sentences at most. It says what the law counts, and what else it looks at.
   - `source`: the exact page, not the home page of the office.
   - `checked`: the date on which you read the source.
4. Add the French texts of `name` and `summary` to `Strings/rules.json`. If you do not speak French, say so in the pull request.
5. Add a test for the last day within the limit and for the day after it.
6. In the pull request, quote the sentence of the source that gives the number.

To correct a preset, also update `checked`.

## Texts and translations

Every text in the app is an English key with its French text, in `Strings/<area>.json`. The texts of a feature go in the file of its area.

- Write short sentences with the words of the user: "days left", not "remaining quota". In French, use "tu".
- Do not build a sentence from translated pieces. Write one key for the whole sentence.
- A text with a number needs its plural forms. The top of `Tools/strings.py` shows how to write them.
- To find the missing texts, run `python3 Tools/strings.py --check`.

A new language needs changes in `Tools/strings.py`, which knows only English and French today, and in `project.yml` (`CFBundleLocalizations`). Open an issue before you translate, so that the tool is ready first.

## Run the tests

`ThresholdKit` holds the day count, the rules and the borders. It has no Apple framework, so its tests run on a Mac and on Linux:

```sh
swift test --package-path ThresholdKit
```

Without Swift on your machine, use Docker:

```sh
docker run --rm -v "$PWD/ThresholdKit:/kit" -w /kit swift:6.2 swift test
```

On a Mac with Xcode, check the types of the app and the widgets in seconds:

```sh
Tools/typecheck.sh App Widgets
```

[README.md](README.md#install-it-on-your-iphone) explains how to build the app.

## Send a change

- One subject per pull request.
- Use [Conventional Commits](https://www.conventionalcommits.org), such as `feat(rules): add the Portuguese tax year`.
- No third-party package, and no network call in the app.
- For a change on screen, add a picture in light and in dark mode, made with the sample data.
- Do not commit the Xcode project. Edit `project.yml`, then run `xcodegen generate`.
