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
happens. None of this has been tried with two running.
