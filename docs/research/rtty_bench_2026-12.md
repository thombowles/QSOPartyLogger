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
| −8 dB | 3732 | 3.83 % | 1.86 % | 5.36 % |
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
(relative), and a cell at zero must stay at zero.

| channel | SNR | standard | flutter | selective | **merged** | errors (std, merged) |
| --- | --- | --- | --- | --- | --- | --- |
| none | −6 dB | 3.67 | 2.26 | 1.69 | **3.67** | 13, 13 |
| none | 0 dB | 2.82 | 0.00 | 0.00 | **2.82** | 10, 10 |
| none | +6 dB | 0.00 | 0.00 | 0.56 | **0.00** | 0, 0 |
| none | +12 dB | 0.00 | 0.00 | 0.00 | **0.00** | 0, 0 |
| none | +18 dB | 0.00 | 0.00 | 0.56 | **0.00** | 0, 0 |
| good | −6 dB | 41.24 | 42.94 | 38.14 | **35.88** | 146, 127 |
| good | 0 dB | 7.34 | 6.50 | 7.06 | **7.34** | 26, 26 |
| good | +6 dB | 0.00 | 0.56 | 0.56 | **0.00** | 0, 0 |
| good | +12 dB | 0.56 | 0.00 | 0.85 | **0.56** | 2, 2 |
| good | +18 dB | 0.00 | 0.56 | 0.56 | **0.00** | 0, 0 |
| moderate | −6 dB | 36.44 | 36.16 | 35.88 | **34.75** | 129, 123 |
| moderate | 0 dB | 12.43 | 9.04 | 9.32 | **8.19** | 44, 29 |
| moderate | +6 dB | 4.24 | 3.95 | 1.69 | **3.95** | 15, 14 |
| moderate | +12 dB | 3.95 | 2.26 | 1.41 | **0.85** | 14, 3 |
| moderate | +18 dB | 3.95 | 1.69 | 0.85 | **0.56** | 14, 2 |
| poor | −6 dB | 36.44 | 34.18 | 31.07 | **32.20** | 129, 114 |
| poor | 0 dB | 16.67 | 11.86 | 11.30 | **11.30** | 59, 40 |
| poor | +6 dB | 11.02 | 5.65 | 5.08 | **5.37** | 39, 19 |
| poor | +12 dB | 9.60 | 5.93 | 3.39 | **5.93** | 34, 21 |
| poor | +18 dB | 10.45 | 5.08 | 3.11 | **3.67** | 37, 13 |

The merge is never worse than the standard setting alone (the bound is +0.5
percentage points) and, on the moderate and poor paths, roughly halves its
errors from 0 dB up.

### Reading it

- **Noise alone, in overs.** −6 dB and 0 dB show 13 and 10 errors where the
  single long transmission shows almost none: at the start and end of an
  over in deep noise the squelch opens late or shuts early and a word is
  clipped. From +6 dB it is clean.
- **Good path** is noise with slow fades: clean from +6 dB.
- **Moderate and poor paths** leave the standard setting with an error floor
  (about 4 % and 10 %) that more signal does not remove: its 36-bit envelope
  window cannot follow fades of a second or less. The shorter windows of the
  flutter and selective settings follow them; the merge picks them up per
  over. Merged, moderate is under 1 % from +12 dB and poor about 4–6 %.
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
floor to the envelope, over its start bit at least 0.15).

Bursts: a burst runs from the first character any setting prints until every
squelch has been shut for 1 s. Its text is the setting whose characters'
confidences sum highest, but another setting replaces the standard only when
it leads by 5 % plus half a character — chosen on this bench (no margin let
the short-window settings' occasional extra character into clean overs; 10 %
kept too many faded overs on the standard).

## Cost

Three receivers on 24 kHz audio, Debug (unoptimised) build, one core, thread
CPU time: 3.73 s for 184.5 s of audio — **0.020 s of CPU per second of
audio** (0.020–0.022 over four runs;
`RTTYMultiReceiverTests.testThreeSettingsRunWellUnderRealTime`, which fails
above 0.25).
