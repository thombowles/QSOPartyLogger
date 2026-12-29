# FT8 and FT4 on several slices at once — design

2026-12-29. Status: built ahead of the operator's yes, because the W1AW stations
finish at 2359 UTC December 31. The approach and the rules were put to him in
one message; he has not answered yet.

**Intent.** The operator: "for wsjtx ft8/ft4 I want to be able to monitor
multiple slices on my flex."

**What was already there.** One WSJT-X decodes one receiver. The app linked to
the first WSJT-X it heard and ignored any other. His FLEX-6400 has two slices,
and he already has a second WSJT-X set up by the rig name `SliceB`.

**What this adds.** Every WSJT-X reporting to the app's UDP port is linked. Their
decodes share one list, with a band column; the needed-station alert covers them
all; an answer goes to the WSJT-X that heard the station; each one's contacts
are logged.

**Approaches.**

1. *One WSJT-X per slice, all linked* — chosen. WSJT-X supports running several
   (`--rig-name`), each keeps its own waterfall and settings, and the decoding
   stays WSJT-X's.
2. *A decoder in this app, fed each slice's audio.* No second program to run, but
   a large piece of work, and nothing like ready by December 31.
3. *One WSJT-X hopping between slices.* Hears each band only part of the time.

**Rules.**

- The plain WSJT-X, started with no rig name, is the first one, whichever is
  heard first. Only it is launched, switched to a configuration, closed, given a
  typed `FT8` or `FT4`, or keyed for through the app's radio link.
- An answer first sends HaltTx to every other WSJT-X, and lets go of the key if
  the app holds it for another. Esc sends HaltTx to all of them.
- The same station on two bands is two rows. It is not put forward on one band
  while it is being called on another.
- Each WSJT-X has its own 45 s of silence. The key is let go when the first one
  goes silent, whatever else is still heard.
- **The app's radio follows the slice picked in AetherSDR.** With slice B picked,
  a WSJT-X that reaches the radio through the app would report B's frequency and
  transmit on B. When the radio is within 2.5 kHz of another WSJT-X's dial, the
  app does not key and says why. The cure is to give each WSJT-X its own CAT
  port, which stays on its slice.

**Limits.** The app cannot start the second WSJT-X: macOS ignores the arguments
a sandboxed app passes to a program it opens, and the rig name is one. Nothing
stops two WSJT-X being enabled by hand at once; the list says so when it
happens. Tried with two running on 2026-12-29: both linked and decoding, on 20
and 40 meters. Answering from the second has not been tried.

## Slices in Setup

2026-12-29, the same day. The operator, on being given the setup as a list of
steps in chat: "this all needs to be reflected in the wsjtx settings menu in the
logger app".

**What this adds.** Setup asks how many slices to monitor. With more than one it
has a group for each, with that WSJT-X's exact values and its state: not
running, running but not reporting here, silent, or reporting with its
frequency. The settings kept are the number of slices and each one's CAT port.

**Approaches.**

1. *Say the values, and tick what the reports show* — chosen. It needs no access
   to anything outside the app.
2. *Write WSJT-X's settings files.* The sandbox forbids it without the operator
   opening the folder to the app, and a running WSJT-X would write over them.
3. *A helper program outside the sandbox* that starts each WSJT-X with its rig
   name. It would make a Start button possible, and it would put an unsandboxed
   program inside the app. Left for the operator to ask for.

**Rules.**

- A tick means the reports show it. For the plain WSJT-X's radio that is
  reporting while not using this app as its radio; for another's, a frequency of
  its own. Audio and the SDR program's side cannot be seen and are never ticked.
- A WSJT-X that runs but is not heard is found by counting: more running than
  heard for 20 s, a heartbeat being due every 15. It is named only when the count
  leaves no doubt which it is, and the decode list says so only while fewer are
  heard than slices asked for.
- With only WSJT-X with rig names running, all of them heard, the plain one is
  started after the same 20 s. Once per link: one the operator quits stays quit.
