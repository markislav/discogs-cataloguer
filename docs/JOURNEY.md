# The making of Christine's Crate

How an app for cataloguing records turned into a digging companion for one collector, told in the order it happened. Every chapter is drawn from the build conversation and the commit history. Times are UTC, and commit hashes are in brackets.

This is a living document. Each new milestone gets a chapter, so the whole story is here when the app is finished.

---

## The cast

- **Christine**, the collector. She digs for records, CDs, cassettes and DVDs in op shops (Vinnies), at record fairs, at market stalls and through Facebook Marketplace listings. She has more than 1,200 records on Discogs, and she loves coloured vinyl.
- **The owner**, her husband. He's building this as a gift, testing it in real shops and on real listings, and sending back screenshots and screen recordings.
- **Claude**, writing the code from a cloud session with no Mac and no iPhone. It builds through GitHub's machines and sees the app only through the owner's recordings.

---

## Chapter 1: A cataloguing app, and a bill nobody wanted (13 December)

**The first request:**
> "Apple iPhone app to photograph, identify specific variant and catalogue physical media (vinyl records, cd, dvd, cassette tape) on a specific Discogs account… ask follow up questions such as country of origin or other specific details if not certain of exact variant."

The first version [06f736f] worked like an agent: a capable AI model looked at the photos and reasoned its way to the exact Discogs pressing. Then the owner asked what it would cost, and whether a single "record store haul" photo could start a batch.

The answer stung. He wrote:
> "Cost far outweighs benefits, how do we fix"
> "Even one off 40c charges are wild, lowest cost mvp"

**The first pivot, and the one that defined the project** [129aba1]: the AI agent came out. In its place went a **free-first** pipeline:
- the phone reads barcodes and printed text itself;
- Discogs' free API is searched;
- every candidate pressing is scored in plain code (barcode, catalogue number, runout etching, label, country, format, year);
- when pressings still tie, code chooses the one question that tells them apart ("Which country is printed?").

A cheap AI read became an optional last resort at about a tenth of a cent. "Free" stopped being a feature and became a rule.

The same day brought the practical obstacles of building an iPhone app with no Mac in the loop. The project went up on GitHub, and on his side there was no Xcode and no Homebrew yet ("Just opened it like a folder").

---

## Chapter 2: The real problem (15 December)

Two days later the owner explained what this was really for:
> "The entire idea for this stems from my wife's love of finding physical media at thrift stores but needing to check if items are already collected while she's in the store."

That reframed everything. Cataloguing was the chore. **Checking, in the shop, fast, with bad reception** was the moment that mattered. Three questions shaped the next build:
- "Will the app handle a photo of a shelf with 50–100 CDs on it?"
- "Is there a way to… identify CDs that she may potentially be interested in based on her existing library?"
- "I want to build her something useful and ensure it's a genuinely better UX than manually checking Discogs."

What came out of that:
- **"Do we have it?"** [35b00a7]: her whole collection and wantlist are copied onto the phone, so a shelf photo is checked against them with no signal.
- **Taste-based picks** [a270c6f]: spines she doesn't own are scored on her own collection, by artists she owns, independent labels she favours, styles that make up a share of her shelves, and what collectors want. Each pick comes with a reason, such as "You have 3 releases by Portishead".

With no Mac, **GitHub became the compiler** [ff3ae04]. Every push builds the app on GitHub's macOS machines and turns compile errors into readable notes. The first builds failed. The owner noticed:
> "I got some emails saying build failed"

The causes were a name clash with an Apple type, a busy build queue, and a type-checker timeout [863728a, f0bc4d7, e5dd202, a48ba33]. That set the working rhythm for everything after: **push, build, read the errors, fix, push again.**

---

## Chapter 3: From a tool to a gift (16 December, early hours)

The first phone tests came back, and the app started to bend toward how she'd actually use it:
- "The shelf check page should also just check individual items, no?" So one photo of one record now gives one clear answer [b34602f], and a front cover alone can be identified [0104758].
- A slow banner of her most recent covers appeared at the top of the home screen [0dbf04d]. It first broke the layout ("Buttons loaded weird"), then moved above the title [59394bf].
- **The first real shelf photo** [b15272e] produced the first entries in a long list of matching lessons. One example: an artist name alone ("ALICE COOPER") must never be turned into a guessed album.
- **Add a haul** [86926ff]: lay out a Vinnies haul, take one photo from above, review, untick what she owns, and add the lot. The owner's spec was "review first and untick owned".

Then the owner asked another AI for a second opinion and pasted its review in. It covered duplicate spines, hallucinated albums, a crowded home screen, and a request for warmth: "a warm, bespoke, polished iOS 26 app rather than a developer utility". It came with photos of her music corner at home.

**The app got its name:**
> "Her name is Christine, Christine's Crate? Is that dumb? We can start there and always change it down the track."

Then came a five-phase plan, approved and built in one night:
- matching fixes, shelf results polish and home search [5107826];
- **a neon cassette-face icon** [5222e2b];
- **a look and feel taken from her music corner**: warm cream, neon pink, wantlist gold with a shimmer, rounded type, warmer words everywhere [d6d0eef];
- **offline resilience**: shelf checks made without signal finish themselves once back online, recent checks survive the app closing, and the first crate stats appeared [15d74f9].

---

## Chapter 4: The hunt for a free pair of eyes (16 December, morning)

The phone's own text reading struggled with shiny spines and non-English text. Christine's collection includes Cantopop cassettes (鄭秀文 / Sammi Cheng). The owner put it plainly:
> "Is there another free AI model we can use to parse the images?"
> "Apple Intelligence is still better than nothing, cuz I'm not gonna buy Claude credits lol"

**Apple Intelligence** came first [b5b25e4]: free and private, but text only. It can tidy what the phone has read, not look at the photo. Then **Gemini** [e9dd573], whose free tier can actually see. The owner asked how much it could handle and made the call:
> "Ok cool let's have flash-lite be the first option for all scans in the app"

That changed the reading [7c7edd8]. Gemini Flash-Lite now reads **every** photo first, listing each item, what's printed on it, and where it sits in the frame. Chinese names began matching.

Real use found the next bug quickly:
> "But this is a cd"

A U2 CD had been added as the vinyl LP. Lookups now search in the format Gemini saw, and the release screen announces the format before anything is added [c9b514a].

---

## Chapter 5: Her corner, drawn (16 December, midday)

> "Is there a way on the crate page we can have a dynamically updating image based on her stereo set up, with a randomly chosen album displayed on the NOW PLAYING shelf?"

From a photo of her corner, a hand-drawn illustration took shape in code [5fe014e]. It has the neon DJ cat, the pink CD player, the turntable, the crates, and a random record from her collection on the Now Playing ledge.

The first render didn't land:
> "I mean look..."

It was redrawn with depth [038989e]. Then the room itself changed:
> "It's different now actually"

So it was redrawn again to match the new wall [9738af6, 3863a01]: a pink marbled record clock with live hands, a blue neon record, a guitar, and a print of a woman holding a red record. Alongside it, any photo she'd checked could now be opened full screen and zoomed [c54c9f5].

---

## Chapter 6: A day of real-world fixes (16 December, afternoon and evening)

The owner tested everything and sent screenshots, with one rule: "don't action anything yet". The findings came back as one-line reports:
- "Finding on discogs hung for ages"
- "'Different barcode' but there's no barcode visible" (a barcode padded with zeros)
- "Misidentified ones in the collection"
- "I went back into a previous scan here, then it redid it"
- "When adding shelf images in bulk, they all ended up with separate scans"
- "Tried adding haul of the 3 SAMMI tapes… goes back to the cleared form with no feedback"
- "Option to clear these or something"

All of these were fixed in a batch of 15 [383b3f1, 4e0303e]: saved results, Read again, one check per batch of photos, faster lookups that show their progress, and clean-up for recent checks.

**My crate** grew into a proper stats page [b2beac1, a5ce514]:
- tap-through lists and tappable charts;
- doubles shown as a row of covers with ×2 badges ("swap or sell fodder");
- collection value, and the next milestone;
- a share card.

The owner suggested the record corner become an Easter egg:
> "Maybe the crate picture should be in here as an Easter egg or something."

Then the opening screen. Instead of a blank pause, the owner sent a video of flipping through a crate:
> "An animated crate dig like this incorporating a few of her top artists albums? Exclude t.a.t.u., theyre mine"

The **crate dig splash** [2d63f7c, 953774e] flips through sleeves of her top artists and pulls one up while the collection loads.

The record corner then went into hiding [c3a4839]:
> "Can it be hidden at the bottom of the page? If you reach the bottom and try scroll and hold? Like this but opposite?"

It took a few tries [b0cd3af, 0a65544, b2259c4, 12e038b]. "The pull prompt is too sensitive, but also doesn't work" became, in the end:
> "Pull up for the reveal is good."

---

## Chapter 7: A new hunting ground, listings (17 December)

The owner tried something new: screenshots of **Facebook Marketplace listings**, grids of dozens of covers.
> "See attached test from marketplace listing screenshots, an additional use case. Some errors?"

A wording review (ux-copy) and a design critique covered the whole Check flow for every kind of photo, from a Vinnies shelf to a listing [56d782d]. The changes:
- "Do I have it?", "Check a photo", "N found · N you have · N picks";
- slimmer rows, with at most two reasons;
- **Photo tags**: tap "Photo 2" and the photo opens with that record outlined in pink.

**Discogs prices** arrived [cd93af4], with a firm line on the vision:
> "Ensure we're staying true to the entire vision"

So prices are for reference only. Taste decides the picks, never price.

Listings pushed matching harder than any shelf had [6583f3d, ab1f49d, f2856e3]. Each wrong answer became a rule and a test:
- tracklists on other covers claimed she owned Bowie;
- "Billy Field" became Billy Joel;
- a Mitch Miller sing-along became his Christmas album;
- "Moog Plays The Beatles" told her she had 11 Beatles records;
- Paul Anka's album was matched as the 7" single.

From the same day came:
> "Can I drag to close the 'photo 2' pink box previews?" Yes [ab1f49d].

---

## Chapter 8: Two copies, and the first find (18 December)

At a market record stall, the owner held up two copies of Michael Jackson's *Bad*, a 1987 original and a 2015 reissue:
> "Here's an interesting case, when I can only see the front… I submitted a photo of two same records"

The app had merged them into one. Now copies side by side are two rows, and the app admits when the front alone can't say which pressing a copy is [57777b4].

Then, testing a record shop's listing grid:
> "Hey, found a want list item!"

*Definitely Maybe* by Oasis, in the gold wantlist card. **The first real wantlist find.** The same test exposed tripled rows and good records marked "Not found", which were fixed [76910eb].

The README was rewritten for the app as it had become [bb30c79].

---

## Chapter 9: Colour (18 December, night)

> "Can we distinguish colour vinyl pressings? Christine is always looking for the best colour variants and stuff, that would be one of the best most helpful things."

After an honest answer about what's possible (a cover with no sticker can't say what colour is inside), the go-ahead came:
> "Look, I reckon that's worth it. Can we just let's just build all of that in."

**Coloured vinyl** [51ddde9] brought five things:
- the app reads the colour off hype stickers and finds that exact variant on Discogs;
- "You have it on black. This one's Coke Bottle Clear." Owning the album no longer counts as having it, so a new colour becomes a pick;
- wantlist by colour: "The red one you want!";
- her colour habit counts as taste;
- every colour variant of an album appears in its details, most wanted first.

---

## Chapter 10: Taking stock (18 December, late)

The owner raised the question every growing project faces:
> "Do you think this is all becoming way too convoluted? Are we adding way too many features?"

The answer: every feature still serves one idea, photograph it and see what she owns, wants or would love. The risk is crowded screens, not the number of features. The next stage is agreed: **a whole-app UX audit and a simplifying pass**, using recordings of her real flows.

To survive the length of the conversation, the project's working memory went into `CLAUDE.md` [7d7d857]:
- the vision;
- how they work together;
- every matching rule and the real mistake behind it.

This journey log started at the same time, so the story would be kept as well as the code.

---

## By the numbers (19 December 2026)

- **6 days** from the first message to coloured vinyl.
- **More than 50 commits**, all built and checked on GitHub's machines. Not one line of code was compiled on a Mac by the author.
- **85 automated tests**, many named after real records that once fooled the app.
- **Cost per scan: $0.**
- **Wantlist finds: 1** (*Definitely Maybe*). The real measure.

---

## Themes worth telling

- **Free as a design constraint.** The "40c is wild" moment shaped every decision that followed. The app reads with the phone first, then free models, and paid AI comes last and is optional.
- **Building blind.** No Mac and no device: the feedback loop was GitHub builds plus the owner's screen recordings, analysed frame by frame.
- **Real photos as the test suite.** Almost every matching rule exists because a real shelf, haul or listing produced a wrong answer, and each one became a test.
- **Honesty over confidence.** "Not found on Discogs" and "pressing unknown" beat a confident wrong match.
- **Built for one person.** Her corner on the wall, her top artists in the opening, her taste behind every pick, her colour habit, and never t.A.T.u.

---

## Keeping this log

Add a chapter after each milestone: the request in the owner's words, what was built (with commit hashes), and what real-world testing taught. Keep personal details out; this repo is public.
