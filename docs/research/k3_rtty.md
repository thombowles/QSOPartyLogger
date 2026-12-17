# K3 / K3S RTTY: this app's modem, AFSK A through a sound card

**verified: partial.** The bytes come from the Programmer's Reference and the
radio settings from the owner's manuals. Nothing here has been tried on a
radio. The open questions are listed below, with the bench steps that would
settle each one.

Written 2026-12-17 for `ElecraftK3Driver`'s `RTTYTonesCapable` conformance.
The operator's radio is a **K3** (not a K3S): CAT over its RS-232 port
through a USB-to-DB9 adapter, audio through the rear LINE IN / LINE OUT jacks
and an external sound card.

## Sources

- **K3S/K3/KX3/KX2 Programmer's Reference, Rev. G5, Feb. 20 2019.** Banked in
  full as [`k3_programmers_reference_g5.txt`](k3_programmers_reference_g5.txt)
  (fetch details in `kx_cw_keying.md` and PROVENANCE; still the current
  revision on Elecraft's page on 2026-12-17). Lines cited are that file's.
- **K3 Owner's Manual, Rev. D10.** Data-mode and line-jack pages banked as
  [`k3_owners_d10_data_excerpts.txt`](k3_owners_d10_data_excerpts.txt),
  fetched 2026-12-17 and sliced by `gen_rtty_manual_excerpts.py`.
- **K3S Owner's Manual, Rev. A1.** The same pages and the USB sound card,
  banked as [`k3s_owners_a1_data_excerpts.txt`](k3s_owners_a1_data_excerpts.txt),
  fetched 2026-12-17 by the same script.

## What the driver does, and the words it rests on

| Behaviour | Bytes | Source |
| --- | --- | --- |
| `RTTY` selects DATA, then AFSK A | `MD6;DT1;` | G5 `MD`: "6 (DATA)"; G5 `DT` (lines 477–483): "1 (AFSK A)", "Use DT only when the transceiver is in DATA mode" — so the mode goes first |
| `DIGI` (a linked program — WSJT-X) selects DATA, then DATA A | `MD6;DT0;` | G5 `DT`: "0 (DATA A)". D10 (excerpt lines 182–184): "DATA A (generic data mode, USB) is used in most cases". Without it FT8 after RTTY would be left in AFSK A. The KX driver's `DIGI` is unchanged (`MD6;`) |
| Every other mode | as before, byte for byte | `ElecraftProtocol.cmdSetMode` |
| The sub-mode is read from `IF` | field `d`, index 34 | G5 `IF` (lines 611–633): "d … K3 Extended RSP format (K31): DATA sub-mode, if applicable (0=DATA A, 1=AFSK A, 2= FSK D, 3=PSK D)". A reply shorter than 35 characters gives no sub-mode |
| `K31;` is asked again on the first `IF`, beside `OM;`, once | `K31;OM;` | G5 `K3` (lines 162–166): "K31, K3 Extended Mode: Enables all K3 command extensions". Under `K30`, `d` is "Basic RSP format: always 0", so a `K31;` lost at connect would read DATA A for the whole session. Nothing else is new on connect (Article 11) |
| The dial is the mark, in AFSK A | `.markIsDial(audio: .lower)` | D10 (excerpt lines 76–80): "AFSK A also uses Audio-shift transmit, but is optimized for RTTY. The VFO displays the RTTY mark frequency, and LSB is “normal”." |
| The tones | mark 2125 Hz, space 2295 Hz (`RTTYTones.lowerSideband`) | On the lower sideband the lower audio tone is the higher radio frequency, so the mark is the lower tone. The 2125 / 170 setting is taken on trust: open question 1 |
| Keyed over CAT | `TX;` … `RX;` | G5 `TX` (lines 1253–1257): "Same as activating PTT … Applies to all modes except direct data, i.e. FSK-D and PSK-D … the TX command is ignored in these modes". `RX`: "Terminates transmit in all modes" |
| FSK D, PSK D, DATA A: withheld | relation nil; *This app's RTTY tones need the radio's AFSK A data mode. Type RTTY in the call field to select it.* | `TX` is ignored in FSK D and PSK D, so tones would be played into a radio in receive. In DATA A "The VFO displays the suppressed-carrier frequency" (D10), not the mark |
| DATA-REV: withheld | relation nil; *The radio is in DATA REV, which turns the tones over. Type RTTY in the call field to select the normal sense.* | G5 `MD`: "9 (DATA-REV)"; note 2 pairs AFSK A with FSK D for norm/rev. `MD6;` selects the normal sense. D10: "If this sideband is considered “data reverse” for the present mode, then REV also appears" |
| DATA with no sub-mode read: withheld | relation nil; *The K3 has not said which data sub-mode it is in …* | A short `IF` |
| A change of mode digit or sub-mode is reported | `onStateChange` | Turning VFO B under DATA MD changes nothing else `IF` carries |

## The sound card (D10, excerpt lines 8–60 and 155–184)

- LINE OUT: "These outputs can be connected to your computer’s soundcard inputs.
  Normally, the left channel is main receiver audio, and the right channel is
  sub receiver audio (if applicable). In this case the outputs are post-AGC
  but pre-AF-gain." The app decodes the first channel only — on a K3, the
  main receiver. This answers, for the K3, the "which channel" question the
  sound-card capture left open.
- "Use CONFIG:LIN OUT to set the level … LIN OUT settings above 10 are
  usually not necessary"; for a modem, "Locate CONFIG:LIN OUT and set it to
  10".
- LINE IN: "should be connected to your computer’s soundcard output. The MIC
  gain control sets the line input level when the MAIN:MIC SEL menu entry is
  set to LINE IN", and "sound card gain should be set 6 to 10 dB below the
  level at which the sound card’s output stage starts clipping".
- "If you’re using an audio-shift transmit mode (LSB, USB, DATA A, or AFSK A),
  you’ll need to set the MIC level while watching the ALC meter."

## The K3S (A1)

"A single USB cable can handle all of these interface requirements: …
line-level audio input/output (audio is digitized by the KIO3B’s USB
interface)", with `CONFIG:RS232` set to `USB`; "If a plug is inserted into
LINE IN at the K3S, this line input will override the USB port’s line-in."
The driver is the same; the README describes the K3S's USB audio from this
manual and says it is untried.

## Open questions

1. **The mark and shift.** "Hold PITCH to view and change the received mark
   tone and shift (AFSK/FSK)" (D10). D10 names only "The lowest mark tone
   selection (915 Hz)"; that 2125 is among the choices is not banked, and G5
   has no command that reads the setting. (`IS` reports "the AF center
   frequency", which "will also vary with PITCH" — not the mark.) *Taken
   here:* the README asks for mark 2125, shift 170; the relation does not
   check it.
2. **Whether `IF`'s `d` follows a front-panel sub-mode change at once.** G5
   says it is "the DATA sub-mode, if applicable"; nothing says when.
3. **ALT and REV.** Whether the sideband swap D10 describes ("You can use ALT
   to switch to the other sideband") makes `IF` read 9.
4. **LINE IN level and the ALC** with this app's tones and a particular sound
   card: set on the bench.

## K3 bench (dummy load; the operator's word)

1. Wire LINE OUT → sound card in, sound card out → LINE IN. `MAIN:MIC SEL` =
   LINE IN, `CONFIG:LIN OUT` = 10. Connect the app (Elecraft K3 / K3S, the
   RS-232 port, 38400).
2. Type `RTTY`. The radio should show DATA and AFSK A (hold DATA MD), and the
   pane should show. Read `IF;` in a terminal if in doubt: index 34 is `1`.
3. Hold PITCH: set mark 2125, shift 170 (question 1 — note what the choices
   are).
4. Tune to a known RTTY signal (a W1AW bulletin, a contest). Note whether
   the pane decodes it, and whether the frequency logged for a station is
   its mark (compare a spot).
5. Into a dummy load at low power, send F1 (or Messages › Send a test). On a
   second receiver, copy the tones. Watch ALC; set the RTTY level for barely
   any.
6. Turn VFO B under DATA MD to FSK D: the pane goes with *…need the radio's
   AFSK A data mode…*. Back to AFSK A: it returns (question 2). Tap ALT: note
   whether REV shows and the pane goes with *…DATA REV…* (question 3).
7. Start WSJT-X through the app: the radio should go to DATA A (`DT0`).

## What the radio's own modem (FSK D over `KY` / `TB`) can take from this

- `cmdSetMode` is the K3's own; the modem road changes only `RTTY`'s
  sub-mode (`DT2;`), and `selectTextModem(false)` is exactly this road.
- The mode digit and the sub-mode are already kept from every `IF`, and a
  change in either is reported; FSK D is `lastModeDigit == "6" && lastSubMode
  == .fskD`, with no `DT;` poll needed on a K3 (the KX reads `DT;` because
  its `IF` digit is unsettled).
- DATA-REV (9) is already told apart.
- G5 `TX` says `KY` text is how FSK D transmits, and `TX;` is ignored there.
