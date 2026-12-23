# Thumbless

Free Wispr Flow-style dictation for iPhone: a keyboard that looks like the stock iOS English keyboard, with a mic key that sends your voice to Whisper and types the result. No word limits, no subscription.

| Typing | Dictating | 123 page |
|---|---|---|
| ![](docs/1-letters-light.png) | ![](docs/3-recording-light.png) | ![](docs/4-numbers-light-globe.png) |

Rendered by the test suite (**Actions > iOS build**). The `snapshots` and `snapshots-duo` branches hold the latest, with real simulator screenshots.

## How it works

iOS doesn't let keyboards use the microphone, so Thumbless works the same way Wispr Flow does:

1. Tap the mic, right of the space bar. If the mic isn't ready yet, the Thumbless app opens and starts listening.
2. Go back to the app you were in, using the back arrow at the top left or a swipe along the bottom edge.
3. Your words appear where the cursor is while you talk. Tap the red stop button, or any key, to finish. A slower, more accurate pass then corrects them.
4. For the next 10 minutes (adjustable) the mic works straight from the keyboard. **Keep the mic ready** on the Talk screen does the same ahead of time.

Transcription runs on the iPhone with WhisperKit: free, unlimited and offline. There is nothing to choose: Thumbless picks the best model the phone can run (Whisper large-v3 turbo on iPhone 13 Pro, 14 and newer with 6 GB of memory) for the finished text, and a small quick one for the live words. Both get a built-in list of tech names and slang, plus your own words. **AI cleanup** is optional; it sends the text to Groq with your own key and rewrites rambling speech.

## Style

The Style screen shows a sample that changes as you do. Start from Formal, Casual (the default) or Very casual, then change:

- **Commas**: automatic, or only when you say "comma"
- **Periods**: automatic, a new line instead, or only when you say "period"; and whether the very last one is kept (off by default)
- Question marks, exclamation marks, all lowercase, and removing um and uh

Saying "comma", "period", "question mark", "exclamation mark", "new line" or "new paragraph" works in every style.

## Keyboard features (modeled on the stock iPhone keyboard)

- QWERTY, 123 and #+= pages with the key sizes measured from Apple's keyboard on iOS 27, light and dark mode, on every iPhone including the iPhone Duo
- Letter bubbles on press, long-press accents (è é ê …), and shift / double-tap caps lock
- Auto-capitalization, the "." double-space shortcut, delete repeat that speeds up to whole words, and hold space for the trackpad cursor
- Slide from 123 to a symbol and release to type it and return to letters
- A suggestions bar (spelling and completions from iOS's word list), key clicks and haptics
- Globe key on iPhones that need it (tap: next keyboard, hold: list)

Not included, because iOS doesn't give third-party keyboards these: the system's own autocorrect and predictive text, swipe typing, and the emoji keyboard (use the globe key). The system mic shown under keyboards on Face ID iPhones still launches Apple dictation, so use Thumbless's mic key right of the space bar instead.

## Install on your iPhone (no Mac needed)

GitHub's Mac runners build the app and upload it to TestFlight. You need an Apple Developer Program membership (US$99 a year, or the local equivalent). Without a Mac, there's no free way to install your own app on an iPhone.

1. **developer.apple.com > Identifiers > +**: register the App Group `group.com.alexmagri.utter`, then the App IDs `com.alexmagri.utter` and `com.alexmagri.utter.keyboard`. On both App IDs tick **App Groups**, click **Configure** and select that group. The API key can't do this part, and the upload fails without it.
2. **App Store Connect > Apps > + > New App**: iOS, any unique name, bundle ID `com.alexmagri.utter`, SKU `utter`.
3. **App Store Connect > Users and Access > Integrations > App Store Connect API**: create a key with the **Admin** role (needed for cloud signing) and download the `.p8` file.
4. In this GitHub repo, go to **Settings > Secrets and variables > Actions** and add:
   - `APPLE_TEAM_ID`: your 10-character team ID (developer.apple.com > Membership)
   - `ASC_KEY_ID`: the key's ID
   - `ASC_ISSUER_ID`: the issuer ID shown above the keys list
   - `ASC_KEY_P8`: the full contents of the `.p8` file
5. **Actions > TestFlight > Run workflow**. When it finishes, run **Actions > TestFlight testers and status**: it makes the account holder an internal tester and shows whether the build is ready. Then install Thumbless from the TestFlight app.

With a Mac instead: `brew install xcodegen && xcodegen generate`, open `Thumbless.xcodeproj`, set your team, and run on your phone.

## First run

Open Thumbless and work through **Finish setting up**. Each step ticks itself off:

1. **Voice model**: one download of up to 800 MB. The first load can take a few minutes while iOS prepares it.
2. **Microphone**: allow it.
3. **Thumbless keyboard** and **Full Access**: turn both on in Settings. The keyboard needs Full Access to talk to the app.

Then add names Thumbless gets wrong on the **Words** screen.

## Project layout

- `App/`: the companion app (recording, WhisperKit, and the Talk, Style, Words and Settings screens)
- `Keyboard/`: the keyboard extension (layout, keys, touch handling, suggestion bar)
- `Shared/`: settings, text styling and app-keyboard messaging (App Group + Darwin notifications)
- `Tests/`: text styling and layout tests, plus PNG snapshots of the keyboard
- `UITests/`: dictates through the real keyboard on a simulator; run it with `scripts/ui_test.sh "iPhone Duo"`
- `scripts/speech_eval.py`: measures accuracy on accented, fast, slangy and technical speech (**Actions > Speech eval**)
- `project.yml`: XcodeGen spec; the `.xcodeproj` is generated
