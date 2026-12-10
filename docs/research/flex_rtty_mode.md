# FlexRadio: the radio's own RTTY mode

Fetched 2026-12-10. Read on the pages below by the controller of the
2026-12-09 RTTY effort and passed on verbatim; nothing here was fetched
again or added from memory. Quotations are exact.

## FlexRadio's own words

### FlexRadio wiki — TCPIP-slice

<https://github.com/flexradio/smartsdr-api-docs/wiki/TCPIP-slice>
(FlexRadio Systems, SmartSDR API docs; fetched 2026-12-10)

The `slice set` parameter table:

> | rtty_mark | 0-4000 | RTTY mark frequency, Hz |

> | rtty_shift | 0-2000 | RTTY shift, Hz |

Command form on the same page:

> C[D]<seq_number>|slice set <slice_rx> <parameter=value> [<parameter=value>...]

The page lists these only as **set** parameters. **It lists no RTTY status
keys.**

### FlexRadio wiki — SmartSDR-Supported-Modes

(FlexRadio Systems; already banked, with its URL and fetch date, in
[`flex_smartsdr_supported_modes.txt`](flex_smartsdr_supported_modes.txt);
re-read 2026-12-10)

> | rtty | Special DIGU mode for ASFK RTTY |

### Mike-VA3MW (FlexRadio Employee / Administrator), February 2019

<https://community.flexradio.com/discussion/7850516/rtty-low-tones>
(fetched 2026-12-10)

> The RTTY Mark is an IF shift of the Slice Receiver indicated frequency which allows knob tuning and spot frequency reporting to third-party programs that expect the reported frequency to be the RTTY Mark frequency.

> These values default to 2125 and 170 Hz respectively for operating at 45.5 baud, the standard for HF RTTY.

> The Slice Receiver filter is also IF shifted and the default filter presets are centered between the RTTY Mark … and Space frequencies.

(The ellipsis is the controller's, as passed on.)

### Mike-VA3MW (FlexRadio staff), September 2021

<https://community.flexradio.com/discussion/8025265/rtty-shift-dxlog>
(fetched 2026-12-10)

> If the Mic was live, then it sounds like you were not using TX DAX as that is the audio path into the radio.

> You should not need VOX in RTTY mode.

### Tim - W4TME (FlexRadio Employee / Administrator), October 2015

<https://community.flexradio.com/discussion/6794983/fldigi-freq-reads-backwards>
(fetched 2026-12-10)

> If this issue is troublesome, use DIGL mode in SSDR rather than RTTY and use the radio like a legacy radio.

## Not FlexRadio — community members, context only

Same threads, fetched 2026-12-10. **Not authority** (Article 1); recorded
because they bear on the open question below.

- k3Tim, October 2015 (fldigi-freq-reads-backwards): "RTTY is using LSB"
- DH2ID, October 2015 (same thread): "For RTTY I have to set HRD DM780 to
  \"Reverse\" for SmartSDR RTTY mode, to \"Normal\" for PowerSDR DIGU mode."
- Craig_KØCF, February 2019 (rtty-low-tones), describing MMTTY with the Flex
  RTTY mode: "set Mark to 2125 Hz and the shift to 170 Hz."

## What this app takes from it

Adopted 2026-12-10 on the operator's instruction ("Make it tune the radio to
RTTY mode"): typing `RTTY` selects the radio's own RTTY mode (`slice set <n>
mode=RTTY`).

- In the radio's RTTY mode the slice's indicated frequency **is the mark**
  (VA3MW 2019). The app shows, logs, spots and tunes to the slice's frequency
  with no arithmetic (`RTTYDialRelation.markIsDial`).
- The radio has a mark setting `rtty_mark` (0-4000 Hz) and a shift
  `rtty_shift` (0-2000 Hz) (TCPIP-slice, which gives the ranges only); they
  default to 2125 and 170 Hz (VA3MW 2019 alone). The app reads them from
  slice status if they come (open question 2).
- Transmit audio comes in over DAX (VA3MW 2021) — the path the app already
  uses. Nothing about keying, the DAX claim, the receive stream or channels
  changed.
- `DIGL` keeps working when picked by hand, with the mark 2125 Hz below the
  dial; FlexRadio staff name it as the alternative (W4TME 2015).
- The app **never writes** `rtty_mark` or `rtty_shift`: they are the
  operator's settings.

## verified: partial — open questions

1. **Where the mark sits in the audio, and the tone sense.** That the mark
   is at `rtty_mark` Hz in the DAX audio (2125 Hz by default, so the tones
   the app already makes, mark 2125 Hz and space 2295 Hz, fit) is **this
   app's inference** from "IF shift" and the parameter's name, not a
   FlexRadio statement. The tone sense: no FlexRadio statement read gives
   it. The wiki says "Special DIGU"; a user says LSB, and another needs a
   decoder's default (lower-sideband) tones. The app takes the
   **lower-sideband sense**: mark the lower audio tone, space = mark +
   shift, a signal higher in the audio lower on the band
   (`markIsDial(audio: .lower)`; Align moves the mark down by a positive
   offset). Both are **confirmed only when a tuned signal decodes**, by the
   operator on a live signal — **if copy is inverted, this is the line to
   change** (`FlexRadioDriver.relation(for:)` and `tones(for:)`).
2. **Status key names.** The names under which the radio reports its mark
   and shift are on no page read. The app parses `rtty_mark=` and
   `rtty_shift=` in slice status (the set table's names) if the radio sends
   them, and otherwise assumes the stated defaults, 2125 and 170.
3. **Mode token case.** Whether the radio wants `RTTY` or `rtty`: the app
   sends upper case, as it does for every other mode, and reads either.

The receive pipeline takes its tones when the RTTY pane opens and does not
follow a change while it shows, so the app states no RTTY relation (the pane
does not show, nothing is sent) while the radio reports a mark other than
2125 Hz or a shift other than 170 Hz. The F-keys and **Send a test** are told,
and the `rtty` log says, "The radio's RTTY Mark is <m> Hz and Shift <s> Hz;
this app's modem needs Mark 2125 and Shift 170 — set them on the radio."

No RTTY relation is stated while a `slice set <n> mode=…` is unanswered; a
zero reply, or the radio's status line carrying a mode, states it. A refused
command (any mode, not only `RTTY`) puts back the last mode the radio is known
to be in — however many commands are out — and logs the refusal (category
`rtty`); a refused `RTTY` mode tells the operator "The radio refused its RTTY
mode (0x…). Select RTTY or DIGL on the radio." A status line for the slice
carrying the commanded mode settles every command not yet answered; one
carrying another mode while a command is out is kept as the mode the radio is
known to be in, and the command's reply still decides (it may be the radio
before it took the command). The wiki read says nothing
about whether replies come in the order sent; the app matches them by
sequence number and does not depend on it.
