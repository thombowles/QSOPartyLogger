# W7AY — RTTY demodulators, filters and ATC (banked)

Fetched and read on the page 2026-12-09. Author: Kok Chen, W7AY. The pages are
summarised here in our own words; quotations are kept short. This file is the
authority for the receiver in `Sources/Core/RTTY/RTTYReceiver.swift`. No code
from any other decoder (fldigi, MMTTY, cocoaModem, …) was read or used.

## Sources

| Page | URL | Fetched |
| --- | --- | --- |
| RTTY Demodulators (index) | http://www.w7ay.net/site/Technical/RTTY%20Demodulators/index.html | 2026-12-09 |
| Limiterless Demodulator | http://www.w7ay.net/site/Technical/RTTY%20Demodulators/Contents/am.html | 2026-12-09 |
| RTTY Filters | http://www.w7ay.net/site/Technical/RTTY%20Demodulators/Contents/filters.html | 2026-12-09 |
| Automatic Threshold Correction (ATC) | http://www.w7ay.net/site/Technical/ATC/index.html | 2026-12-09 |

## Limiterless ("AM") demodulation — am.html

- Each tone is treated as its own channel (Weitbrecht: frequency diversity);
  no limiter, so amplitude information survives. The page calls this what is
  "today call[ed] the 'AM' method".
- Each channel is AM-detected; a slower envelope detector follows the fading
  level of that channel. Later designs work on the composite (mark minus
  space) signal, with the ATC correcting the mark/space imbalance before the
  slicer.
- Some software modems convert directly to I and Q at baseband (mentioned, not
  detailed).
- Reported: in Allnatt et al.'s AWGN tests the limiterless receiver was about
  4 dB better than the limiter receiver; larger gains on two-path fading
  (no figure given).

**Used:** a mark and a space channel, each mixed to complex baseband and
envelope-detected (|z|), no limiter, decision on the composite.

## Filters — filters.html

- For white Gaussian noise the optimum is the matched filter; for a 45.45 baud
  bit its impulse response is a rectangle "22 milliseconds long". Its
  frequency response is wide (falls only as 1/f).
- Poor's conditions for an ISI-free data filter: equal amplitude at the
  mid-bit sampling points whatever the pattern, and zero crossings halfway
  between sampling points.
- The raised-cosine (Nyquist) family meets them; the narrowest has a 22.7 Hz
  cutoff; roll-off β runs 0…1. β = 1 extends to 45.45 Hz either side of the
  tone and rings least (the variant Poor seems to have favoured).
- With flat noise and no nearby interference, the matched filter gives the
  best SNR; narrower filters only help against non-flat noise or nearby
  signals, and must still meet Poor's conditions. Receiver IF filtering should
  be no narrower than needed to keep interference from clipping the sound card.

**Used:** the default channel filter is the 22 ms rectangle (implemented as a
running sum at baseband). A raised-cosine alternative (impulse response
sinc(t/T)·cos(πβt/T)/(1 − (2βt/T)²), T = 1/45.45 s, β a setting, default 1)
is available as a setting. Not used: W7AY's "Extended Nyquist" page (the
correction of a raised cosine for rectangular, not impulse, bits) was not
banked, so the raised-cosine path is applied as-is and is not the benchmarked
default.

## Automatic Threshold Correction — ATC/index.html

Appendix B ("Pseudo Code") of the page, read on the page:

- m, s: detected mark and space amplitude; me, se: detected (mark + noise) and
  (space + noise) envelopes; mf, sf: mark and space channel noise floors;
  nf = (mf + sf)·0.5.
- No ATC: `v = m - s`
- Linear ATC: `v = m - s - 0.5*( me - se )`
- Clipped ATC: clip m to [nf, me] and s to [nf, se], then
  `v = ( m-nf ) - ( s-nf ) - 0.5*( ( me-nf ) - ( se-nf ) )`
- Optimal ATC (section 6): the same clipping, then
  `v = ( m-nf )*( me-nf ) - ( s-nf )*( se-nf ) - 0.5*( ( me-nf )**2 - (se-nf)**2 )`
- Slicer: `v > 0` is a 1 (mark), otherwise 0 (space).

Envelope and noise floor (section 3–4, in our words):

- The simplest envelope detector is fast-charge, slow-discharge, slow enough
  not to follow single bits. In software the signal path can be delayed
  against the envelope path so the envelope "looks ahead"; "With a lag of just
  a dozen bits" the envelope estimates are much better than a
  fast-charge-slow-discharge circuit.
- The noise floor is measured per channel (nENV stages) and subtracted; with
  equal noise bandwidths the two floors may be averaged into a common floor.
- Section 5: a plain ATC keeps the faded channel's noise, costing up to 3 dB
  against a mark-only (or space-only) demodulator; section 6's optimal form
  weights each channel by its own envelope to remove that loss.

Reported results (section 7–8, AWGN, 10 dB mark/space imbalance, 2 % character
error rate, asynchronous 1 start / 5 data / 1 stop):

- Linear ATC over no ATC: about 5.7 dB.
- Clipper: about 0.5 dB more; SNR-optimised ATC: about 0.5 dB more again,
  about 1 dB over linear ATC in all.
- At −6 dB SNR the optimised ATC makes about three times fewer errors than
  linear ATC.

**Used:** the optimal form (with its clipping) as the standard setting; the
linear form and no-ATC ("fixed threshold") kept as settings for comparison.
The envelope path looks ahead 12 bits (the page's "dozen"). How the envelope
and floor are estimated inside that window is the builder's choice (the page
gives no formula): see the receiver's header comment.
