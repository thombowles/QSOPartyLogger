# KSQP — who a non-Kansas entrant may work for credit

Researched 2026-07-25. Narrow follow-up to the original KSQP verification, which
banked counties, points, multipliers and the 1×1 tracker but left
`outStateWorksHomeStationsOnly` unset — so the definition defaulted to `false`
and credited a non-Kansas entrant for working another non-Kansas station.

## Source

- **2026 Kansas QSO Party Rules** (fetched 2026-07-25):
  https://ksqsoparty.org/rules/KSQPRules2026.pdf — extracted with `pdftotext
  -layout` to [`ksqp_rules_2026.txt`](ksqp_rules_2026.txt). Headed "29 Aug 2026
  1400 – 0200 UTC / 30 Aug 2026 1400 – 2000 UTC", matching the bundled schedule.

## The rule

The restriction is the party's stated OBJECT, and it names both sides:

> "OBJECT
> Stations outside of Kansas work as many Kansas stations in as many Kansas
> counties as possible. **Stations in Kansas work everyone.**"

The multiplier table draws the same line, and caps the two sides differently:

> "Kansas Stations – maximum of 64 multipliers including: US states (50) …
> Canadian provinces/territories (13) … DX (1)"
>
> "**Non-Kansas Stations – maximum of 105 Kansas county multipliers**"

The exchange confirms which side sends what:

> "Kansas stations send signal report and county. Stations outside of Kansas
> send signal report and state, Canadian province, or DX."

## Decision

Ship `outStateWorksHomeStationsOnly: true`.

This is the "aim, not a prohibition" case. The QSO POINTS section — "Complete
non-duplicate Phone contacts are worth 2 points, complete non-duplicate CW or
RTTY contacts are worth 3 points" — is not itself scoped by location, so read in
isolation a non-Kansas pair could claim points while adding no multiplier.

Resolved exactly as for NJQP, IAQP, NHQP, PAQP, SDQP, NYQP and ILQP: ship the
flag, so a stray contact is visibly flagged as no-credit rather than silently
scoring. KSQP's wording is in fact the *strongest* of that group — it is
verbatim parallel to SDQP's OBJECT, and adds the explicit "Stations in Kansas
work everyone" counterpart that makes the asymmetry deliberate rather than
incidental.

## Scoring effect

A non-Kansas entrant's log containing a non-Kansas contact previously scored
that row at 2 or 3 points and counted it for dupe purposes. It now scores zero
and is excluded. Kansas entrants are unaffected — the flag only applies when the
operator is out of state.

## The FT4/8 category — noted 2026-07-25, acted on in part 2026-12-02

The 2026 rules carry an FT4/8 category with its own scoring ("See below for
special FT4/8 category rules"), and the bundled definition predates it. It was
out of scope here, and recorded so it would not be mistaken for verified.
Miscellaneous rule 16 is the whole of it:

> "FT4/8 Log grid square. You may turn in a combination of FT4 and FT8
> contacts. The same station may be worked once on FT4 and once on FT8 per
> band/county. Turn in a separate log (text file, ADIF or Cabrillo format)
> named YOURCALL_FT.LOG. In-state and out-of-state winners will be determined
> by counting non-duplicate contacts (no multipliers). **Don’t include FT4/8
> contacts in your regular KSQP log.**"

**Acted on 2026-12-02, for the regular log.** `ksqp.json` gains
`"excludedModes": ["FT8", "FT4"]`. The pickers leave both out, typing either
is refused, and the radio bar warns while the next contact would be logged in
one of them. A row logged in either anyway earns no points and no multiplier.
RTTY stays ("complete non-duplicate CW or RTTY contacts are worth 3 points"),
and so does PSK31, which the rules never name.

**Out of the Cabrillo file too, later on 2026-12-02.** `ksqp.json` gains
`"cabrilloOmitsExcludedModes": true`, since the sentence asks for exactly that:
"Don’t include FT4/8 contacts in your regular KSQP log." The Cabrillo file
leaves such a row out and its derived `CATEGORY-MODE:` describes the rows that
remain; the ADIF keeps every row. Until then the export wrote the row and the
notes said to keep FT8 and FT4 out of the log.

**Still not modelled:** the category itself, meaning its grid-square exchange,
its once-on-FT4-and-once-on-FT8 dupe rule, its separate log and its count-only
scoring. One party file describes one contest.

**Recorded as a caveat 2026-12-02.** The notes now end with KNOWN LIMITATION 1,
"THE FT4/8 CATEGORY IS A WHOLE SECOND ENTRY", and `gen_caveats.py` copies it
into one `cosmetic` caveat, as NEQP's FT8/FT4 competition is recorded. The
setup sheet shows it as a grey note and raises no warning, because the regular
log loses nothing by it: the rules make the category a second entry, "Only one
entry per call sign is allowed plus one FT4/8 entry", not part of the first.
Its detail quotes rule 16 and that ENTRIES line, and every quote is checked
against the banked text. KSQP stays verified; a recorded gap in coverage is not
an unconfirmed rule.

**Re-read 2026-12-02.** The PDF at the same URL (Last-Modified 2026-07-18)
extracts to the banked text unchanged: a word-level diff of its 2295 words
finds nothing. The home page still links "Official 2026 Rules", and no 2027
edition is posted.
