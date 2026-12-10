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

## Transmit: silence on the air (bench, 2026-12-10) — cause found

**Cause, on the operator's bench:** another program on the radio had its own
DAX transmit stream selected. With AetherSDR (the GUI client in use) set to
*Selected* on its DAX Audio applet's **TX stream** toggle, the radio keyed for
this app and put out 0 W; with the toggle at *Not selected*, the same sends put
out power. The app cannot detect this condition. Details under
[The cause](#the-cause-another-programs-dax-transmit-stream) below; the first
bench trial and the hypothesis it raised are kept as they were found.

### Bench evidence (first trial)

The operator's Flex, build 4458c0f, 2026-12-10. The driver's own transmit
transcript, verbatim (three more plays the same):

```
08:24:54.611  ← transmit dax=1
08:29:04.759  play requested: 4.62 s of audio at 24000 Hz
08:29:04.759  → C258|dax audio set 1 tx=1
08:29:04.759  → C259|stream create type=dax_tx
08:29:04.826  ← stream 0x84000002 type=dax_tx client_handle=0x86FD68B tx=1  (ours)
08:29:04.826  → C260|stream set 0x84000002 tx=1
08:29:04.843  stream 0x84000002 confirmed tx=1; 908 packets to send (peak 0.25), transmit source dax was on
08:29:04.843  → C261|xmit 1
08:29:04.844  ← R259|00000000|84000002
08:29:04.844  first packet sent
08:29:09.686  all 908 packets handed to the kernel from 192.168.20.99:64527, no send errors
08:29:09.687  → C263|xmit 0
```

The radio reported `transmit dax=1` once, at connect. The slice's mode changed
twice after that (08:25:41, 08:27:14) with no further `transmit` report noted,
so every play believed DAX was the transmit source and sent no
`transmit set dax=1`. The operator: "no audio seems to be making it to the
radio on rtty transmit". The transcript did not record the radio's reply to
`xmit 1`.

### Community sources (fetched 2026-12-10 by the controller; quoted exactly)

- Tim - W4TME (**FlexRadio Employee / Administrator**), October 2015,
  <https://community.flexradio.com/discussion/6806322/no-apparent-output-on-rttty>:
  "Is the DAX button in the phone control panel clicked?" — "You have to set
  DAX as the audio input to the radio." — "And is your transmit filter wide
  enough for the transmitted tones?"
- Andrew O'Brien (**member**; the thread's own answer), September 2022,
  <https://community.flexradio.com/discussion/8027122/getting-mmtty-to-tx-in-rtty-mode-in-smartsdr>:
  "the fact that DAX turns off when I got to RTTY mode." (sic)
- KD0RC (**member**, moderator), same thread: "In SmartSDR, make sure that you
  have DAX on."

### Hypothesis — not supported by the operator's next report

The hypothesis was that the radio turns DAX off when the slice goes to RTTY
mode without a `transmit` status line this driver noted, so the cached "on"
was stale. **The operator's next report is evidence against it:** "Dax is lit
and dax channel is one. still when I test the rtty message I get 0w out of
the radio." Stale DAX was therefore **not** the cause, and selecting it on
every play was **not** the fix. The cause was found on the next trial (below).

### The cause: another program's DAX transmit stream

Bench, the operator's Flex with AetherSDR as the GUI client, 2026-12-10,
builds 4458c0f and ae9fb8f (the `voice` log of ae9fb8f):

- With AetherSDR's DAX Audio applet **"TX stream" toggle at "Selected"**, every
  message from this app keyed the radio — interlock `TRANSMITTING`, `xmit 1`
  accepted with reply 0, this app's `dax_tx` stream reported `tx=1`, every
  packet sent — and the radio put out **0 W**, in its RTTY mode and in `DIGL`
  alike. The operator set the toggle to "Not selected" and the same sends put
  out power. Asked whether he changed anything between the silent and the
  working sends: "Yes, tx stream toggle."
- The radio never told this client about another client's `dax_tx` stream,
  and kept reporting `tx=1` on this app's stream throughout — so the app cannot
  see the condition and cannot take the stream back. (The very first silent
  send had claimed this app's stream 17 ms before keying.)
- The radio's `transmit` status showed `dax` returning to 1 about 80 ms after
  this app put it back to 0 at the end of a message, and `rfpower` changing at
  key-down (100 → 52, 88 → 55). This app sent neither: it sends no power
  command. The operator sees about 50 W. Who sets them is not known.
- In the radio's RTTY mode the driver's slice line read "RTTY mark 2125 Hz,
  shift 170 Hz", and slice status carried `filter_lo=-285 filter_hi=115`. That
  line prints the slice's stored mark and shift, which only the parser's
  `rtty_mark=` and `rtty_shift=` cases set, and prints "not reported" when
  none came — so the radio **did report its mark and shift under the keys
  `rtty_mark` and `rtty_shift`** (open question 2, answered by the bench).
- The GUI drew the space marker about 170 Hz below the mark marker on the
  dial frequency — consistent with the lower-sideband sense the driver
  assumes. A real signal has still not been decoded; open question 1 stays
  open, with this noted.
- Receive: the `dax_rx` stream on the slice's own channel delivered about 187
  packets a second (24 kHz), none dropped — the first on-air confirmation that
  receive audio arrives, and in the float class the parser reads.

**The GUI program's own documentation — not FlexRadio's.** AetherSDR,
<https://github.com/aethersdr/AetherSDR>, `docs/user/docs/dax-virtual-audio.md`,
read 2026-12-10 **through a summarising fetch tool: the wording below is as
that tool returned it, and is to be re-read before it is relied on.** About
another program supplying DAX transmit audio: "leave AetherSDR's toggle at
'Not selected'. Selecting it takes DAX TX away… and the radio then transmits
no power." Its issue 7407 reports the same symptom. The claim in this app's
README rests on the bench above; the documentation agrees with it.

### What the app does now, and what the next trial logs

- Every play sends `transmit set dax=1` before `xmit 1`, whatever the radio
  last reported — idempotent, and it rules stale DAX out of the next trial.
  After the play `transmit set dax=0` goes out only when the radio last
  reported DAX off, or never reported it; if the radio had turned DAX off
  without saying so, it is left on after the message.
- Every transcript line also goes to the unified log, category `voice`, notice
  level, public. The lines carry commands, stream ids, slice facts and local
  addresses — no credential or secret.
- Noted verbatim, once per change: every `transmit`, `interlock` and `profile`
  status line. A slice line carrying `mode`, `filter_lo`, `filter_hi`, `dax` or
  any key containing `rtty` is noted as those keys only, and only when one of
  their values changed (a frequency change beside them is not noted). No
  subscription was added.
- The radio's reply to the play's own `xmit 1` and `xmit 0`, with its meaning.
  A non-zero reply to `xmit 1` fails the play: the clip stops, DAX is put back
  where the play turned it on, and the failure carries the radio's reason. A
  reply to an earlier play's key commands, arriving late, is noted as "an
  earlier play" and acts on nothing.
- One line per play states the transmit slice: index, `tx`, mode reported (and
  commanded, if a command is unanswered), frequency, DAX channel, and in RTTY
  mode its `rtty_mark` / `rtty_shift`. The tones are not in it: the driver is
  not told them.

Read a trial with
`/usr/bin/log show --last 30m --predicate 'subsystem == "org.b5n.QSOPartyLogger" && category == "voice"'`.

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
   change** (`FlexRadioDriver.relation(for:)` and `tones(for:)`). Bench
   2026-12-10: the GUI drew the space marker about 170 Hz below the mark
   marker — consistent with this sense, not a decode.
2. **Status key names — answered by the bench, 2026-12-10.** No page read
   names them; the radio reported its mark and shift in slice status under
   `rtty_mark` and `rtty_shift` (the set table's names), as the driver's
   slice line showed (see [The cause](#the-cause-another-programs-dax-transmit-stream)).
   Without them the app assumes the stated defaults, 2125 and 170.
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
