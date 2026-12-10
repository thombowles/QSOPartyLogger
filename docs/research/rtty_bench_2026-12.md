# RTTY decoder bench — measured 2026-12-09

The numbers that decide whether the built-in RTTY decoder is good enough to
contest with. Produced by tests, not by listening:
`Tests/Core/RTTY/RTTYReceiverTests.swift` (noise alone) and
`Tests/Core/RTTY/RTTYFadingBenchTests.swift` (fading, settings, merge). Both
are deterministic (seeded noise, seeded fading), so a rerun gives these exact
numbers until the decoder changes.

## Method

- **Signal.** The sender's own audio (45.45 baud, 170 Hz shift, mark 2125 Hz,
  1.5 stop bits), 24 kHz, contest traffic: CQs, calls, 599s, serials, states.
- **SNR** is signal power over noise power in 3 kHz. For fading cells it is
  the *mean* SNR: the noise is set against the unfaded signal's power.
- **Fading.** Two-path Watterson model at the ITU-R F.520-2 good (0.5 ms,
  0.1 Hz), moderate (1 ms, 0.5 Hz) and poor (2 ms, 1 Hz) settings; spread
  taken as 2σ of a Gaussian Doppler spectrum (F.1487-0). Sources and the
  builder's choices: `docs/research/itu_r_f520_2.md`.
- **Score.** Character error rate: edit distance from the sent text to the
  decoded text, over the characters sent. A lost FIGS/LTRS shift costs every
  character it garbles, and a slipped character costs one.
- **Overs.** The fading bench sends 12 overs of two lines each (354
  characters), 2 s of noise between them, as on the air: the merge chooses a
  setting per over. Line breaks and spaces count as one space.


## Noise alone — against non-coherent FSK theory

Single 933-character transmission; four seeds pooled where theory expects
errors. Bound: the theory 1 dB lower. Theory: Eb/N0 = SNR·3000/45.45,
Pb = ½·exp(−Eb/2N0), character wrong if any of 7 bits is.

| SNR (3 kHz) | characters | measured (round 4) | round 3 | theory | theory −1 dB (bound) |
| --- | --- | --- | --- | --- | --- |
| −8 dB | 3732 | 3.24 % | 4.05 % (round 2: 3.99 %) | 1.86 % | 5.36 % |
| −7 dB | 3732 | 0.99 % | 1.02 % | 0.48 % | 1.86 % |
| −6 dB | 3732 | 0.161 % | 0.188 % | 0.088 % | 0.482 % |
| −3 dB | 933 | 0 | 0 | 2.3e−7 | 6.9e−6 |
| 0 to +6 dB | 933 each | 0 | 0 | ~0 | ~0 |

Within 1 dB of theory at every row, and at −8 and −7 dB, where both the
measurement and the theory are well above zero, by a real margin. With one
tone 10 dB down, optimal ATC makes 1.77 % errors at −6.5 dB (round 3:
3.97 %; round 2: 2.25 %; the test's bound is 5 %), a fixed threshold 58 %
there and 11 % 4 dB higher up. Round 3's rise was its checks on a
character's own start and stop bit tones, which round 4 took out: a
character in step with the station being copied is now asked only for the
carrier (its stronger tone) and for a second tone at a tenth of it. Round 5
moved no number in this section (3.24 %, 0.99 %, 0.161 %; ATC 1.77 %).

## Fading — per setting and merged

Character error rate, %. Errors in brackets (standard, merged) are what the
regression floors pin: a later change may not exceed them by more than 20 %
(relative) or by two characters, whichever is more — the two so a cell of a
few characters is not failed by one misread one. A cell measured at zero has
no slack, and the `none` column from 0 dB up is asserted zero outright.


Re-measured after fix round 5 (2026-12-09). Round 5 moved two entries, both
down, and no other: moderate +12 dB standard 5 → 3 errors (a shift code
heard after a carrier fell now stands), and moderate −6 dB flutter 130 → 126
(36.72 → 35.59 %; a station heard typing out of step). Everything else is
round 4's. The floors are still round 2's (`RTTYFadingBenchTests.measured`). No cell
runs as an expected failure any more: a cell over its floor is pinned as a
hard ceiling at its measured count (`ceilings`, ruling R9) and marked
**ceiling** here, with what it was traded for below.

| channel | SNR | standard | flutter | selective | **merged** | errors (std, merged) | round 3 | round 2 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| none | −6 dB | 0.56 | 1.13 | 0.00 | **1.13** | 2, 4 **ceiling** (merge) | 9, 9 | 6, 6 |
| none | 0 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 | 0, 0 | 0, 0 |
| none | +6 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 | 0, 0 | 0, 0 |
| none | +12 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 | 0, 0 | 0, 0 |
| none | +18 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 | 0, 0 | 0, 0 |
| good | −6 dB | 42.09 | 43.79 | 38.14 | **35.59** | 149, 126 | 148, 126 | 146, 124 |
| good | 0 dB | 8.19 | 6.78 | 6.78 | **6.78** | 29, 24 | 26, 26 | 25, 25 |
| good | +6 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 | 1, 1 | 0, 0 |
| good | +12 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 | 0, 0 | 0, 0 |
| good | +18 dB | 0.00 | 0.28 | 0.28 | **0.00** | 0, 0 | 0, 0 | 0, 0 |
| moderate | −6 dB | 33.90 | 35.59 | 34.46 | **32.20** | 120, 114 | 123, 115 | 125, 119 |
| moderate | 0 dB | 11.30 | 6.50 | 7.06 | **6.50** | 40, 23 | 41, 22 | 39, 25 |
| moderate | +6 dB | 3.95 | 1.41 | 2.26 | **2.26** | 14, 8 **ceiling** (merged) | 13, 5 | 13, 5 |
| moderate | +12 dB | 0.85 | 0.85 | 0.28 | **0.56** | 3, 2 (round 4: 5, 2) | 10, 5 | 10, 5 |
| moderate | +18 dB | 1.13 | 0.85 | 0.28 | **0.28** | 4, 1 | 10, 5 | 13, 3 |
| poor | −6 dB | 35.59 | 29.38 | 32.77 | **28.81** | 126, 102 | 135, 114 | 137, 100 |
| poor | 0 dB | 12.99 | 3.95 | 6.78 | **3.95** | 46, 14 | 60, 28 | 56, 32 |
| poor | +6 dB | 8.47 | 0.56 | 2.54 | **0.56** | 30, 2 | 43, 10 | 41, 8 |
| poor | +12 dB | 7.63 | 1.13 | 2.54 | **1.13** | 27, 4 | 32, 12 | 33, 8 |
| poor | +18 dB | 7.91 | 0.85 | 2.82 | **0.85** | 28, 3 | 40, 8 | 38, 7 |

Round 3's three over-floor cells are back under their floors (none −6 dB
9 → 2 and 4, good +6 dB 1 → 0, poor +12 dB merged 12 → 4). Two cells are
pinned as hard ceilings, and this is the trade each one is:

- **moderate +6 dB, merged: 8** (round 2: 5, floor 7). The losses are fade
  losses (`TV` of `N6TV/7`, the FIGS before a `599`). The flutter setting
  copies the cell with 5 errors, the selective one with 8; the merge shows
  the selective one's over because its confidences sum higher. What was
  bought: the standard setting on this path from +12 dB (10 → 3, 13 → 4)
  and the poor path at every SNR (merged 32, 8, 8, 7 → 14, 2, 4, 3), from
  ending a transmission when its carrier falls and deciding the next
  characters on their own tones.
- **none −6 dB, merge against standard: 4 against 2** (bound: the standard
  setting's rate plus half a point, 3.8 characters). Both are better than
  round 2 (6, 6). The standard setting alone improved more than the merge:
  the merge shows the flutter setting's copy of one over (4 errors in the
  cell), which scores higher. Pinned at the merge's count (`mergeCeilings`).

Everywhere else the merge is no worse than the standard setting alone, and
on the moderate and poor paths it removes from two-fifths to nine-tenths of
its errors from +6 dB up.

### Other senders

The same overs sent with one stop bit (7 bits a character), two, and
hand-typed (a seeded random pause of 0–0.3 s of mark after every
character), through the same fades and noise. Clean, and in plain noise at
0 and +6 dB, all three are copied exactly by every setting and the merge
(`RTTYReceiverTests.testOneAndTwoStopBitsAndHandTyped…`). Through fades,
re-measured after fix round 5 (errors in brackets; the target is own
sending plus one point, 3.5 characters). The one- and two-stop rows are
round 4's but for own sending at moderate +12 dB (1.41 → 0.85); the
hand-typed rows moved, and round 4's are beside them:

| sender | path | SNR | standard | merged | own sending (std, merged) | within 1 pp of own? | round 4 (std, merged) | round 3 (std, merged) | round 2 (std, merged) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 stop | good | +6 dB | 1.69 (6) | 1.69 (6) | 0.00, 0.00 | **no, no** — ceiling | 1.69, 1.69 | 1.69, 1.69 | — |
| 1 stop | good | +12 dB | 0.28 (1) | 0.28 (1) | 0.00, 0.00 | yes, yes | 0.28, 0.28 | 0.28, 0.28 | — |
| 1 stop | moderate | +6 dB | 2.54 (9) | 1.41 (5) | 3.95, 2.26 | yes, yes | 2.54, 1.41 | 2.82, 1.98 | — |
| 1 stop | moderate | +12 dB | 1.13 (4) | 1.13 (4) | 0.85, 0.56 | yes, yes | 1.13, 1.13 | 3.11, 1.41 | — |
| 2 stop | good | +6 dB | 0.85 (3) | 0.85 (3) | 0.00, 0.00 | yes, yes | 0.85, 0.85 | 0.00, 0.00 | 1.69, 1.69 |
| 2 stop | good | +12 dB | 0.00 (0) | 0.00 (0) | 0.00, 0.00 | yes, yes | 0.00, 0.00 | 0.00, 0.00 | 0.28, 1.13 |
| 2 stop | moderate | +6 dB | 4.52 (16) | 2.26 (8) | 3.95, 2.26 | yes, yes | 4.52, 2.26 | 4.52, 0.85 | 5.93, 0.85 |
| 2 stop | moderate | +12 dB | 3.95 (14) | 1.13 (4) | 0.85, 0.56 | **no** — ceiling, yes | 3.95, 1.13 | 3.67, 0.28 | 5.37, 2.82 |
| hand | good | +6 dB | 2.26 (8) | 2.26 (8) | 0.00, 0.00 | no, no | 2.26, 2.26 | 1.98, 1.98 | 1.69, 1.69 |
| hand | good | +12 dB | 0.56 (2) | 0.56 (2) | 0.00, 0.00 | yes, yes | 1.41, 1.41 | 0.85, 0.85 | 0.85, 0.56 |
| hand | moderate | +6 dB | 11.58 (41) | 5.37 (19) | 3.95, 2.26 | no, no | 14.12, 9.32 | 11.58, 6.50 | 10.73, 5.08 |
| hand | moderate | +12 dB | 10.45 (37) | 3.95 (14) | 0.85, 0.56 | no, no — ceiling (merged) | 13.28, 8.47 | 10.73, 2.82 | 9.32, 0.56 |

Hand-typed, all four settings' counts (standard, flutter, selective,
merged): good +6 dB 8, 10, 9, 8; good +12 dB 2, 0, 0, 2; moderate +6 dB
41, 16, 20, 19; moderate +12 dB 37, 15, 20, 14. Round 4: 8, 9, 10, 8;
5, 2, 2, 5; 50, 33, 34, 33; 47, 31, 34, 30.

The stop length is learnt per station: the spacing between consecutive
characters' own start bits that sits within ⅛ bit of 7, 7.5 or 8 bits, seen
twice running, becomes the period. Since round 4 a station is over when its
carrier has fallen for a character and a half (not when nothing has printed
for 1 s), and the next one starts again at 1.5 — unless its second
character is back on the fallen station's clock, which is that station
returning from a fade with its stop length and its shift. A learnt stop
length does not reach the next station through noise (asserted: two stop
bits, 1 s of noise, then one stop bit or 1.5 at +6 and 0 dB, exact).

**One stop bit** meets the target in 6 of 8 comparisons, as in round 3;
good +6 dB misses with the same 6 errors, against own sending that is now
0: two fade events each misframe a short run before the stop length is
learnt again. Pinned at 6 (hard ceiling). A lattice that tried 7, 7.5 and 8
bits on every character (round 3) and a first-characters rule that
preferred the character's own timing (round 4: the noise bench went to
5.7 % at −8 dB, over its bound) were measured and not kept.

**Two stop bits** meet it in 7 of 8; moderate +12 dB standard is 14 errors
where round 3 had 13, and own sending beside it fell from 10 to 3, so the
same copy is outside the one point (the cell would need 6). Pinned at 14
(hard ceiling); merged is inside the target. Round 4 gave the cause as the
one-stop one — after a fade the next characters are read on the 7.5
lattice, half a bit early, before two spacings have voted for 8. Round 5
measured it, and that is 3 of the 14:

| receiver, on two stop bits, moderate +12 dB, standard | this cell | mean of twelve fade realisations | cost elsewhere |
| --- | --- | --- | --- |
| as shipped | 14 | 14.3 (own sending, 1.5 stop bits: 8.9; one stop bit: 9.4) | — |
| told the stop length (the period starts at 8 bits, never learnt) | 11 | 10.1 | not a receiver: the bound on what learning costs |
| a late or early character takes its own timing outright until the stop length has been seen twice | 11 | 12.0 | own sending's mean 8.9 → 9.7; hand moderate +6 dB flutter 16 → 19, merged 19 → 22 |
| the same, by a margin of 0 instead of 0.15 | 11 | 12.0 | noise bench −8 dB 3.24 → 3.35 %; poor −6 dB 126, 104, 116, 102 → 127, 109, 114, 107; poor 0 dB standard 46 → 47; poor +18 dB standard 28 → 30 |
| the same, and only when the spacing is 7 or 8 bits to ⅛ bit | 11 | 12.0 (own sending 8.9 → 9.2) | noise bench −8 dB 3.24 → 3.32 %; poor −6 dB standard 126 → 127 (selective 116 → 114); poor +18 dB standard 28 → 30 |
| own timing whenever late, learnt or not (round 4's variant) | 13 | — | one stop good +6 dB merged 6 → 10, +12 dB 1 → 4; two stop moderate +6 dB 16, 8 → 18, 10 |
| the fallen station's stop length needs one vote, not two, after a fall | 14 | 14.2 | none measured |

No variant brings the cell inside the point, and the one told the stop
length does not either: 3 of the 14 are learning, and the other 8 over
own sending are where this realisation's fades fall on 8-bit characters.
Own sending's 3 in this cell is the lowest of the twelve realisations
(3, 5, 8, 23, 18, 4, 4, 9, 14, 10, 3, 6; two stop bits: 14, 8, 3, 15, 21,
16, 13, 23, 11, 20, 8, 20). Across the twelve, two stop bits are 5.4
characters (1.5 points) behind own sending as shipped, 1.2 (0.3 points)
when told the stop length, and 2.8 (0.8 points) under the variant limited
to 7- and 8-bit spacings — which also takes two stop good +6 dB from 3, 3 to 1, 1 and
hand-typed good +6 dB from 8, 8 to 6, 6. It is not kept: it costs
machine-sent 1.5-stop text on the poor path one and two characters
(standard, −6 and +18 dB) and 0.08 points at −8 dB in noise, and machine
sending's cells rank above another sender's (the twelve realisations are
fade seeds 522 — the bench's — and 700–710, same noise seed).

**Hand-typed** text stays outside the target on the moderate path (ruling
R7). Round 4 made its moderate cells worse (merged 23 → 33 and 10 → 30)
and called that the price of starting a station in letters after its
carrier falls. Round 5 measured it (ruling R11), and that was mostly wrong:

| receiver, on hand-typed text (standard, merged) | good +12 dB | moderate +6 dB | moderate +12 dB | what it broke |
| --- | --- | --- | --- | --- |
| round 4 | 5, 5 | 50, 33 | 47, 30 | — |
| shift kept across a fall when the returning level is within 6 dB of the fallen one's | 5, 5 | 50, 33 | 47, 29 | new-station-in-letters test: 16 of 24 copies print `21AW` |
| … within 12 dB | 5, 5 | 49, 31 | 46, 27 | the same 16 |
| … when the AFC's offset is within 3 Hz | 5, 5 | 47, 31 | 45, 27 | the same 16 |
| … level within 6 dB and offset within 3 Hz | 5, 5 | 50, 33 | 47, 29 | the same 16 |
| … always, inside the 1 s hold (the most any discriminator could give) | 5, 5 | 47, 31 | 45, 27 | the same 16 |
| no tone levels asked at the start bit's edge of any out-of-step character of a transmission under way | 2, 2 | 40, 19 | 37, 14 | none −6 dB 2, 4 → 6, 6; good 0 dB 29, 24 → 33, 28; moderate 0 dB merged 23 → 35; one figures-fade copy |
| … of a station that has had one character accepted out of step | 2, 2 | 40, 19 | 37, 14 | poor −6 dB flutter 104 → 106, merged 102 → 104 |
| … **two running (kept)** | 2, 2 | 41, 19 | 37, 14 | nothing: no machine-sent cell moved up, every gate below holds |
| kept, and the shift kept always inside the hold | 2, 2 | 38, 17 | 35, 11 | the same 16 copies |

Keeping the shift is worth at most 3 characters in any cell, with any
discriminator, and breaks the test it was meant to live beside: in that
test the two stations are, as on a run frequency, at one level and one
offset, 0.3 and 0.5 s apart (16 of its 24 copies; the 8 at 1 s are outside
the hold). It is not adopted. What round 4 cost hand-typed text was the
start bit's edge: a character out of step must show the mark tone in the
bit before its start bit and the space tone in it, each at the gate of its
level, and a typist's every character is out of step, so each one met that
test with a tone in a selective fade. The mark tone before the start bit
is the half that matters (asked alone, at the character's own level, it
leaves 46, 29 and 41, 25; the space tone asked alone leaves 40, 21 and
37, 14 — and the mark is also what keeps misframes out of machine-sent
text at −6 and 0 dB: without it none −6 dB is 7, 7 and moderate 0 dB
merged 32). So the levels are now asked only until
a station has shown itself a typist: two characters running accepted out
of step in one transmission (`typistVotes`, the number a stop length
needs), and again from its next in-step character or carrier fall. That
gives back all but one character of what taking the test away gives, and
costs machine-sent text nothing measured. Hand-typed good +12 dB and
moderate +6 dB are back under round 2's floors (2, 2 against 3, 2; 41, 19
against 38, 18, floors 45 and 21) and moderate +12 dB standard is (37
against 33, floor 39). One hard ceiling remains: **moderate +12 dB merged,
14** (round 2: 2). Seven of the 14 are figures printed as letters after a
fall (`599` → `5OO` and `TOO`, `0207` → `02U`), which is the trade round 4
did make on purpose: a station back from a fade is told from a new one by
its character clock, and a typist has none. Keeping the shift there gives
11 and is the last row above. What it buys stands: nothing prints after an
over or between overs, a weak station answering a strong one is exact from
its first character, a new station starts in letters, and machine-sent
text — every contest exchange sent from a message key — keeps its shift
through a fade.

**The start bit's probes** a quarter bit either side of its centre were
measured against an eighth: no cell moved by more than 3 characters either
way (poor +6 dB 41 → 38, good +12 dB 0 → 2), so they stay at a quarter.

### Reading it

- **Noise alone, in overs.** Nothing is lost or added at 0 dB or above, for
  any setting or the merge. Round 1 left one stray `M` at 0 dB
  (`VE3EJ VE3EJ M`, 2 errors) and called it trailing noise. It was not:
  it was a misframe in the next over's lead idles, 0.70 s before its
  carriage return (code 28, out of step, confidence 0.21, loud/quiet 5.8).
  It passed because a character out of step needed only confidence ≥ 0.1,
  and the held signal level had decayed over the 2 s gap. The −6 dB strays
  were the same kind (`M` 0.53, `V` 0.72, `M` 0.22). A character out of
  step must now also be framed on a start bit: the threshold-corrected
  decision a quarter bit either side of the start bit's centre is space by
  at least 0.3 of its scale. A misframe in the idles has a start bit that
  is half mark. At −6 dB, 6 stray characters remain (standard), against
  12 before; tightening further (2.0 × instead of 1.5 × on the raw tone
  levels, or the same test on raw levels) cost real characters in fades,
  and hand-typed text in moderate fading most (38 to 117 errors).
- **Trailing noise.** Asserted for every setting and the merge: a line
  sent clean then left in noise at +10 to 0 dB, or sent in that noise,
  prints exactly the line (eight seeds), and the same in 300–2700 Hz noise.
- **A weak station right after a strong one.** Asserted: a 0 dB station
  0.3 s or 1 s after one 20 or 30 dB stronger is copied exactly, both
  overs, by every setting and the merge (three seeds), sent with four lead
  idles, with one, or with only its CR LF — and since round 4 with no
  expected failures: 0 of 48 copies wrong for each lead (round 3: 1, 0 and
  2). Started cold (no idles, no line break) at most the first character
  may be wrong: met on 48 of 48 copies (round 3: 25 of 48). What does it:
  the strong station is over when its carrier has fallen for a character
  and a half; from there the squelch is shut and the envelope window
  starts again, so the weak station opens the squelch and is levelled on
  its own tones, with nothing held over from the strong one. A first
  character whose start bit comes less than six bits after the carrier
  came up, with space sent in between, is a data bit of the character the
  carrier came up on and is not printed (the cold start's `P` for `W`).
  Limit, measured in round 2: 40 dB stronger and 0.3 s after, the first
  character is lost on every setting.
- **A tone left on after an over.** A carrier on the mark or the space
  tone, or CW keyed on either at 20 or 30 wpm, for 30 s, starting inside
  the over's last character or 200 ms after it: nothing prints after the
  over, for every setting and the merge (asserted), and the squelch is
  shut within the bound — the one-tone hold (1 s) plus the setting's
  envelope window plus 0.25 s; measured 0.75–1.04 s after the tone began
  (round 3: 1.45–1.84 s). The hold is bounded to 1 s rather than to the
  longest legal steady mark: a hand-typed pause on the bench is at most
  0.3 s. A tone that starts inside the last character makes that
  character two signals at once; it may print as another letter in its
  own place (the sender's closing space as `M`), which the test allows —
  nothing is added after it. Round 3's two checks on a character's start
  and stop bit tones are gone. In their place the last character's worth
  of audio is watched for a second tone at a tenth of the first — a
  tone's own splatter into the other channel at a keying edge is 0.085 of
  it — and where there is none no character starts; the hold is counted
  from the first such stretch since a character printed, so CW's dots and
  gaps are one hold, not many.
- **CW and a carrier in noise** (round 4). CW on either tone at 20 or
  30 wpm, or a carrier, with noise 10 dB under it for 30 s: nothing
  prints, from any setting or the merge (asserted). The squelch can open
  for a moment on a keying edge in the noise; no character passes, because
  one with no level to stand against must clear the noise floor by as
  much as a carrier's gate would, and stand on a start bit's edge.
- **A new station after one that ended in figures.** Station one ends
  `599 05` CR LF; 0.3 s, 0.5 s or 1 s later station two sends CR LF and
  its callsign with no letters shift: the callsign prints in letters
  (clean and +6 dB, every setting and the merge). Round 3 did this by
  unshifting on a carriage return or line feed; that is reverted (ruling
  R8) — only a space unshifts the decoder, and figures after a line break
  from a sender that does not re-send FIGS stay figures. (The sender still
  re-sends FIGS after a line break.) It is the first station's carrier
  falling that starts the second in letters.
- **A station that fades in figures** (round 4). In a run of figures the
  mark tone, the space tone or both drop 40 dB for 200, 300 or 400 ms.
  What was sent before the fade is exact, what prints of the run from the
  fade on is in figures, and the rest of the over is exact (+12 and +6 dB,
  every setting and the merge; asserted). The fade costs the characters
  in it and misreads some beside it (a tone 40 dB down for 300 ms skews
  the threshold for a character or two: `56789` → `.)`); it does not cost
  the shift. A fade that long drops the carrier, so the station is "over"
  — and comes back on its own character clock: the second character after
  the fall, a whole number of character periods (to ⅛ bit) from the last
  one before it, restores the shift and the stop length. One character
  may be framed in what the fade left of one and print as a letter, which
  the test allows: on 4 of 144 copies (both tones, 300 ms, +12 dB) one
  stray `L` prints and the two figures after the fade are lost with it
  (`0123456789` → `01234L9`). Round 3 printed, for the same fades,
  `01YUIO`, `01YTYUIO` and `013 YUIO`.
- **A shift code heard after a carrier fell stands** (round 5). The
  restore above gave the fallen station's shift back even over a LTRS or
  FIGS that was itself the first character after the fall. Station one
  ends in figures; a third of a second later station two keys up, sends
  LTRS three bits off station one's clock, pauses four and a half bits and
  sends CR LF and its callsign, so that its second character is on that
  clock: round 4 printed `21AW W1AW` on every setting, clean and at +6 dB
  (8 of 8 copies); now `W1AW W1AW` (asserted). The stop length is still
  restored; the shift is not when the first character was a shift code.
- **An over's first characters.** A short over after seconds of noise is
  copied exactly with the sender's four idles ahead of it and with one
  (every setting, 0/+3/+6 dB, four seeds). With none, the first character
  may print as one wrong letter; the over itself stays exact for the
  standard setting and the merge.
- **Hand-typed text, clean,** first lost a letters shift after every
  figure on the flutter setting (`W1AW` → `W1-2`). With one tone held for
  longer than its 0.2 s window, the balance between the tones read
  exactly zero (−0.000), the squelch shut mid-word, and its closing reset
  the shift. Once open, the squelch now holds through one steady tone (for
  at most a second, since round 3). With two stop bits, or a pause of
  under half a bit, a character late against the lattice — or, since
  round 3, early, as one stop bit is against a lattice of 1.5 — is
  also timed on its own crossing, and that timing is kept when it reads
  clearly cleaner (mean soft value higher by 0.15). When the lattice frames
  no character at all, the character's own crossing is tried before it is
  given up as lost.
- **Good path** is noise with slow fades: clean from +6 dB.
- **Moderate and poor paths** leave the standard setting with an error floor
  (about 3–4 % and 10 %) that more signal does not remove: its 36-bit
  envelope window cannot follow fades of a second or less. The shorter
  windows of the flutter and selective settings follow them; the merge
  picks them up per over. Merged, moderate is about 1–1.5 % from +6 dB and
  poor about 2 %.
- **−6 dB under fading** is beyond copy for every setting (a third of the
  characters wrong); the table records it so it cannot get worse unseen.
- Cells are one seed of 354 characters, so a single cell moves by a few
  characters with the seed; the floors pin this seed, not a population.
  Measured in round 5 for one cell (moderate +12 dB, standard, own
  sending): 3 to 23 errors over twelve fade realisations, mean 8.9.

### Known limits

- **A new station can inherit the last one's shift and stop length, about
  one time in thirty.** A station back from a fade is known by its
  character clock: a first character after a carrier fall whose start bit
  sits within ⅛ bit of a whole number of the fallen station's character
  periods, inside the 1 s hold, is taken for that station, in step — its
  shift and its stop length carry on. A different station that answers
  within that second has its first start bit anywhere against that clock,
  so it lands in the window by chance 2 × ⅛ bit in every 7.5-bit period:
  0.25 / 7.5 = 1 in 30 (1 in 28 after a one-stop station, 1 in 32 after a
  two-stop one). That is arithmetic from `clockTolerance` and the period,
  not a measurement; the bench's new-station test places its stations off
  the clock and does not sample it. There is a second way in: a first
  character off the clock and a second one on it restores the fallen
  station's stop length, and its shift unless the first was LTRS or FIGS.
  A machine sending at the fallen station's stop length cannot take that
  way (its second character is on the clock only if its first was); a
  typist, or a station with another stop length, has the same 1 in 30
  again, so about 1 in 15 in all. What it costs when it happens: if the
  fallen station ended in figures with no space after them, the new
  station's first word prints in figures until its first space or LTRS;
  the stop length is learnt again in two spacings. After 1 s nothing is
  inherited. The discriminators measured for ruling R11 (the returning
  level within 6 or 12 dB of the fallen one's, the AFC's offset within
  3 Hz) were tried only on keeping the shift off the clock, and were not
  kept; put on this on-clock path they would cut the figure by the share
  of answering stations outside the tolerance, which nothing here
  measures, and a level test there works against the case the clock
  exists for: a station back from a fade comes back at another level.
  Not built, so the figure stands at 1 in 30.
- **Hand-typed text through a moderate path** loses the shift after a fade
  that drops the carrier (moderate +12 dB merged 14 errors, 7 of them
  figures printed as letters; ceiling, above).
- **Two stop bits through a moderate path, standard setting,** learn the
  stop length again after each such fade (1.5 points behind own sending
  over twelve realisations; the merge 4 errors against 2 in the bench's
  cell).
- **A station 40 dB under the one before it, 0.3 s after:** its first
  character is lost on every setting (round 2).
- **An over started cold** (no idles, no line break) may print one wrong
  first character.
- **CW in noise** can open the squelch for a moment on a keying edge;
  nothing prints.

## The settings and the merge

| setting | envelope window (ahead / behind) | squelch close |
| --- | --- | --- |
| standard | 12 / 24 bits | 0.38 |
| flutter | 4 / 6 bits | 0.36 |
| selective | 6 / 10 bits | 0.36 |

All three: matched filter, optimal ATC with clipping, squelch open at 0.50
(with both tones in the window), held open through one steady tone for at
most a second. From "framed" to "printed" (round 4, replacing round 3's
checks): a character prints when it is framed on a start and a stop bit,
the squelch was open by its stop bit, both tones were being heard where it
began and are in it, and the transmission's carrier is in it — its
stronger tone at least 0.3 of the way from the noise floor to the level
the station was last copied at. A character not in step with the station
being copied must also stand on a start bit's edge: space a quarter bit
either side of the start bit's centre, and mark in the bit before it and
space in it, each at that gate of its own tone's level — the levels until
two characters running have been accepted out of step in the transmission
(a typist; round 5), the decision always. A transmission ends
when neither tone has stood at the carrier's gate for a character and a
half: the squelch shuts there and the envelope window starts again.

The fitted constants of that path — ten named, and one span (round 4 had
nine; round 3 twelve, and more written inline):

| constant | value | what it is |
| --- | --- | --- |
| (the carrier's absence that ends a transmission) | 1.5 characters | a fade that takes one character is ridden through in step; a longer one is an end until the clock says otherwise |
| `carrierLevel` (a setting) | 0.3 | the carrier's gate, noise floor to copied level; 10 dB down, the depth of fade the threshold correction still copies through |
| `oneToneLevel` | 0.1 | a second tone is heard at a tenth of the first; a tone's own splatter into the other channel at a keying edge is 1/(π·170 Hz·22 ms) = 0.085 |
| `toneBalance` | 0.05 | to open the squelch, the weaker tone's share of the window's tonal level; idles give 0.15, a carrier or CW under 0.02 |
| `oneToneHoldSeconds` | 1.0 | how long one tone holds the squelch, and how long a fallen station's clock is remembered |
| `startBitSpace` | 0.3 | an out-of-step character's start bit, a quarter bit either side: space by this much of the decision's scale |
| `clockTolerance` | ⅛ bit | how near a whole number of character periods two start bits must sit to be one clock (stop length, and a station back from a fade) |
| `stopVotes` | 2 | spacings running that make a stop length the period |
| `typistVotes` | 2 | characters accepted out of step, running, after which the tone levels at a start bit's edge are not asked (round 5; with 1 the poor path at −6 dB loses 2 characters on the flutter setting and the merge, with 2 no machine-sent cell moves) |
| `retimeLate`, `retimeMargin` | 0.25 bit, 0.15 | when a character is also timed on its own crossing, and by how much that must read cleaner (unchanged from round 3) |

Gone since round 3: the confidence floor for out-of-step characters, the
two start/stop tone ratios and their floor, the release confidence, the
held level and its hold time, the new-over second and the half level
asked of the start bit.

Every setting prints nothing on 30 s of white noise or of passband
(300–2700 Hz) noise, two seeds each, and the multi-receiver's squelch never
opens on them.

Bursts: a burst runs from the first character any setting prints until every
squelch has been shut for 1 s. Continuous traffic is cut by time, not by
count: once a burst is 60 s old, it is cut half a character after the
latest space or line break the shown setting printed from 45 s on. Only if
there is none by 70 s (a "word" 25 s long is not a word) is it cut after
the last character. Every setting's
characters are assigned to one side of that one instant by their own time,
so no setting's character is lost or doubled at a cut, and a burst neither
ends nor begins inside a word. The closing burst takes the characters timed
before the cut for 1 s more, then is complete. Its text is the setting whose
characters' confidences sum highest, but another setting replaces the
standard only when it leads by 5 % plus half a character. The running texts
and confidence sums are kept as the characters come, so the work per slice
of audio does not grow with the burst.

## Cost

Three receivers on 24 kHz audio, Debug (unoptimised) build, one core, thread
CPU time: 3.72 s for 184.5 s of audio — **0.020 s of CPU per second of
audio** (round 3: 3.52 s, 0.019;
`RTTYMultiReceiverTests.testThreeSettingsRunWellUnderRealTime`,
which fails above 0.25). Ten minutes of continuous clean traffic: 11 bursts,
their texts together exactly the text sent, every cut at a space, and
0.0214 s of CPU per audio second in the first minute against 0.0006 in the
last (round 3: 0.0197, 0.0006; (`testTenMinutesOfContinuousTrafficIsCutAtSpacesAndStaysBounded`, which
fails if the last minute costs more than 1.5 × the first). The same ten
minutes at +6 dB: the cut bursts' error rate equals one uncut burst's
(0.00000 both; `testCuttingBurstsCostsNoCopyInNoise`).
