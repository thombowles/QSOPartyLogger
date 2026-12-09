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
| −8 dB | 3732 | 3.81 % | 1.86 % | 5.36 % |
| −7 dB | 3732 | 1.23 % | 0.48 % | 1.86 % |
| −6 dB | 3732 | 0.268 % | 0.088 % | 0.482 % |
| −3 dB | 933 | 0 | 2.3e−7 | 6.9e−6 |
| 0 to +6 dB | 933 each | 0 | ~0 | ~0 |

Within 1 dB of theory at every row, and at −8 and −7 dB, where both the
measurement and the theory are well above zero, by a real margin (about
0.6–0.8 dB from the curve).

## Fading — per setting and merged

Character error rate, %. Errors in brackets (standard, merged) are what the
regression floors pin: a later change may not exceed them by more than 20 %
(relative) or by two characters, whichever is more — the two so a cell of a
few characters is not failed by one stray one.

| channel | SNR | standard | flutter | selective | **merged** | errors (std, merged) |
| --- | --- | --- | --- | --- | --- | --- |
| none | −6 dB | 2.26 | 1.98 | 1.69 | **2.26** | 8, 8 |
| none | 0 dB | 0.56 | 0.00 | 0.00 | **0.56** | 2, 2 |
| none | +6 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 |
| none | +12 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 |
| none | +18 dB | 0.00 | 0.00 | 0.56 | **0.00** | 0, 0 |
| good | −6 dB | 41.24 | 42.37 | 38.98 | **35.59** | 146, 126 |
| good | 0 dB | 6.78 | 6.50 | 7.06 | **6.78** | 24, 24 |
| good | +6 dB | 0.00 | 0.56 | 0.56 | **0.00** | 0, 0 |
| good | +12 dB | 0.56 | 0.00 | 0.85 | **0.56** | 2, 2 |
| good | +18 dB | 0.00 | 0.56 | 0.00 | **0.00** | 0, 0 |
| moderate | −6 dB | 35.59 | 36.16 | 36.16 | **34.75** | 126, 123 |
| moderate | 0 dB | 11.86 | 9.04 | 9.32 | **8.19** | 42, 29 |
| moderate | +6 dB | 3.67 | 3.95 | 1.69 | **3.95** | 13, 14 |
| moderate | +12 dB | 2.82 | 2.26 | 1.41 | **0.85** | 10, 3 |
| moderate | +18 dB | 3.95 | 1.69 | 0.85 | **0.56** | 14, 2 |
| poor | −6 dB | 36.72 | 33.62 | 29.66 | **29.66** | 130, 105 |
| poor | 0 dB | 16.95 | 11.58 | 10.45 | **11.02** | 60, 39 |
| poor | +6 dB | 11.02 | 5.08 | 4.52 | **4.80** | 39, 17 |
| poor | +12 dB | 9.60 | 5.93 | 2.82 | **5.93** | 34, 21 |
| poor | +18 dB | 10.45 | 5.08 | 2.54 | **3.67** | 37, 13 |

The merge is never worse than the standard setting alone by more than the
+0.5 percentage-point bound (moderate +6 dB: one character, 0.28 pp) and,
on the moderate and poor paths, roughly halves its errors from 0 dB up.

### Reading it

- **Noise alone, in overs.** No character of an over is lost at 0 dB or
  above. What errors there are, are a stray character at an over's edge,
  dumped per over (standard setting): at 0 dB one over ends
  `VE3EJ VE3EJ M` (2 errors: the letter and its space); at −6 dB four
  overs carry one stray letter after their last word (`M`, `V`, `M`) or
  before their first line (`X`). No words fuse — each over starts on its
  own line, and the bench counts a line break as a space. Before this
  round the same cell at 0 dB had five overs ending in a stray letter (10
  errors): the letter was noise framed about 0.3 s after the over ended,
  when the envelope window — mostly noise by then — made noise look like
  signal to the level test, and the squelch was still open. The receiver
  now tests a character against the signal's level as it was lately
  (held, decaying with a 0.5 s time constant), and prints a character
  that is not in step with the one before it only if its weakest bit is
  clear of the slicing level (confidence ≥ 0.1; the stray letters
  measured 0.01–0.03).
- **An over's first characters.** A short over after seconds of noise is
  copied exactly with the sender's four idles ahead of it and with one
  (every setting, 0/+3/+6 dB, four seeds). With none, the first
  character — the carriage return — has only noise before its start bit
  and may print as one wrong letter (measured `H`); the over itself stays
  exact for the standard setting and the merge. The flutter setting alone
  once framed a whole idle-less over out of step at 0 dB.
- **Good path** is noise with slow fades: clean from +6 dB.
- **Moderate and poor paths** leave the standard setting with an error floor
  (about 3–4 % and 10 %) that more signal does not remove: its 36-bit
  envelope window cannot follow fades of a second or less. The shorter
  windows of the flutter and selective settings follow them; the merge
  picks them up per over. Merged, moderate is under 1 % from +12 dB and
  poor about 4–6 %.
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

All three: matched filter, optimal ATC with clipping, squelch open at 0.50,
and a character prints only if the tones were there through it (the louder
channel's mean over the character at least 0.3 of the way from the noise
floor to the signal's level — the envelope, or the level it had in the last
half second or so if higher — and over its start bit at least 0.15), and,
when it is not in step with the character before it, its weakest bit has
confidence at least 0.1. Every setting prints nothing on 30 s of white
noise or of passband (300–2700 Hz) noise, two seeds each, and the
multi-receiver's squelch never opens on them.

Bursts: a burst runs from the first character any setting prints until every
squelch has been shut for 1 s, or until any setting has printed 400
characters (about 66 s of continuous traffic), when it is complete and
the next character starts a new one. Its text is the setting whose
characters' confidences sum highest, but another setting replaces the
standard only when it leads by 5 % plus half a character — chosen on this
bench (no margin let the short-window settings' occasional extra character
into clean overs; 10 % kept too many faded overs on the standard). The
running texts and confidence sums are kept as the characters come, so the
work per slice of audio does not grow with the burst.

## Cost

Three receivers on 24 kHz audio, Debug (unoptimised) build, one core, thread
CPU time: 3.48 s for 184.5 s of audio — **0.019 s of CPU per second of
audio** (0.018–0.022 over the runs so far;
`RTTYMultiReceiverTests.testThreeSettingsRunWellUnderRealTime`, which fails
above 0.25). Ten minutes of back-to-back overs at +10 dB, the squelch never
shut for a second: six bursts, none over the 400-character cap, and 0.0196 s
of CPU per audio second in the first minute against 0.0197 in the last
(`testTenMinutesOfContinuousTrafficStaysBounded`, which fails if the last
minute costs more than 1.5 × the first).
