# Whole-app audit, December 2026

The "vibe audit" agreed in CLAUDE.md section 10: what's broken, what's clunky, what to remove. Sources:
- three walkthrough recordings from the owner (Check and a haul; Add one; My crate, sharing and Settings);
- the earlier Listening recording;
- a pass over the code for correctness, security, accessibility and the design system.

Status marks: **Fixed** (on `main`, build green), **Open** (not started), **Decide** (needs the owner).

---

## 1. Wrong results

| # | What happened | Cause | Status |
|---|---|---|---|
| 1 | Add matched a cover of *GOLDEN* (Jung Kook) to BTS – *Proof*. First seen on a haul item's crop, then again as a single item. | When the precise searches found nothing, the keyword search took Discogs' first hit without checking it against the words read. | **Fixed.** Every text search keeps only hits that fit the artist and title (`Identifier.fits`). It covers single items, haul items and haul "tap to fix", which all use the same search. Tests: `IdentifierTextSearchTests`. |
| 2 | Check said "10 found · 0 you have · 0 picks" over three rows, and "6 found" over four. | The count included reads that were later dropped as stray text. | **Fixed.** The count is the rows shown (`shownCount`). While lookups run, the line says "N read". |
| 3 | The first read of a crate photo came back garbled ("Supertra Supertrae", "Jerrol Jetsel", a wrong "Various" match). *Read again* got it right. | A Gemini misread. | **Partly fixed.** When most of a photo can't be named, Check now suggests *Read again*. **Open:** an automatic second read when names look garbled (costs one extra Gemini request; wait for more examples before choosing the rule). |
| 4 | "Coloured vinyl · 124" included 7 CDs and 5 cassettes. | `isColouredVinyl` looked only at colour words. | **Fixed.** Vinyl only. Test: `testColouredVinylIsVinylOnly`. |
| 5 | *Share my shelf* sent friends to "This collection isn't public". | Her Discogs collection is private. | **Fixed.** My crate checks first (no token). If it's private, the menu item explains how to make it public instead of sharing an empty page. The gift list leaves out its link when the wantlist is private. |

## 2. Clunky

| # | Where | What | Status |
|---|---|---|---|
| 6 | Add a haul → Pick the pressing | 5–6 rows that looked identical (K-pop versions share title and catalogue number). | **Fixed.** Each row leads with what sets it apart (`Candidate.differences`). True twins get "Discogs has no difference between these. Any of them is fine." plus *Use the first one*. Add's own list does the same. |
| 7 | Add a haul | A letterboxed screenshot showed the haul tiny. | **Fixed.** Black bars are cropped before reading (`LetterBox`). |
| 8 | Share my wantlist for gifts | Lines full of "Reissue, Remastered, Heavyweight, Gatefold…" | **Fixed.** Only format, size, box set, colour, year, label and number. |
| 9 | Listening | No way to change records mid-play; "Still waiting · 1,188" and a one-bar chart on day one; a long no-countdown note. | **Fixed:** *Something else is on*; the chart waits for 3 days of plays and *Still waiting* for two weeks; shorter note. **Open:** split the sheet so it's *Now playing* only, with the log in My crate; ask for notification permission once with a reason, not mid-flow. |
| 10 | Picks | "You have 8 releases on Warner Music Australia". | **Fixed.** Majors' regional arms count as majors (`TasteProfile.isMajor`), also for "Same label as" in Pick me a record. |
| 11 | Settings | A blank-looking row above "Gemini is on"; long paragraphs. | **Fixed.** "Gemini is on" plus *Change key*, as Discogs does; shorter Gemini note. |
| 12 | Record corner | NOW PLAYING showed a random record while Cardiology was really on. | **Fixed.** It opens on the playing record; taps still shuffle. |
| 13 | My crate | The Now playing row slides under the floating share button when scrolling. | **Open** (small). |
| 14 | Add a haul | The duplicate "How?" entries and the folder name "Uncategorized" in the add bar. | **Open.** Show the folder only when she has more than one. |
| 15 | Cover Flow | The glitch when swiping left (owner: don't get hung up on it). | **Open.** |

## 3. Overall UI/UX review

**First impression.** The app feels personal: the neon cassette, pink on plum, her covers everywhere. The tab bar is clear (Check, Add, My crate, Settings). Check's first screen answers "Do I have it?" in one tap.

**Usability**

| Finding | Severity | Recommendation |
|---|---|---|
| A wrong confident answer (items 1, 4, 5) undermines trust more than any layout issue. | 🔴 | Fixed. Keep the honesty rules in CLAUDE.md section 6 strict. |
| Haul review asks for many decisions per item (pick pressing, fix, how?). | 🟡 | Fixed the worst (item 6). Next: let her add the album now and choose the pressing later, from the release screen. |
| Listening packs four jobs into one sheet. | 🟡 | Split it (item 9, open). |
| Settings is long prose. | 🟢 | Trimmed Gemini. Claude's and Apple Intelligence's notes could go shorter still. |

**Visual hierarchy**
- My crate: the big numbers lead, which is right. "Worth about A$19,565" plus the estimate range takes a lot of room for a number she said shouldn't drive anything. **Decide:** move it under the share card only, or keep as is.
- Check results: sections in the right order (wantlist, picks, have, also). The summary line is now truthful.
- Release sheet: "In your collection" leads for her own records. Good.

**Consistency**
- Buttons: prominent pink for the main action, bordered for the second, everywhere except the haul's add bar. Consistent enough.
- Copy follows the rules in CLAUDE.md section 8 (sentence case, says what happens). New copy written in this pass follows them.
- Colours: nearly all hard-coded colours are in the record corner illustration (73 of 83), which is meant to be its own drawing. Elsewhere `Theme` is used.

**Accessibility**
- Text uses Dynamic Type styles almost everywhere. The 11 fixed sizes are icons, the share card and illustrations, which is fine.
- Small notes used `.tertiary` text, about 3:1 contrast in dark mode. **Fixed:** every note she needs to read is now `.secondary`. Only chevrons and decorative icons stay faint.
- Charts have accessibility labels. The "tap a bar" decade chart has no VoiceOver way to open a decade. **Open (small).**
- Reduce Motion is respected in Cover Flow, the splash, the wanted shimmer and the record corner.

## 4. Code review

- **Security:** keys are in the Keychain and sent in headers (`Authorization`, `x-goog-api-key`), never in URLs or logs. There's no `print` or `NSLog` anywhere. The web token lives in localStorage on her own device only. The `#t=` handoff link is only offered to her ("Open in the web crate"), never in shared links. No issues found.
- **Crash risks:** the force-unwraps in the core all read dictionary keys set a line earlier. They're safe.
- **Speed:** the My crate freeze rule (never filter in `body`) holds. The record corner filters on tap, not in `body`.
- **Size:** `CheckView.swift` is 1,400 lines (session model, results, rows and barcode check in one file). **Open:** split into `ShelfSession.swift`, `CheckResults.swift` and `CheckRows.swift` when next working there. It's a pure move, so do it on its own commit.
- **Tests:** 117 in the core, all passing. The new rules each have a test named after the real case.

## 5. Suggested next steps

1. On the phone: re-run the GOLDEN cover and the K-pop haul; check *Share my shelf* (it should now explain the private collection); check the Coloured vinyl count (about 112).
2. Listening split (item 9, open) and the notification ask.
3. "Add now, pick the pressing later" for hauls.
4. The CheckView split.
