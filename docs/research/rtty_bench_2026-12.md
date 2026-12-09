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

| SNR (3 kHz) | characters | measured | theory | theory −1 dB (bound) |
| --- | --- | --- | --- | --- |
| −8 dB | 3732 | 4.05 % (round 2: 3.99 %) | 1.86 % | 5.36 % |
| −7 dB | 3732 | 1.02 % | 0.48 % | 1.86 % |
| −6 dB | 3732 | 0.188 % | 0.088 % | 0.482 % |
| −3 dB | 933 | 0 | 2.3e−7 | 6.9e−6 |
| 0 to +6 dB | 933 each | 0 | ~0 | ~0 |

Within 1 dB of theory at every row, and at −8 and −7 dB, where both the
measurement and the theory are well above zero, by a real margin. With one
tone 10 dB down, optimal ATC makes 3.97 % errors at −6.5 dB (round 2:
2.25 %; the test's bound is 5 %), a fixed threshold 61 % there and 14 %
4 dB higher up. The rise since round 2 is most likely round 3's checks on
a character's own tones (a stricter form of them took this bench to 32 %);
not isolated.

## Fading — per setting and merged

Character error rate, %. Errors in brackets (standard, merged) are what the
regression floors pin: a later change may not exceed them by more than 20 %
(relative) or by two characters, whichever is more — the two so a cell of a
few characters is not failed by one misread one. A cell measured at zero has
no slack, and the `none` column from 0 dB up is asserted zero outright.


Re-measured after fix round 3 (2026-12-09). The floors are still round 2's
(`RTTYFadingBenchTests.measured`); a cell over its floor is marked **over**
and runs as an expected failure naming why (`overFloor`) — not re-pinned.

| channel | SNR | standard | flutter | selective | **merged** | errors (std, merged) | round 2 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| none | −6 dB | 2.54 | 0.85 | 2.54 | **2.54** | 9, 9 **over** | 6, 6 |
| none | 0 dB | 0.00 | 0.56 | 0.00 | **0.00** | 0, 0 | 0, 0 |
| none | +6 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 | 0, 0 |
| none | +12 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 | 0, 0 |
| none | +18 dB | 0.00 | 0.28 | 0.00 | **0.00** | 0, 0 | 0, 0 |
| good | −6 dB | 41.81 | 43.22 | 38.98 | **35.59** | 148, 126 | 146, 124 |
| good | 0 dB | 7.34 | 6.21 | 6.21 | **7.34** | 26, 26 | 25, 25 |
| good | +6 dB | 0.28 | 0.56 | 0.00 | **0.28** | 1, 1 **over** | 0, 0 |
| good | +12 dB | 0.00 | 0.00 | 0.56 | **0.00** | 0, 0 | 0, 0 |
| good | +18 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 | 0, 0 |
| moderate | −6 dB | 34.75 | 37.57 | 37.85 | **32.49** | 123, 115 | 125, 119 |
| moderate | 0 dB | 11.58 | 6.50 | 9.32 | **6.21** | 41, 22 | 39, 25 |
| moderate | +6 dB | 3.67 | 1.41 | 1.69 | **1.41** | 13, 5 | 13, 5 |
| moderate | +12 dB | 2.82 | 1.41 | 1.41 | **1.41** | 10, 5 | 10, 5 |
| moderate | +18 dB | 2.82 | 1.41 | 1.41 | **1.41** | 10, 5 | 13, 3 |
| poor | −6 dB | 38.14 | 34.18 | 30.79 | **32.20** | 135, 114 | 137, 100 |
| poor | 0 dB | 16.95 | 7.91 | 9.60 | **7.91** | 60, 28 | 56, 32 |
| poor | +6 dB | 12.15 | 2.82 | 5.37 | **2.82** | 43, 10 | 41, 8 |
| poor | +12 dB | 9.04 | 3.39 | 2.82 | **3.39** | 32, 12 **over** | 33, 8 |
| poor | +18 dB | 11.30 | 2.26 | 1.69 | **2.26** | 40, 8 | 38, 7 |

Over their floors: none −6 dB (9 against 6, floor 8) — early characters are
now retimed on their own crossing as well as late ones, which a one-stop
sender after a new over needs, and at −6 dB one noise crossing more is
taken; good +6 dB (1 against 0), not isolated — it came with round 3's
timing and tone checks and stayed in every variant measured but one that
cost the poor path five merged characters; poor +12 dB merged (12 against
8, floor 10) — the tone floor asked of out-of-step characters drops some
after deep selective fades.

The merge is never worse than the standard setting alone, and on the
moderate and poor paths it removes from half to four-fifths of its errors
from +6 dB up.

### Other senders

The same overs sent with one stop bit (7 bits a character), two, and
hand-typed (a seeded random pause of 0–0.3 s of mark after every
character), through the same fades and noise. Clean, and in plain noise at
0 and +6 dB, all three are copied exactly by every setting and the merge
(`RTTYReceiverTests.testOneAndTwoStopBitsAndHandTyped…`). Through fades,
re-measured after fix round 3:

| sender | path | SNR | standard | merged | own sending (std, merged) | within 1 pp of own? | round 2 (std, merged) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 stop | good | +6 dB | 1.69 | 1.69 | 0.28, 0.28 | **no, no** | — |
| 1 stop | good | +12 dB | 0.28 | 0.28 | 0.00, 0.00 | yes, yes | — |
| 1 stop | moderate | +6 dB | 2.82 | 1.98 | 3.67, 1.41 | yes, yes | — |
| 1 stop | moderate | +12 dB | 3.11 | 1.41 | 2.82, 1.41 | yes, yes | — |
| 2 stop | good | +6 dB | 0.00 | 0.00 | 0.28, 0.28 | yes, yes | 1.69, 1.69 |
| 2 stop | good | +12 dB | 0.00 | 0.00 | 0.00, 0.00 | yes, yes | 0.28, 1.13 |
| 2 stop | moderate | +6 dB | 4.52 | 0.85 | 3.67, 1.41 | yes, yes | 5.93, 0.85 |
| 2 stop | moderate | +12 dB | 3.67 | 0.28 | 2.82, 1.41 | yes, yes | 5.37, 2.82 |
| hand | good | +6 dB | 1.98 | 1.98 | 0.28, 0.28 | no, no | 1.69, 1.69 |
| hand | good | +12 dB | 0.85 | 0.85 | 0.00, 0.00 | yes, yes | 0.85, 0.56 |
| hand | moderate | +6 dB | 11.58 | 6.50 | 3.67, 1.41 | no, no | 10.73, 5.08 |
| hand | moderate | +12 dB | 10.73 | 2.82 | 2.82, 1.41 | no, no | 9.32, 0.56 |

**Two stop bits** now meet the 1 pp target in every cell, alone and merged.
The stop length is learnt per station: the spacing between consecutive
characters' own start bits that sits within ⅛ bit of 7, 7.5 or 8 bits, seen
twice running, becomes the period, and a new over (no character for 1 s)
starts again at 1.5. Resetting it on every squelch closure as well, which a
fade also makes, was measured and not kept: two-stop moderate +12 dB went
from 13 to 17 errors (standard), one-stop good +6 dB from 6 to 8.

**One stop bit** meets it in 6 of 8 comparisons; good +6 dB misses by
0.41 pp (6 errors against own 1): two fade events each misframe a short run
(`KE5CW VE3EJ` → `KE5CL3EJ`, and one callsign later). Without learning the
stop length at all, one-stop text was useless through fades (93–105 errors
a cell). A lattice that tried 7, 7.5 and 8 bits on every character was
measured too: it cost own sending 2 errors at no fading 0 dB and 6 on the
moderate path, and was not kept.

**Hand-typed** text stays outside the target (ruling R7), and its merged
moderate cells are over their round-2 floors (23 against 18, 10 against 2),
expected failures in `overFloor`: every hand-typed character is out of step,
so every one takes round 3's out-of-step tone checks.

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
  idles, with one, or with only its CR LF. The held level (0.5 s time
  constant) is covered by four idles; with one, or none, it lost the
  weak station's first letter on 17 of 48 copies until round 3: a
  character framed on its start bit at confidence 0.3 or better, whose
  tones pass against the window's own level (and that level is above the
  noise floor), now prints and releases the hold. **Not met**, kept as
  expected failures (`weakGaps`): one 4-idle copy (setting 1, 30 dB, 1 s,
  seed 79) prints a stray `V` between the overs — new in round 3, with the
  release; one CR-LF-only case (20 dB, 0.3 s, seed 79) misframes its first
  characters (`HPQAW`) on the standard setting and merged. Started cold
  (no idles, no line break) the target — at most the first character
  wrong — is **not met** on 23 of 48 copies: the first two codes (`W`,
  FIGS) are lost or misread (`QAW`, `PQAW`), because the squelch and the
  held level take about two characters to acquire, which a sender's CR LF
  normally absorbs. Limit, measured in round 2: 40 dB stronger and 0.3 s
  after, the first character is lost on every setting.
- **A tone left on after an over** (round 3). A carrier on the mark or the
  space tone, or CW keyed on either at 20 or 30 wpm, for 30 s, starting
  inside the over's last character or 200 ms after it: nothing prints after
  the over, for every setting and the merge (asserted), and the squelch is
  shut within the bound — the one-tone hold (1 s) plus the setting's
  envelope window plus 0.25 s; measured 1.45–1.84 s after the tone began.
  The hold is bounded to 1 s rather than to the longest legal steady mark:
  a hand-typed pause on the bench is at most 0.3 s and the flutter
  window is 0.22 s, so a second covers it with margin. A tone that starts
  inside the last character makes that character two signals at once; it
  may print as another letter in its own place (the sender's closing
  space as `M`), which the test allows — nothing is added after it. Two
  checks on a character's own tones do it: its start bit's mark is at most
  twice its space and its stop bit's space at most twice its mark (a
  carrier's "start bit" is all mark); and a character framed out of step,
  or in step after one that printed nothing, also needs its start bit's
  space and stop bit's mark 5 % of the signal's level above the noise
  floor (CW's key-up gaps are silence). Asking the second of every
  character cost 13–24 characters a cell on the moderate and poor paths;
  asking it at half the character level cost the poor path 26–30.
- **A new station after one that ended in figures** (round 3). Station one
  ends `599 05` CR LF; 300 ms later station two sends CR LF and its
  callsign with no letters shift: the callsign prints in letters (clean
  and +6 dB, every setting and the merge). A carriage return or line feed
  now unshifts the receiver as a space does, and the sender re-sends FIGS
  after a line break so a line that starts with figures still decodes;
  the old hold on the shift through a closure under 1 s is gone (the
  bounded one-tone hold covers a typist's pause, and `W1AW` stays `W1AW`).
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

## The settings and the merge

| setting | envelope window (ahead / behind) | squelch close |
| --- | --- | --- |
| standard | 12 / 24 bits | 0.38 |
| flutter | 4 / 6 bits | 0.36 |
| selective | 6 / 10 bits | 0.36 |

All three: matched filter, optimal ATC with clipping, squelch open at 0.50
(with both tones present), held open through one steady tone. A character
prints only if the tones were there through it: the louder channel's mean
over the character is at least 0.3 of the way from the noise floor to the
signal's level (the envelope, or the level it had in the last half second
or so if higher), and over its start bit at least 0.15. A character that
is not in step with the one before it must also have confidence at least
0.1 and read as space a quarter bit either side of its start bit's centre.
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
CPU time: 3.52 s for 184.5 s of audio — **0.019 s of CPU per second of
audio** (`RTTYMultiReceiverTests.testThreeSettingsRunWellUnderRealTime`,
which fails above 0.25). Ten minutes of continuous clean traffic: 11 bursts,
their texts together exactly the text sent, every cut at a space, and
0.0197 s of CPU per audio second in the first minute against 0.0006 in the
last (`testTenMinutesOfContinuousTrafficIsCutAtSpacesAndStaysBounded`, which
fails if the last minute costs more than 1.5 × the first). The same ten
minutes at +6 dB: the cut bursts' error rate equals one uncut burst's
(0.00000 both; `testCuttingBurstsCostsNoCopyInNoise`).
