# Discogs Cataloguer (iOS)

An iPhone app that photographs a record, CD, cassette or DVD, works out the **exact Discogs
release** (the specific pressing, not just the album), asks you a follow-up question when the
photos aren't enough, and adds the release to your Discogs collection.

## In the store: "Do we have it?" (Check tab)

The app keeps a copy of your Discogs collection **and wantlist** on the phone. It downloads them
once (free, about 1 request per 100 items), refreshes them when they're more than 12 hours old, and
updates them whenever you add something from the app.

- **Scan barcodes:** a live camera scanner. Each barcode is looked up on Discogs and shows
  *Already have it*, *Have this album, different pressing* (with the format and year you own),
  *On your wantlist!* or *Not in your collection*. Needs signal; free.
- **Photo of a stack:** the phone reads the text on the spines (upright, and rotated either way)
  and matches artist and title against your collection. **Works offline**, and it's free. Generic titles
  like "Greatest Hits" only match when the artist matches too. Spines it can't read are listed so you can
  search them, or scan their barcodes.

## Adding to the collection (Add tab): cheapest step first

1. **Photograph** the item. The Scan screen suggests shots; a sharp barcode or back cover is usually enough.
2. **Free pass on the phone.** Apple's Vision framework reads barcodes and printed text. The app searches
   Discogs (free API) by barcode, then catalogue number, and scores every candidate pressing in code:
   barcode, catalogue number, label, country, format, year and runout text.
3. **Optional Claude read, only if step 2 finds nothing.** One Claude Haiku call transcribes the photos
   into fields (artist, title, catalogue number, runout…), typically **about $0.001** per item. There's
   no back-and-forth with Claude, and no Discogs data is sent to it. Switch it off, or leave the key empty,
   and the app asks you to type the artist and title instead, so it costs nothing.
4. **Questions chosen by code.** If several pressings still fit, the app asks the one question that
   splits them ("Which country is printed?", "Which catalogue number?", or "Type the runout"), or you
   just tap the matching pressing in the list.
5. **Add.** Review the release, choose a folder and optional condition/notes fields, and it's added to
   your Discogs collection. The cost of each item is shown at the bottom of the screen.

## Setup

Requirements: Xcode 16+ and iOS 17+.

1. Open `DiscogsCataloguer.xcodeproj`. If it won't open, run `brew install xcodegen && xcodegen`
   in this folder to generate a new project from `project.yml`.
2. Under Signing & Capabilities, choose your Team and change the bundle ID from `com.example.…`.
3. Run the app on your iPhone. The camera doesn't work in the Simulator, so it opens the photo library there instead.
4. In the app's **Settings** tab:
   - Discogs: generate a personal access token at discogs.com → Settings → Developers, paste it,
     and tap **Connect account**. Items are added to the account that owns the token.
   - Claude (optional): paste an API key from the Claude Console, for the photo-read fallback.

Both credentials are stored in the iOS Keychain on the device.

## Project layout

```
Packages/CatalogCore/            Platform-independent logic. Unit-tested; builds on Linux too
  Library.swift                  On-phone collection/wantlist, barcode ownership, spine matching
  Identifier.swift               Cheapest-first flow: search, optional photo read, questions
  Matcher.swift                  Scores candidates against the evidence; picks the next question
  Evidence.swift                 What's known about the item; candidate and question types
  PhotoReader.swift              Single Claude Haiku call with structured output
  DiscogsClient.swift            Discogs API: search, releases, collection, folders, fields
  AnthropicClient.swift          Raw-HTTP Messages API client
DiscogsCataloguer/               SwiftUI app
  Views/CheckView (barcode scanner + stack check), ScanView, IdentifyView, AddToCollectionSheet, …
  Services/LibraryStore, IdentifyViewModel, ImageTools (on-device barcodes + text), Keychain, AppSettings
```

Run the core tests with `cd Packages/CatalogCore && swift test`.

## Notes and limits

- **Cost:** items found from the barcode or phone-read text cost nothing. The Claude fallback sends
  up to 6 photos at 1,280 px (roughly 1,600 tokens each) to Claude Haiku 5.5 ($0.10 per million input
  tokens, $0.50 output): about $0.001 per item. These are estimates; the app shows the real figure.
- **Discogs rate limit:** 60 requests per minute. The client waits and retries when it gets a 429.
- **Accuracy trade-off:** pressings that differ only in faint hand-etched runouts may need you to type
  the runout, or pick from the list.
- **Distribution:** the API key lives on the phone, which is fine for personal use.
