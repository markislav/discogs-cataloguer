# Discogs Cataloguer (iOS)

An iPhone app that photographs a record, CD, cassette or DVD, works out the **exact Discogs
release** (the specific pressing, not just the album), asks you a follow-up question when the
photos aren't enough, and adds the release to your Discogs collection.

## How it works

1. **Photograph** the item. The Scan screen suggests shots: front, back, labels, runout/matrix,
   barcode and extras such as the obi, spine or J-card. Barcodes are read on the phone with Vision.
2. **Identify.** The photos go to Claude (`claude-opus-5-5`, with adaptive thinking and high effort),
   which has these tools:
   - `discogs_search`: search by barcode, catalogue number, label, artist, title, format or country
   - `discogs_master_versions`: list every pressing of a master, filtered by format and country
   - `discogs_get_release`: read a candidate's identifiers (matrix/runout, barcode, rights society,
     pressing plant), formats and notes
   - `ask_user`: stops and asks you one specific question, with answer buttons ("UK / Germany / Europe")
     and, when needed, an exact photo request ("the runout on side A, angled to catch the light")
   - `submit_identification`: proposes a release with a confidence level, the evidence that
     matched, what is still unconfirmed, and other candidates
3. **Review.** You see the cover, labels, formats and Discogs identifiers. You can then add it,
   pick one of the other candidates, or tap **Not this pressing…** and say what's different.
   The agent picks up your feedback and keeps searching.
4. **Add.** Choose a collection folder and optionally set Media/Sleeve condition and notes.
   These are your own Discogs custom fields, loaded live. The app warns you if you already own a copy.
   Each item you add is also logged on the **Catalogued** tab.

## Setup

Requirements: Xcode 16+ and iOS 17+.

1. Open `DiscogsCataloguer.xcodeproj`. If it won't open, run `brew install xcodegen && xcodegen`
   in this folder to generate a new project from `project.yml`.
2. Under Signing & Capabilities, choose your Team and change the bundle ID from `com.example.…`.
3. Run the app on your iPhone. The camera doesn't work in the Simulator, so it opens the photo library there instead.
4. In the app's **Settings** tab:
   - Discogs: generate a personal access token at discogs.com → Settings → Developers, paste it,
     and tap **Connect account**. Items are added to the account that owns the token.
   - Claude: paste an API key from the Claude Console.

Both credentials are stored in the iOS Keychain on the device.

## Project layout

```
Packages/CatalogCore/            Platform-independent logic. Unit-tested; builds on Linux too
  AnthropicClient.swift          Raw-HTTP Messages API client (retries, refusal fallbacks)
  DiscogsClient.swift            Discogs API: search, releases, master versions, collection, fields
  IdentificationEngine.swift     Manual tool-use loop; pauses on ask_user / submit_identification
  Prompts.swift                  System prompt and tool schemas: the identification strategy
DiscogsCataloguer/               SwiftUI app
  Views/ScanView, IdentifyView, AddToCollectionSheet, HistoryView, SettingsView
  Services/IdentifyViewModel, ImageTools (resize + Vision barcodes), Keychain, AppSettings
```

Run the core tests with `cd Packages/CatalogCore && swift test`.

## Notes and limits

- **Cost:** each identification sends 2 to 6 photos and usually makes 3 to 10 model calls.
  Prompt caching is on, so the photos are re-read from the cache on later turns.
- **Discogs rate limit:** 60 requests per minute. The client waits and retries when it gets a 429.
- **Distribution:** the API key lives on the phone, which is fine for personal use. If you ship the
  app to other people, put the Claude call behind your own server.
- The model can be changed in Settings. Refusal fallbacks (`fallbacks: "default"`) are enabled,
  so if the model declines a request, the API retries it on a fallback model.
