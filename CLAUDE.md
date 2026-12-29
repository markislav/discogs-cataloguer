# CLAUDE.md: working on Christine's Crate

This file is for Claude sessions working on this repo. It holds everything a fresh session needs: what the app is for, how to build and test it, the decisions already made and why, and the matching rules that came from real mistakes. Read it all before changing anything. The README is the public description; this is the working memory.

---

## 1. What this is and who it's for

**Christine's Crate** ("Crate" on the home screen) is an iPhone app built as a personal gift. The owner (her husband) is building it for his wife **Christine**, who digs for records, CDs, cassettes and DVDs in op shops ("Vinnies"), record fairs, market stalls and on **Facebook Marketplace and similar listing screenshots**. Her phone is an iPhone 17.

The original request: photograph a physical item, identify the **exact Discogs variant** (the specific pressing, not just the album), ask follow-up questions such as country of origin when unsure, and add it to her Discogs account. It grew from her real problem: **standing in a shop, she needs to know fast whether she already owns something.** The owner's words: "I want to build her something useful and ensure it's a genuinely better UX than manually checking Discogs and the existing cataloguing process."

What it does today:
- **Check** (tab 1, "Do I have it?"): photograph a shelf, stack, crate, haul or listing screenshot, one photo or many. It shows **On your wantlist**, then **Picks for you** (taste-led), then **You have these**, then **Also in the photos**. It also handles single items, barcode scanning and offline collection search.
- **Add** (tab 2): identify the exact pressing from photos (front, back, barcode, label, runout), asking a question when pressings still tie. Also **Add a haul**: one flat-lay photo, review, owned items unticked, add the lot.
- **My crate** (tab 3): collection stats. A hidden "record corner" illustration appears when she pulls past the bottom and holds.
- **Listening** (top of My crate, inspired by the owner's review of analogapp.co's journal, our own take): what's on the turntable, Pick me a record, listen by microphone, and a listening log. See section 8b.
- **Settings** (tab 4): Discogs token, Gemini key, Apple Intelligence, Claude key (optional), default folder.

### The vision (owner: "Ensure we're staying true to the entire vision")
1. **Taste-led picks.** Picks come from her collection: her artists, independent labels, styles and genres, plus collector want/have counts, and now her love of coloured vinyl. **Price never changes what counts as a pick.** Prices are shown for reference only. No resale or flipping flags.
2. **Shops first.** Nothing new may block on the network. The collection and wantlist live on the phone, so ownership checks work with no signal. Checks made offline finish their Discogs lookups once back online.
3. **Free.** The owner said one-off 40¢ charges are "wild" and "I'm not gonna buy Claude credits". Every scan must work at no cost. Paid AI stays optional, off by default, and last in line.
4. **Honest over clever.** Say "Not found on Discogs" or "pressing unknown" rather than guess. A wrong confident match is worse than none. The owner accepted obscure Australian pressings showing "Not found on Discogs. Tap to search."

---

## 2. How the owner works with you

- **Testing loop.** The owner can't run Xcode for you. You verify with the CI build plus unit tests, then **he tests on the phone** and sends screenshots or **screen recordings** (often with no text). To review a recording: `ffmpeg -loglevel error -i in.mp4 -vf "fps=1,scale=420:-1" dir/f_%03d.png`, then a PIL contact sheet (6 columns, 12 frames per sheet), then Read the sheets. Check every result row against the photos he attached, find each wrong or missing match, fix the cause with a test, push, and report.
- **"Don't action anything yet" / "No action yet" / "Answer, don't action"** means analyse and recommend only. No code changes and no pushes.
- He likes a short plan or options first for bigger features ("consider and let me know before action"), then says "yes do those", "build all of that in", and so on.
- He reports in brief fragments ("Misidentified ones in the collection", "I mean look..."). Look hard at what's attached.
- **Reports:** plain language, what changed, what to check on the phone, and what remains unverified. Be honest about what couldn't be tested here (for example, Discogs isn't reachable from the cloud container).
- **Push straight to `main`** after the build check passes. No pull requests unless asked. No GitHub releases (there are none). "Latest build" means the latest commit on `main`, which he pulls and runs from Xcode on his Mac.
- **Preferences:**
  - **Exclude t.A.T.u. from the opening splash** (they're the owner's records, not hers).
  - Australian English in copy is fine (colour, catalogue).
  - Keep the UI warm and personal, not a developer utility.
- He has asked whether things are getting too convoluted. The answer was: every feature still serves "photograph it, then see what she owns, wants or would love", but **screens getting crowded is the risk.** Prefer simplifying and trimming over adding. A **simplifying pass / whole-app UX audit** is planned (see section 10).

---

## 3. Build, test, ship

- **Repo:** `markislav/discogs-cataloguer` (public), branch `main`.
- **Stack:** SwiftUI, iOS 17+ deployment, built with the iOS 26 SDK (Xcode 26.x on CI), Liquid Glass. @Observable, SwiftData (CatalogEntry, the history of app-added records), Keychain, Vision and VisionKit. Swift 5 language mode (`SWIFT_VERSION = 5.0`).
- **Xcode project:** a hand-written `DiscogsCataloguer.xcodeproj` using a **file-system-synchronized group**, so new `.swift` files under `DiscogsCataloguer/` are picked up automatically. Don't edit the pbxproj to add files. `project.yml` is an XcodeGen fallback. The launch screen is `LaunchInfo.plist` at the repo root (`UILaunchScreen` → `UIColorName` LaunchBackground). The bundle ID is a `com.example.…` placeholder, and the owner signs it with his own team.
- **Core package:** `Packages/CatalogCore`, Foundation only, so it builds and tests on Linux. **All matching, taste and API logic lives here and must be unit-tested.** Run from the package directory:
  ```bash
  cd Packages/CatalogCore
  (docker info >/dev/null 2>&1 || (dockerd >/tmp/dockerd.log 2>&1 & sleep 10))
  docker run --rm -v "$PWD":/pkg -w /pkg swift:6.0-noble swift test 2>&1 | grep -E "error:|failed|Executed [0-9]+ tests" | tail -5
  ```
  At the time of writing: **125 tests, all passing.** Keep it that way.
- **App code can't be compiled in the cloud container.** The GitHub Actions workflow `.github/workflows/build.yml` does it on every push, on `macos-15-intel` (arm64 runners had capacity problems). It runs the core tests, then an unsigned simulator `xcodebuild`. On failure it writes compiler errors as **check-run annotations**: one per error, plus one titled "All errors (N)".
- **Ship loop:**
  - Commit as author `Claude <noreply@anthropic.com>` with the attribution trailers your session specifies, then `git push origin main`.
  - Poll: `gh api "repos/markislav/discogs-cataloguer/actions/runs?per_page=1" --jq '.workflow_runs[0] | "\(.head_sha[0:7]) \(.status) \(.conclusion)"'` until `completed`. **Check the SHA matches `git log -1 --format=%h`.**
  - Errors: get the job id from `actions/runs/$ID/jobs`, then `gh api repos/markislav/discogs-cataloguer/check-runs/$JOB/annotations`. Full log: `gh api repos/markislav/discogs-cataloguer/actions/jobs/$JOB/logs`.
  - A run takes about 5–9 minutes. Fix and re-push until green before reporting.
- **Repo settings can't be changed through the session proxy** (visibility, description). Give the owner the text and the steps instead.
- **Network:** `api.discogs.com` and Gemini aren't reachable from the cloud container, and Discogs search needs her token anyway. You can't test against live APIs; write tests with stub `DiscogsSearching` implementations and realistic Discogs-shaped data.

### Photos from another app
`christinescrate://check-photo` (declared in `LaunchInfo.plist`) opens Check with the photo on the clipboard as a new check. The link carries no data, and iOS asks before Crate can paste. The traffic is one way: Crate gets no resale or price features from it (section 1). If the clipboard has no photo (or she denies the paste) an alert says so. A photo that arrives before the collection has downloaded waits, with an alert, and opens once it has. **Not yet tried on a phone.**

### Cover sizes
`DiscogsItem.thumb` is Discogs' 150 px thumbnail; `cover` is the full-size `cover_image` (Library version 3). Use `largeCover` (cover, else thumb) for anything bigger than a list row: the splash sleeves, NOW PLAYING, the big My crate tiles. Keep `thumb` for rows and the banner, where full size would only cost data. The splash pre-fetches its covers when it picks them, so the next opening is sharp.

### Gotchas that have bitten before
- **`Content` name clash:** CatalogCore exports `public enum Content` (AnthropicClient). Any `ViewModifier` in a file that imports CatalogCore must write `func body(content: Self.Content)`.
- **Apple's `LibraryItem` clash:** the library model is called `DiscogsItem` for this reason.
- **Type-checker timeouts:** big literal expressions (JSONValue dictionaries, arc maths) time out or turn ambiguous (`cos`, `/`). Use explicit `CGFloat` lets and helpers such as `.str` / `.num`.
- **Synthesized `Codable` requires every non-optional key.** New fields on saved types (`SeenItem`, `SpineResult`, `ShelfFinding`, `DiscogsItem`, `Library`) must be **Optional** or use a custom `init(from:)`. Old checks and libraries are saved on her phone.
- **Python `str.replace` edits replace every occurrence.** Assert `s.count(old) == 1` first. A duplicate once landed a rule in the wrong function.
- **Test class names must be unique** across test files (a `CoverTextTests` clash happened).
- **Never filter or sort the whole collection inside a SwiftUI `body`.** `NavigationLink { destination }` builds its destination while drawing, so My crate once ran 35 full filter-and-sorts per draw (every format, artist, style and label row, plus its cover fan) and froze for seconds on her 1,200 records. Rows use `NavigationLink(value: Drill)`; cover fans and counts are worked out with `CrateStats` off the main thread (`examples`, `colouredCount`); `LibraryStore.setLibrary` rebuilds index, taste and stats in a detached task.
- **`DiscogsSearching`** is the protocol the advisor and identifier use. New Discogs calls they need go on it **with a default implementation in an extension**, so test stubs keep compiling (see `masterVersions`).

---

## 4. Who reads the photos (the free-first chain)

Order is fixed (`AppSettings.photoReaders()`): **Gemini, then Apple Intelligence, then Claude.**

1. **Gemini Flash-Lite**, the first reader for **every** scan (shelves, hauls, single items, listings). The owner's instruction: "let's have flash-lite be the first option for all scans in the app".
   - Model alias `gemini-flash-lite-latest`, falling back to `gemini-2.5-flash-lite` on 404. Third-party reports put the free tier at roughly 500 requests a day for Flash-Lite versus about 20 for Flash. Unverified.
   - Use a key from Google AI Studio with **no billing**, so it can never charge.
   - `SeenItems` reads a whole photo in **one request** and returns per item: artist, title, catalogue number, barcode, format, **vinyl_colour**, and `box_2d` ([ymin, xmin, ymax, xmax] on a 0–1000 scale). The box is converted to Vision's bottom-left `Box(x: xmin, y: 1 - ymax, …)`.
   - Prompt rules: only text it can read (a title recognised from the art is allowed, flagged `title_printed: false`), "" when unsure, don't add the label as the artist, names exactly as printed in any script with the romanised form after " = ", and don't guess colour from cover art.
   - Errors: 429 means quota, 401/403 means a bad key, 5xx is retried. Its own limiter allows 4 at once and 0.15 a second.
2. **The phone itself, always running:** Vision barcodes and text (OCR of spines in strips and three orientations, up to 6000 px), plus the library match. This is what works offline.
3. **Apple Intelligence** (`FoundationModels`, iOS 26+, behind `#if canImport` and `@available`). It reads **text only, not images**, so it tidies messy cover text into artist and title and suggests picks (at most 3, only from albums already identified on Discogs, addressed to "you"). It's free, private and works offline.
4. **Claude**: optional, paid (about a tenth of a cent a read), off unless a key is entered, and the last resort. `ClaudePhotoReader` makes one structured-output call. `ClaudeTastePicker` is text-only. Never make it automatic.

All keys live in the **Keychain**. Never commit or log keys.

---

## 5. Discogs

- Auth is a personal access token (`Authorization: Discogs token=…`), from discogs.com → Settings → Developers. The **60 requests a minute** limit counts over a rolling minute.
- **One shared throttle:** `DiscogsClient.limiter = RateLimiter(capacity: 8, perSecond: 0.85)`, so it stays under 60 in any minute. It was 20 / 0.95, which let a 54-record listing run into refusals. A 429 is retried with backoff. In the advisor, **a failed search moves on to the next query** (`continue`) instead of giving up, so a busy moment doesn't become "Not found".
- **Her library on the phone:** the collection (folder 0) and wantlist are downloaded and saved to `library.json`, and refreshed when older than 12 hours, **or when `Library.version` is below `Library.currentVersion` (now 3: 2 kept vinyl colour text, 3 keeps full-size covers)**. Bump the version whenever the download starts keeping something new. Records added from the app are recorded straight away (`recordAdded`).
- **Endpoints in use:**
  - `/database/search` (q, catno, barcode, format, per_page). Results carry master_id, genre, style, community have/want, and a `format` array.
  - `/releases/{id}`; `/masters/{id}/versions?format=Vinyl` (colour variants).
  - Collection, wantlist, folders, fields, owned copies, add to collection or wantlist.
  - `/users/{u}/collection/value`.
  - `/marketplace/stats/{id}`: lowest price and number for sale, in her currency. A median or typical price is only available to sellers.
- **Prices** (`PriceBook`): loaded after a check finishes, picks first, cached for 7 days in UserDefaults. When the pressing isn't known, the line names the pressing it's for ("The 2017 pressing: from $20 on Discogs · 21 for sale").
- **Countries** aren't in the collection download. A stats-by-country view would need about 1,200 release lookups (about 20 minutes). It was offered as an optional slow background fill and never requested.

---

## 6. Matching rules: why each one exists

Most of these came from real photos the owner tested. **Don't loosen a rule without a test showing the failure it prevented still fails.** Tests are named after the cases (`SeenItemTests.swift`, `VinylColourTests.swift`, `ShelfReadTests`, and others).

### Against her library (`LibraryIndex.match`, `checkSeen`, `checkSpines`)
- **An artist name alone never resolves to an album.** "ALICE COOPER" isn't "The Alice Cooper Show".
- **One album per spine:** keep only the best match's album. Matchbox 20 "Yourself Or Someone Like You" also matched Sylvester "Someone Like You".
- **A one-word self-titled album** ("Train") needs the name twice, or no other words on the line. A phantom Train match came from a single word.
- **A title-only hit** (artist not on the line) must be essentially the whole line. Extra non-stopword words over 3 letters, or generic words, reject it. Tracklists and other covers' text produced false "You have it" rows for Bowie, "For The Good Times" and Amy Winehouse.
- **Phone OCR extras** alongside Gemini need at least 2 content words, and the match's artist and title must cover at least half of the line's words. Otherwise they're stray text: Take That and The Seekers came from tracklist lines.
- **Phone reads that duplicate a Gemini item** (at least 50% of the same words) are dropped.
- Generic titles ("Greatest Hits", "Best of", "Live") need more evidence. "ABBA Greatest Hits" once matched Queen. A strong title needs at least 2 distinctive tokens and at least 9 characters.
- Catalogue numbers and barcodes compare by digits with leading zeros stripped (`Norm.gtin`). A padded barcode (`00881061118497`) once caused "Different barcode".
- **Initialisms collapse:** "t.A.T.u." is "tatu", so it doesn't match random spines.
- **Volumes must agree:** Genesis Vol. One isn't Vol. Two.
- **Non-Latin scripts** match: Chinese, Japanese, Korean. Discogs' trailing "*" and " (2)" are stripped from display names.
- **Owned in another format:** "You have it on CD, not vinyl" when the shelf's format (from Gemini) differs from her copies.
- **Two copies of the same album side by side in one photo** are two rows (an original and a reissue of Bad). Only in photos with **8 or fewer** items. Big grids sometimes have Gemini naming one record twice with a made-up box, which once tripled "Fred again..". The same album in two different photos counts as one item photographed twice.

### Against Discogs (`Recommender.plausible(_:seen:)`, `ShelfAdvisor.advise`)
- **Every item Gemini names gets looked up** (no budget). Phone-only scraps share a budget of 40.
- **Search in the format Gemini saw first.** A U2 CD was once added as the vinyl LP; the release screen now says "Showing the CD release" prominently.
- **Artists:** a name of 1–2 words must match in full ("Billy Field" isn't Billy Joel). Longer names need two-thirds.
- **No artist printed** (compilation-looking): the hit must be a compilation, or its artist must appear in the title, or its long specific title (3+ distinctive words) must be fully printed. "Swinging Stars" and "Top Of The Pops" became other bands' albums, while "Moog Plays The Beatles" by Marty Gold must still match.
- **No artist printed, the other way too:** a hit allowed on a specific title must also contain every specific word of the cover's title. "Honky Tonk Piano Time" (an Australian MFP budget LP with no artist on the front) had come back as Knuckles O'Toole's "Honky Tonk Piano".
- **"Various" is never searched for.** A cover Gemini calls Various may be one artist's album that just doesn't name them on the front (Discogs files Honky Tonk Piano Time under Roger Dene). Placeholder artists are left out of lookup queries.
- **A bare catalogue number (digits only) only counts on the same label.** "MFP STEREO 5762" read as 5762 offered dozens of unrelated 5762s on ZYX, King and Parlophone in Add. Bare numbers aren't searched without the label, and label-less hits from them must fit the title.
- **Reverse title check:** more than half of the hit's distinctive title words must be printed ("The Mersey Sound" isn't "Mersey Beat '62–'64").
  - **Bracketed subtitles are ignored:** "Actual Life (April 14 – December 17 2020)", "Gold (Greatest Hits)".
  - A printed title of 2+ words that **ends** the hit's title also passes ("Flower Boy" in "Scum Fuck Flower Boy").
- **Telling words must be printed** for a hit that has them: christmas, live, remix(es), instrumental, karaoke, acoustic, unplugged. "Sing Along With Mitch" once matched the Christmas album. A subtitle that only restates the band ("Alchemy - Dire Straits Live") is exempt: a cassette spine reading "Alchemy" had come back "Not found".
- **Prefer albums over 7" singles** ("Lonely Boy" picked the single).
- **A band name with no title read only matches a self-titled album by that band.** Two Eurythmics covers (Revenge, Savage) with just the name printed both became "ShinyGrey - Why vs. Eurythmics", a remix 12" with the band in its title.
- **Titles named from cover art are "looks like", not fact.** Gemini's `title_printed` (false when it recognised the artwork) sets `SeenItem.titleFromArt`. It named Be Yourself Tonight right and Revenge as Touch, so these rows still match and can be picks or "You have it", but show "Looks like this from the cover art. Check the spine." and a photo tag even for a single photo.
- **Conductors must match.** A conductor printed on the cover ("Leopold Stokowski (Conductor)") must be in the hit: the same orchestra under Zubin Mehta is a different recording of The Planets.
- **" = " means a romanised name only when the first part isn't Latin script.** Gemini once joined conductor and orchestra with " = ", so the orchestra alone matched. `nameParts` treats Latin " = " as two performers.
- **Genre alone makes a "maybe", not a pick.** A genre share used to be enough on its own (any rock record, with rock at 30% of her collection). It isn't dropped, because she bought one (The Ripoffs' Beatles soundalike), but `isMaybe` picks sort last under "Maybe: in genres you collect". Learning from what she buys ("Bought it" taps) is the better long-term answer; not started.
- **Taste reasons use the printed artist only.** "Moog Plays The Beatles" once said "You have 11 releases by The Beatles". Artist reasons use whole-word matches ("Sing" isn't Sting, "Busters" isn't Guster) and skip placeholders such as Various or Unknown Artist.
- **Pressing honesty:** a pressing counts as known only when a printed catalogue number or barcode pins it (`pinsPressing`), or a sticker colour singles it out. Otherwise the row shows just the format and the price line names the guessed pressing.
- The **Bad** case: the front alone can't tell a 1987 original from a 2015 reissue unless a hype sticker shows the catalogue number. A back-cover barcode photo pins it.

### Coloured vinyl (`VinylColour.swift`), the newest feature
Christine hunts colour variants: "one of the best most helpful things".
- **Gemini reads colour from stickers or cover text,** or a disc visible through a clear sleeve, into `SeenItem.variant`. It doesn't guess from artwork.
- `VinylColour.seen` parses that text:
  - `.named(words)` for a specific colour ("beer bottle translucent", "caudal blue");
  - `.anyColour` for just "coloured vinyl";
  - `.none` for nothing.
  - "Black vinyl" doesn't count as a colour.
- **The colour from Discogs:** collection and wantlist downloads keep the format **free text** (where the colour lives). Search results and `masterVersions` also carry it.
- **"White Label" is a promo pressing, not white vinyl** (U2 All I Want Is You listed two as colour variants). `words` turns it into "promo".
- `fit(seen, formats)`: the share of named words in the release's colour text. `isColoured`: anything other than plain black (picture discs count; "Mixed" doesn't).
- **"You have it on black. This one's Coke Bottle Clear."**
  - If she owns the album but no copy fits the sticker colour, `checkSeen` sets `ownedInOtherColour` and leaves the item unmatched.
  - The advisor finds that colour pressing (from search hits, or one extra `masterVersions` call) and makes it a **pick** (+60, reason first).
  - If it turns out she owns that exact release, it's "You have it". If Discogs can't find the variant, it falls back to "You have it, another pressing".
- **Wantlist by colour** (`wantNote`): "The Red Translucent one you want!", "You want the red one. This one isn't.", "Check the colour." These apply only when every wantlist entry for the album is coloured; otherwise any pressing will do.
- **Taste:** `TasteProfile.colouredShare` (the coloured share of her vinyl, with at least 10 vinyl records) gives "Coloured vinyl, like 40% of your records" when it's at least 10%. **My crate** has a "Coloured vinyl" row under Formats. Its page shows each record peeking out of its sleeve in its Discogs colour (`PeekingSleeve`, reusing Cover Flow's `VinylDisc`); the first tap slides the record out, the second opens the release.
- **Release details for a record she owns** lead with "In your collection", drop "Not today: add to wantlist", and offer "Add another copy" instead of "Bought it". The black-pressings footer says "one of them yours".
- **Release details:** shows the release's colour, and lists the album's colour variants, most wanted first. Each has a colour dot, "You have this one" or "On your wantlist", and switches the release on tap.
- **Unverified against live Discogs:**
  - ~~That `/masters/{id}/versions` puts the colour text in its `format` string.~~ Seen working on the phone: Eurythmics Touch listed its Picture Disc (UK 1984, PLP 70109).
  - That search results include colour text in `format`.

---

## 7. Code map

```
Packages/CatalogCore/Sources/CatalogCore/
  Library.swift        DiscogsItem, Library (+version), Ownership, SpineResult, LibraryIndex (match, checkSeen,
                       checkSpines, ownership, offline search), Text helpers (stopwords, generic, tokens, coverage)
  Taste.swift          TasteProfile, ShelfFinding, Recommender (score, plausible, pinsPressing, lookupQueries,
                       isAlbum, volume), ShelfAdvisor (advise, colourVariant)
  VinylColour.swift    Colour words, Seen, fit, isColoured, describe, upgradeReason, wantNote
  GeminiPhotoReader.swift  GeminiClient, GeminiPhotoReader, SeenItem (+variant), SeenItems (whole-photo read)
  Identifier.swift     DiscogsSearching protocol; exact-pressing identification for Add (free pass, then readers,
                       then questions)
  Matcher.swift        Scores candidate pressings (barcode, catno, runout, label, country, format, year);
                       picks the next question
  Evidence.swift       Evidence, Candidate, Question, Norm (key, digits, gtin)
  ItemCheck.swift      Single-item verdict (barcode, then library, then Gemini read, then Discogs)
  Haul.swift           Box, HaulLayout (regions from rectangles, barcodes, text), HaulIdentifier
  CoverText.swift      Cover text to search queries and catalogue-number guesses
  CrateStats.swift     Stats for My crate (formats, decades, added, doubles, milestone, filters)
  DiscogsClient.swift  All Discogs calls and parsing (candidate, libraryItem, version, summary), MarketPrice
  PhotoReader.swift, TastePicker.swift, AnthropicClient.swift   Optional Claude pieces
  RateLimiter.swift, HTTP.swift, JSONValue.swift, DisplayName.swift
DiscogsCataloguer/
  App/DiscogsCataloguerApp.swift   Tabs (Check, Add, My crate, Settings), splash overlay, background loading
  Services/  AppSettings (keys, reader order), LibraryStore (library, index, profile, stats, refresh),
             CheckHistory (saved checks, offline finish), PriceBook, PhotoHandoff (photo from another app),
             ImageTools (Vision, Gemini JPEG, haul read), AppleIntelligence, IdentifyViewModel, Keychain
  Views/     CheckView (home, ShelfSession, results, rows, PhotoTag, barcode check), ScanView (Add),
             IdentifyView, HaulView, ReleaseSheet (details + colour variants), AddToCollectionSheet,
             SearchViews, PhotoViewer (zoom, pink outline, drag down to close), CrateStatsView (My crate),
             HistoryView, RecordCornerReveal + StereoView (hidden illustration), CrateDigSplash,
             CoverBanner, SleeveArt (generated placeholder sleeves), Theme, SettingsView
design/      App icon SVGs (neon cassette face)
```

---

## 8. Design language and copy

- **Theme** (`Theme.swift`), warm and personal, taken from her music corner:
  - background FBF6EE / dark 141114; card FFFFFF / 221C22; raised F3ECE2 / 2C242C;
  - accent pink E0357F / FF4FA3; wanted gold C99700 / FFD23F; owned green 2FA57A / 7EE0B5; other pressing teal 1C9AA3 / 3FE0E8;
  - rounded system font (`.fontDesign(.rounded)`), `.crateBackground()`, `.jCard()` (small spaced caps for metadata), `WantedGlow` (gold shimmer on wantlist rows, respects Reduce Motion).
- **Icon:** a neon cassette face (pink shell, cyan reel eyes, yellow smile), with light, dark and tinted versions.
- **Opening:** `CrateDigSplash` flips through sleeves of her top artists (never t.A.T.u.), then pulls one up. Tap to skip; Reduce Motion gives a still frame. The collection loads in the background meanwhile.
- **The record corner** (`StereoView`): an illustration of her real wall:
  - framed print of a woman holding a red record;
  - blue neon record sign;
  - pink marbled record clock with live hands;
  - neon DJ cat (white outline, yellow headphones, pink body, cyan decks);
  - "NOW PLAYING" ledge with a random LP from her collection, a CD ledge with a random CD;
  - pink CD player, turntable on a black cube shelf, crates of records, speaker bar, gold disc, guitar, preamp.

- **Cover Flow** (`CoverFlowView`): the button beside the My crate title (custom `CoverFlowGlyph`: one cover facing, two tilted). Full screen, tabs All / Vinyl / CD / Tape / DVD, A to Z by artist, opens on her latest addition (labelled "Your latest addition"); an A to Z strip under the caption jumps by letter. Speed: the record list is built once (never in `body`), only the middle card draws its disc or tape, no blurred or per-card shadows; it lagged on a 17 Pro Max before this. Each format looks like itself: LP and 7" sleeves whose record slides out in its Discogs colour (picture discs show the art), CD jewel cases with a silver disc, cassettes in clear cases with the shell rising out, DVD cases. Tap the middle card to turn it over (year, label, colour, copies), tap Details for the release. Thumbnails first, full-size covers within two of the middle. Our own look (warm floor, sleeve edges), not Apple's mirror floor. Reduce Motion: flat, no tilt or slide.
  It's hidden: on My crate she **pulls past the bottom and holds** (iOS 18+, `onScrollGeometryChange`; thresholds quiet 40, reach 120, hold 0.8 s; `onScrollPhaseChange` doesn't report for List). A record rises from a sleeve with a progress ring, then a full-screen reveal. On iOS 17 it's a plain section. Tap the wall to shuffle; tap a record for its details. It must stay an impression of **her own** setup, not a copy of anyone's artwork.
- **Copy rules** (from the UX copy pass): plain, warm, specific; sentence case; action labels say what happens.
  - Headings and labels: "Do I have it?", "Check a photo", "Photos & screenshots".
  - Summary line: "N found · N you have · N picks". Sections: On your wantlist / Picks for you / You have these / Also in the photos.
  - Ownership: "You have it", "You have it, another pressing", "You have it on CD, not vinyl" (formats lower case except CD and DVD).
  - Lookups: "Not found on Discogs. Tap to search.", "Not sure what this is. Tap to name it."
  - Release screen: "Showing the CD release". Buttons: "Bought it: add to collection", "Not today: add to wantlist".
- **"Not this one?"** under picks and named "Also in the photos" rows: a sheet shows the item cut from her photo and searches Discogs from the artist that was read; tapping the right record replaces the row and works out again whether she has it (`Recommender.corrected`, `ShelfSession.correct`). Added after a listing's Scary Monsters was named Low from its art. Both this sheet and "Fix this spine" have a format choice (Any, Vinyl, CD, Tape, DVD), preset to the format Gemini saw, so a cassette search isn't buried under LPs.
- **Result rows:** at most 2 reasons per pick; a pressing line ("VINYL · 1987 · EPC 450290 1"); a price line with a tag icon; "Read as …" only when the read differs from the match; a **Photo N** tag ("Which one" for a single photo with two copies) that opens the photo with that item outlined in pink.

---

## 8a. The web crate (`web/`)

A browser version of **My crate**, so it works on any device without Xcode. Started at the owner's request ("What's the build effort to get my crate functionality into a web app to start?", then "Yeah let's go"). Plain static files, no build step, no framework: `index.html`, `styles.css`, `js/core.js` (ported CatalogCore logic: `cleanName`, `libraryItem`, vinyl colour, `crateStats`, `itemsMatching`, medium and A to Z), `js/discogs.js`, `js/store.js`, `js/app.js` (connect, My crate, lists, settings, details sheet), `js/flow.js` (Cover Flow), `sw.js` (offline), `manifest.webmanifest`, `icons/` (from `design/app-icon.svg`).
- **Discogs from the browser:** the token goes in the `token` query parameter, not a header, so requests are simple GETs with no CORS pre-flight. One request a second (Discogs allows 60 a minute). `/oauth/identity` gives the username, so she only pastes a token. **Works against live Discogs** (seen on the owner's iPhone: her 1,219 records, value, wantlist and covers loaded in Safari), so no relay is needed.
- **Storage:** the collection is kept in `localStorage` (about 1 MB for 1,235 records) and refreshed when older than 12 hours. The token stays on the device. Covers are cached by the service worker once seen.
- **Cover Flow on the web** draws only the cards within 7 of the middle (its own drag, flick, wheel and keyboard handling, not a scroll view), so it stays smooth with 1,000+ records. Same per-format styles as the app; the disc, CD or tape exists only on the middle card.
- **Safari ignores `backface-visibility`** on Cover Flow's 3D cards (the turned card showed the cover mirrored), so turning over goes edge-on, swaps faces in JS, then comes back flat. Don't reintroduce a 180° flip.
- **Focus is the iPhone app; the web catches up later in one big update** (owner's decision: "for now just focus on the iOS app… down the track, we can do a big update to the web"). Don't mirror changes to `web/` as you go. Instead, list each crate change that the web will need in the catch-up list below, so the big update has a checklist.
- **For the big update:** first put the crate rules' test examples (stats, colours, name cleaning, formats) in one shared fixture file read by both the Swift tests and Node tests in `pages.yml`, so the two can't drift silently. Then work through the catch-up list.
- **Shared shelves (built on purpose, not a catch-up):** `#/u/<username>` shows anyone's **public** Discogs collection with search and Cover Flow, `#/u/<username>/gifts` their wantlist with the exact pressing on each row. No token: Discogs allows 25 unauthenticated requests a minute, so these space requests 2.5 s apart. A private collection gets a plain "isn't public" message. `#t=<token>` (from the app's "Open in the web crate") stores her token and downloads her crate; the fragment never reaches a server and is removed from the address bar at once. **Never put the token in a link meant for other people.**
- **Web catch-up list** (crate changes made on iOS since `8920664`):
  - My crate speed fix (`3efe721`): the web already builds lists on tap; nothing to do unless it slows down.
  - Listening (section 8b) is iOS only for now: now playing, picks, log, stylus hours.
- **Deploy:** `.github/workflows/pages.yml` publishes `web/` to GitHub Pages on pushes that touch `web/`. `build.yml` ignores `web/**`, so web-only changes don't use the Mac runner. Pages must be switched on once in the repo settings (Settings → Pages → Source: GitHub Actions); the session proxy can't do it. URL: `https://markislav.github.io/discogs-cataloguer/`.
- **Testing here:** serve `web/` with `python3 -m http.server`, then drive it with Playwright, routing `api.discogs.com` and `i.discogs.com` to made-up data.
- **Not built yet:** the record corner, Check and Add (photos, Gemini, matching).

## 8b. Listening

The owner asked for this after a review of analogapp.co ("1, 2+3 (so 7, if we can base off mic input?), 4 … and 5"). **Our own version, not a copy:** no Analog branding, look or wording.
- **Core** (`Listening.swift`, tested in `ListeningTests.swift`): `Tracklist` (positions to sides: "A1" side A, "2-3" Disc 2; headings skipped, index tracks opened; "4:02" to seconds), `Side` (length only when every track has one, so a countdown is never wrong; `track(at:)`), `PlayLog.adding` (sides of the same record within 30 minutes are one spin; a side counts 40 minutes at most), `ListeningStats` (minutes this month and year, spins, most played, never played since the log began, stylus minutes for vinyl only, last 30 days), `PlayPicker` (below), `HeardMatch` (song to her record).
- **Pick me a record** never offers the record or artist that just played, or anything played today. Scores: records she has played after this one before, shared style, label, decade, the time of day she plays it, how long it has waited, favourites, records never played. The best 12 then go to a weighted draw, so chance still gets a say. Leans: A mix, Favourites, Been waiting, New to you. The reason line is addressed to her ("Not played since March"). Price plays no part.
- **Listen** (`SongListener`): Apple's ShazamKit (`SHManagedSession`) names the song; `HeardMatch.candidates` finds her records by that artist (loose names, never "Various"), their tracklists are fetched and `locate` finds the song, so it starts on the right side, already the right distance in. If two of her records have the song, it asks which. **Confirmed on the phone: free signing gets ShazamKit error 202** (the App ID's ShazamKit service needs a paid account). The first 202 sets `SongListener.unavailable` and the Listen row hides itself; **What's on?** (`ShelfSearch`, offline search of her shelf, tap to start) is the everyday way in. If the owner ever joins the paid programme, switch on ShazamKit for the App ID and clear `listenUnavailable` in UserDefaults.
- **Logging is manual by design.** iOS won't let an app listen in the background without the recording dot and the battery cost, so a record counts when she starts it (What's on?, Playing it now, Put it on). To keep sides from going missing: the "Time to flip" notification has **Flipped it** and **Done for now** buttons (`FlipNotifications`, handled with the app in the background through `PlayLogStore.shared`), and when a side is long over with no word, My crate asks **"Did Side B get a spin too?"** (Yes logs it as starting when the last side ended; the last side just finishes and is logged at its real length).
- **Pick reasons are honest about the log's start** (`logStarted`). A record with no logged plays that she owned before Crate started counting is "In your crate since 2019" or "Not in your listening log yet", never "not played". Only records bought after the log began get "You haven't played it since you got it". The microphone permission text is in the pbxproj and `project.yml`.
- **`PlayLogStore`** keeps `plays.json` on the phone (plays, now playing, fetched tracklists, lean, stylus cleaned date). Flip logs the side and starts the next; Finished logs and stops; a local notification says "Time to flip" when the side should end. Under 30 seconds is a mis-tap and isn't logged.
- **Screens** (`ListeningView.swift`): `ListeningSection` at the top of My crate (now playing with a countdown, or "Put a record on"), the Listening sheet (cover, side picker, the side's tracks with the playing one highlighted, Flip and Finished; Listen; Pick me a record with leans, Put it on, Another, shake for another; the log and stylus hours), "Playing it now" in her own records' details.
- **Share menu** on My crate: the crate card, "Share my shelf" and "Share my wantlist for gifts" (the text names each exact pressing and links to the web wantlist), "Open in the web crate" (`WebCrate` in `CrateStatsView.swift`).
- **Not built yet:** the Lock Screen and Dynamic Island countdown (a Live Activity needs a widget extension target); a monthly listening card to share; Siri and the Action Button.

## 9. The journey log

The owner wants to present the whole development story once the app is finished. **`docs/JOURNEY.md`** tells it chapter by chapter. After each milestone, add a chapter:
- the request in the owner's own words;
- what was built, with commit hashes;
- what real-world testing taught.

Update "By the numbers" (commits, tests, finds). Keep personal details out, because the repo is public. The full raw conversation was exported for the owner privately; it isn't in the repo.

## 10. Open work and ideas (not started unless noted)

1. **Whole-app UX audit and simplifying pass.** Agreed in principle. The owner will record short walkthroughs of the main flows: one check from photo to results, adding a record, and scrolling My crate with a tap into a detail page or two. Use the design-critique and ux-copy skills against the code plus those recordings. Aim to remove and simplify, not add.
2. **Verify coloured vinyl on real data:** the variants list, sticker reads, and "You have it on black" picks (see the unverified items in section 6).
3. **Offline queue for "Bought it" and "Add to wantlist" taps** made with no signal. Suggested in early feedback; today only *checks* finish offline, while add/want actions need signal.
4. **Colour-coded boxes over the whole shelf photo** (green owned, gold pick, grey unknown). Early idea. Today the viewer outlines one item at a time.
5. **Countries in My crate** via a slow background fill (section 5). Offered, never requested.
6. ~~Sharper NOW PLAYING cover~~ Done: full-size covers (see Cover sizes).
7. **TestFlight / installing without Xcode:** needs the paid Apple Developer Program and an App Store Connect API key in CI. Not set up.
8. **Cover Flow glitch when swiping left** (owner: "nothing major so don't get hung up on it"). Seen in a recording on 26 Dec 2026; not looked into yet.
9. **Whole-app "vibe code" audit.** Part 1 (look) and the first fixes are done: findings, what's fixed and what's open are in **`docs/AUDIT.md`**. Keep that file up to date as items close. The plan, in order, with what's installed or in the plugin catalogue:
   - `simplify`, then `code-review` (high) over the whole app: dead code, duplicate helpers, oversized views, body-time work like the My crate freeze.
   - `security-review` plus the catalogue's **OWASP Security Audit** or **finecomb**: keys in the Keychain, token handling (web localStorage and the `#t=` handoff), Gemini and Claude keys never logged, the public repo.
   - Catalogue **SwiftUI App Design** (`swiftui-review`) or **Mobile App Design (iOS)** (`ios-review`): native patterns, Dynamic Type, dark mode, small and large iPhones.
   - `design:accessibility-review`: VoiceOver labels, contrast (the small grey text), touch targets, Reduce Motion.
   - `design:design-critique` and `design:ux-copy` over the owner's walkthrough recordings (item 1), aiming to remove rather than add.
   - `design:design-system`: Theme use, hard-coded colours and sizes.
   - Edge cases: unit tests with messy Discogs data (missing years, blank titles, 0-length tracks, huge collections), plus `run` with Playwright for the web crate.
   - The catalogue's **iOS Playbook** keeps each fix small and verified; **swift-lsp** would help if a Mac is ever attached.
10. Ideas raised and declined or deferred: GitHub Copilot (overlaps with this workflow; skipped); a GitHub release (no installable file without signing).
