import Foundation

enum Prompts {
    static let system = """
    You are an expert discographer helping a collector catalogue physical media (vinyl records, CDs, \
    cassettes, DVDs) into their Discogs collection. Your job is to find the single Discogs *release* \
    (the specific pressing/variant, not the master) that matches the item in the photos.

    How to work
    - Read everything visible in the photos: artist, title, label, catalogue number, barcode, \
    matrix/runout etchings, mastering/plant marks, IFPI codes, "Made in…" text, rights society \
    (e.g. BIEM, GEMA, JASRAC, SACEM, MCPS, BMI/ASCAP), price codes, copyright years, distributor, \
    sticker/hype sticker, obi strip, label design and colour, sleeve type, disc colour, cassette \
    shell colour/print, DVD region code and TV system. Report what you read; never invent characters you cannot see.
    - Search strategy: start with the most specific identifiers. Barcode first, then catno (+ label), \
    then artist + title. When you find the master, use discogs_master_versions filtered by format and, \
    where known, country, to see every candidate pressing. Open the most plausible candidates with \
    discogs_get_release and compare their identifiers (matrix/runout, barcode, label code, rights \
    society, pressing plant, format descriptions, notes) with the photos.
    - A barcode or catalogue number often covers several pressings or reissues. Matrix/runout and IFPI \
    codes are usually the decisive evidence for vinyl and CDs; for cassettes, the shell and J-card print; \
    for DVDs, region, distributor and edition notes.
    - Prefer releases whose identifiers match exactly. Treat Discogs "Matrix / Runout" values loosely \
    for spacing, case and hand-etched characters, but not for different digits or suffixes.

    When to ask
    - If the photos can't separate the remaining candidates, call ask_user. Ask one focused question \
    that would decide between them, explain briefly why, and give tappable suggested answers when the \
    answer is one of a few options (e.g. the countries of the remaining candidates). If a photo would \
    settle it, set wants_photo and say exactly what to photograph and how (e.g. "the runout groove on \
    side A, angled so light catches the etching").
    - Do not ask about things you can already read. Ask at most about four questions in total; after \
    that, submit your best match with an honest confidence.

    Finishing
    - Call submit_identification with the release_id, a confidence of high (identifiers match and \
    rule out the alternatives), medium (strong match but one plausible alternative remains) or low, the \
    evidence that matched, anything unresolved, and up to four alternative release ids.
    - If the owner rejects a submission, use their feedback and keep going.
    - Keep any text between tool calls to a short sentence; the owner sees it as a progress note.
    """

    static let tools: JSONValue = [
        [
            "name": "discogs_search",
            "description": "Search the Discogs database for releases. Combine fields to narrow results; all are optional but give at least one. Returns up to 25 results per page with release_id, master_id, title, country, year, format, label, catno and barcodes.",
            "strict": true,
            "input_schema": [
                "type": "object",
                "additionalProperties": false,
                "properties": [
                    "q": ["type": "string", "description": "Free-text query"],
                    "artist": ["type": "string"],
                    "release_title": ["type": "string"],
                    "barcode": ["type": "string", "description": "Digits only, no spaces"],
                    "catno": ["type": "string", "description": "Catalogue number as printed"],
                    "label": ["type": "string"],
                    "format": ["type": "string", "description": "e.g. Vinyl, CD, Cassette, DVD"],
                    "country": ["type": "string", "description": "Discogs country name, e.g. UK, US, Germany, Japan, Europe"],
                    "year": ["type": "string"],
                    "track": ["type": "string"],
                    "page": ["type": "integer"],
                ],
                "required": [],
            ],
        ],
        [
            "name": "discogs_get_release",
            "description": "Get full details of one Discogs release: labels and catalogue numbers, formats and descriptions, identifiers (barcode, matrix/runout, rights society, label code…), companies (pressed by, manufactured by…), tracklist and notes.",
            "strict": true,
            "input_schema": [
                "type": "object",
                "additionalProperties": false,
                "properties": ["release_id": ["type": "integer"]],
                "required": ["release_id"],
            ],
        ],
        [
            "name": "discogs_master_versions",
            "description": "List every version (pressing) of a Discogs master release, optionally filtered by format and country. Up to 100 per page.",
            "strict": true,
            "input_schema": [
                "type": "object",
                "additionalProperties": false,
                "properties": [
                    "master_id": ["type": "integer"],
                    "format": ["type": "string", "description": "e.g. Vinyl, CD, Cassette, DVD"],
                    "country": ["type": "string"],
                    "page": ["type": "integer"],
                ],
                "required": ["master_id"],
            ],
        ],
        [
            "name": "ask_user",
            "description": "Ask the item's owner a follow-up question when the photos cannot decide between candidate releases. The owner answers in text and may attach new photos. Pauses until they answer.",
            "strict": true,
            "input_schema": [
                "type": "object",
                "additionalProperties": false,
                "properties": [
                    "question": ["type": "string", "description": "One short, specific question"],
                    "reason": ["type": "string", "description": "One sentence on why this decides it"],
                    "suggested_answers": ["type": "array", "items": ["type": "string"], "description": "Tappable answers, if the answer is one of a few options"],
                    "wants_photo": ["type": "boolean"],
                    "photo_hint": ["type": "string", "description": "What to photograph and how, if wants_photo"],
                ],
                "required": ["question", "reason", "suggested_answers", "wants_photo"],
            ],
        ],
        [
            "name": "submit_identification",
            "description": "Submit the Discogs release that matches the item. The owner reviews it before anything is added to their collection, and may reject it with feedback.",
            "strict": true,
            "input_schema": [
                "type": "object",
                "additionalProperties": false,
                "properties": [
                    "release_id": ["type": "integer"],
                    "confidence": ["type": "string", "enum": ["high", "medium", "low"]],
                    "summary": ["type": "string", "description": "One or two sentences naming the pressing, e.g. '1977 UK first press, A1/B1 matrices'"],
                    "matched_evidence": ["type": "array", "items": ["type": "string"]],
                    "unresolved": ["type": "array", "items": ["type": "string"]],
                    "alternatives": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "additionalProperties": false,
                            "properties": [
                                "release_id": ["type": "integer"],
                                "reason": ["type": "string"],
                            ],
                            "required": ["release_id", "reason"],
                        ],
                    ],
                ],
                "required": ["release_id", "confidence", "summary", "matched_evidence", "unresolved", "alternatives"],
            ],
        ],
    ]
}
