---
name: release
description: Prepare a release of this LosslessSwitcher fork - set the version, build a universal app, zip it, check it against what the in-app updater accepts, and draft release notes. Use when the user wants to make, cut, build or check a release, or bump the version. The user commits and publishes.
argument-hint: "[version]"
---

# Release

The user commits, pushes and publishes. Never run `git commit`, `git tag`, `git push`, `gh release create`, `gh release edit` or `gh release upload` here, and don't open pull requests. Hand over the commands instead.

All steps go through `.claude/skills/release/scripts/release.sh`. It stops at the first failed check. Fix the cause; don't work around a check, because the updater in `Quality/Updater.swift` refuses releases that break these rules.

1. **Version.** Run `release.sh status`. Use the version the user gave. If they gave none, look at the commits since the published tag and suggest one: last number for fixes, middle number for features. Ask before going on.
2. **Bump.** Run `release.sh bump <version>`. Skip this if the project already has that version and it is not published.
3. **Build and check.** Run `release.sh build` (allow 10 minutes). The zip goes to `build/release/`, which git ignores. If it fails on code, report the errors.
4. **Notes.** Write `build/release/notes-<version>.md`. Take the layout and the Installing section from the last release (`gh release view --repo nickburress2k2/LosslessSwitcher --json body --jq .body`), and update anything in it that no longer holds. List only what users will notice, from `git log` and `git diff` since the published tag. The updater shows this text as is, without rendering Markdown, so keep it plain. Update `README.md` if it no longer matches the app.
5. **Hand over.** Show the notes, list the changed files, and ask the user to try the built app, commit and push. The app is `build/DerivedData/Build/Products/Release/LosslessSwitcher.app`. Don't launch it yourself without asking: it changes the sample rate of the user's audio device and asks to quit their running copy.
6. **Ready.** Once they have pushed, run `release.sh ready`. It checks that the zip was built from exactly what was pushed, then prints the publish command. Give that command to the user to run. If source files changed since the build, go back to step 3.
7. **After publishing.** When the user says it is published, run `release.sh published`. It checks that GitHub serves the same zip as the latest release.

Say plainly what was not tested. The checks cover packaging, not whether the app switches sample rates correctly.

If `Quality/Updater.swift` changes which releases it accepts, update the script to match.
