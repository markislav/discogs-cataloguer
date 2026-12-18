# Christine's Crate

**Point your phone at a shelf of records and know, in seconds, what you already own, what's on your wantlist and what you'd love.**

Crate is an iPhone app for digging: op shops, record fairs, market stalls, Facebook Marketplace listings. Take a photo of a shelf, a crate, a stack or a screenshot of someone's listing, and the app reads every spine and cover. It checks each one against your Discogs collection and wantlist and picks out the records that suit your taste. When you buy something, it adds the exact pressing to Discogs for you.

It's built for one collector and her habits, and it costs nothing to run.

---

## What it does

### Check: "Do I have it?"

Photograph a shelf, a box of CDs, a haul on the floor or a listing screenshot. Add a few photos if the shelf is long. Crate reads everything it can see and sorts it:

- **On your wantlist.** These come first, in gold, with a buzz so you notice.
- **Picks for you.** Records you don't own that fit your taste, each with a short reason why:
  - *You have 8 releases by Queen*
  - *You have 3 releases on XL Recordings*
  - *Your taste: Trip Hop (18% of your collection)*
  - *Collectors want it: 404 want / 395 have*
- **You have these.** Including *You have it, another pressing* and *You have it on CD, not vinyl*.
- **Also in the photos.** Everything else it found, each tappable.

Every row carries a **Photo 2** tag. Tap it and the photo opens with that record outlined in pink, so you can find it on the shelf. Drag down to close.

Where Discogs knows it, a row also shows what copies sell for, such as *The 2017 pressing: from $20 on Discogs · 21 for sale*. That's for reference only: price never changes what counts as a pick.

**Pressings, honestly.** A sticker with a catalogue number, or a barcode in view, tells Crate exactly which pressing it's looking at. A cover alone usually can't, and the app says so rather than guessing. Two copies of the same album side by side (an original and a reissue, say) are shown as two rows.

### Coloured vinyl

Colour variants are often what you're actually hunting, so Crate checks the colour:

- **It reads the sticker.** "Limited edition 'Beer Bottle' translucent vinyl", "The Caudal Blue Vinyl": Crate finds that colour among the album's pressings on Discogs, so the row, price and "you have it" check are for the right record.
- **"You have it on black. This one's Coke Bottle Clear."** Owning the album no longer counts as having it when the photo shows a colour you don't have. It becomes a pick.
- **Wantlist by colour.** *The Red Translucent one you want!* or *You want the red one. This one isn't.*
- **Your colour habit counts.** If a good share of your vinyl is coloured, coloured pressings get a nudge: *Coloured vinyl, like 40% of your records*. My crate lists them all.
- **Every colour of an album.** Open any vinyl record to see its colour variants, most wanted first, with the ones you have and want marked.

With no sticker, a cover can't say what colour is inside, and Crate won't guess.

### No signal? Still works

The shops with the best records are often the ones with no reception. Your collection and wantlist live on the phone, so Crate tells you what you own and what you want with no signal at all. Anything that needs Discogs waits, and finishes by itself once you're back online. Past checks are kept, so you can come back to one later.

### Add: bought it, now catalogue it

Photograph the record: front, back, barcode, label, whatever's handy. Crate works out the **exact Discogs release**, the specific pressing and not just the album. It checks the barcode, catalogue number, label, country, format, year and runout etching.

When more than one pressing still fits, it asks the one question that tells them apart, such as *Which country is printed?* or *Type the runout*, or lets you tap the right one. Then it adds it to your Discogs collection, in the folder of your choice.

Brought home a whole haul? Lay it out, take one photo and add the lot in one go.

### My crate

Your collection as a set of stats:
- records and copies;
- formats, decades and top artists;
- what you've added this year;
- your doubles, as swap-or-sell fodder.

There's also something hidden at the very bottom. Keep pulling.

---

## Free by design

Every photo goes to the cheapest reader that can handle it:

| Step | Who reads it | Cost |
|---|---|---|
| 1 | **Gemini Flash-Lite**, reading every photo first. Good on spines and covers, including Chinese, Japanese and Korean | Free tier (no billing set up, so it can never charge) |
| 2 | **The iPhone itself**: Apple's on-device text recognition and barcode reading, plus Apple Intelligence on iOS 26 to tidy messy text and suggest picks | Free, private, works offline |
| 3 | **Claude**, as an optional last resort | About a tenth of a cent a time, and off unless you add a key |

Discogs itself is free. The app paces its requests to stay within Discogs' limit of 60 a minute.

---

## Setting it up

You need a Mac with Xcode (16 or later; the iOS 26 SDK unlocks Apple Intelligence and the glass look) and an iPhone on iOS 17 or later.

1. Open `DiscogsCataloguer.xcodeproj`. If it won't open, run `brew install xcodegen && xcodegen` to regenerate it from `project.yml`.
2. In **Signing & Capabilities**, choose your team and give the app your own bundle ID.
3. Run it on your phone. In the Simulator the camera is swapped for the photo library.
4. In the app's **Settings** tab:
   - **Discogs.** On discogs.com go to Settings → Developers → *Generate new token*, paste the token in and tap **Connect**. Records are added to the account that owns the token.
   - **Gemini (recommended).** Make a free key at Google AI Studio and *don't* add billing.
   - **Claude (optional).** An API key from the Claude Console, only if you want the paid fallback.

Keys stay in the iPhone's Keychain and go nowhere else.

---

## Under the hood

```
Packages/CatalogCore/         The brains: plain Swift, unit-tested, builds on Linux too
  Library.swift               Collection and wantlist on the phone; matching spines and covers to them
  Taste.swift                 Her taste profile, the picks, and the Discogs lookups behind them
  GeminiPhotoReader.swift     One Gemini request per photo: every item, where it sits, what's printed
  Identifier.swift, Matcher.swift
                              Pinning down the exact pressing, and choosing the next question
  ItemCheck.swift, Haul.swift Single items and flat-lay hauls
  CrateStats.swift            The numbers behind My crate
  DiscogsClient.swift         Discogs API: search, releases, collection, wantlist, marketplace prices
DiscogsCataloguer/            The SwiftUI app
  Views/                      Check, Add, My crate, Settings, the photo viewer and a few surprises
  Services/                   The library on the phone, check history, prices, Apple Intelligence
```

Run the tests with `cd Packages/CatalogCore && swift test`. Every push to GitHub also runs the tests and builds the app.

Many of those tests come from real shop photos and real listing screenshots, mostly from mistakes it once made. "Billy Field" isn't Billy Joel. A tracklist isn't an album. *Moog Plays The Beatles* isn't a Beatles record.

---

## Good to know

- Spines too small, too shiny or too faded to read won't be listed, so a missing record isn't proof she doesn't own it. Stand about an arm's length back and photograph half a shelf at a time.
- Obscure local pressings sometimes come back *Not found on Discogs*. The app would rather say so than guess wrong. Tap one to search by hand.
- This is a personal app: keys live on the phone it runs on.

*Record data from Discogs. Not affiliated with Discogs.*
