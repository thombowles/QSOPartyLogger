# ITU-R F.520-2 — HF ionospheric channel simulator parameters (banked)

Fetched and read on the page 2026-12-09 (PDF, text extracted with
`pdftotext -layout`). Summarised in our own words; quotations are kept short.
This file is the authority for the fading channel in the RTTY bench,
`RTTYBench.fade` in `Tests/Core/RTTY/RTTYBench.swift`.

## Sources

| Document | URL | Fetched |
| --- | --- | --- |
| Rec. ITU-R F.520-2 (1992), "Use of high frequency ionospheric channel simulators" | https://www.itu.int/dms_pubrec/itu-r/rec/f/R-REC-F.520-2-199203-W!!PDF-E.pdf | 2026-12-09 |
| Rec. ITU-R F.1487-0 (2000), "Testing of HF modems with bandwidths of up to about 12 kHz using ionospheric channel simulators" | https://www.itu.int/dms_pubrec/itu-r/rec/f/R-REC-F.1487-0-200005-I!!PDF-E.pdf | 2026-12-09 |

## F.520-2, Annex 1 §2.2 — two independently fading paths

"Gaussian noise, multipath and fading": bit error probability against Eb/N0
for two independently fading paths with equal mean attenuation, equal
frequency spreads and no frequency shift. Suggested values for general
testing, as printed:

| Condition | Clause | Differential time delay | Frequency spread |
| --- | --- | --- | --- |
| Good | 2.2.1 | 0.5 ms | 0.1 Hz |
| Moderate | 2.2.2 | 1 ms | 0.5 Hz |
| Poor | 2.2.3 | 2 ms | 1 Hz |
| Flutter fading ("if required") | 2.2.4 | 0.5 ms | 10 Hz |

Also on the page, not used by the bench: §2.1 flat fading (one path,
spreads 0.2 Hz and 1 Hz); §2.3 Doppler offsets 0–10 Hz; Annex 2 comparative
sweeps; Annex 3's simulator ranges (noise SNR quoted in 2.7 kHz there). The
Recommendation's values are stated as provisional.

**Used:** `RTTYBench.Path.good`, `.moderate`, `.poor` take the three rows
above exactly. "Poor" is on the page, so it is benched. The flutter row is
not benched (the brief's paths are good, moderate and poor).

## F.1487-0 §2 — what "frequency spread" means (Watterson model)

F.520-2 gives the spreads but does not define them. F.1487-0 describes the
same stationary Gaussian scatter ("commonly known as Watterson") model: an
ideal delay line with one tap per path; each tap's signal is multiplied by a
complex tap-gain function, a sample function of a zero-mean complex Gaussian
process with independent real and imaginary parts of equal r.m.s. (Rayleigh
fading); each tap-gain has a Gaussian power spectrum in frequency (its
equation 2), and "the frequency spread on each component is usually
determined by 2σ".

**Used:** frequency spread = 2σ of each tap-gain's Gaussian Doppler spectrum,
so σ = 0.05, 0.25 and 0.5 Hz for good, moderate and poor. No frequency
shift. Equal mean power on the two taps, summing to the input's power. The
model is applied to the analytic (complex) form of the audio and the real
part taken, so each tap scales and rotates the whole audio band at once — the
baseband simulator F.1487 describes, run at audio.

## How the bench builds it (builder's, not from the page)

- Each tap-gain: seeded complex white Gaussian noise at 50 Hz, filtered by a
  Gaussian FIR whose power response is exp(−f²/2σ²), normalised to unit mean
  power, linearly interpolated to the audio rate. Two taps, two seeds.
- Second tap delayed by the differential delay (a phase ramp in the frequency
  domain, so the delay need not be whole samples).
- Noise is added afterwards at the stated SNR against the *unfaded* signal's
  power, so a cell's SNR is the mean SNR, not what one realisation's fades
  happened to leave.
