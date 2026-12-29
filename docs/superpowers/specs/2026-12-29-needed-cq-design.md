# A needed station calling CQ, one press to answer — design

2026-12-29. Status: Tom picked "Build it now" from the options put to him; the
details below are my calls, not yet approved by him.

**Intent.** Tom asked: "for the wsjtx mode, if I used wsjt-z could I ahve it
automatically respond to CQs for W1AW states that I haven't worked yet?" Told
that ARRL's rules want the operator to start each contact, he picked an alert
with a click to answer, and asked: "how would this work for other contests?
We'd be adding this functionality probbaly for this one event". The W1AW
stations finish at 2359 UTC December 31.

**What was already there.** The decode list lists CQs, colours a needed
multiplier red, and answers a CQ on ⇧⌘Return or a double-click.

**What this adds.**

- In an event log chasing the America250 WAS, a W1AW station calling CQ from a
  state still needed is red, and the row says `new state TX`. It turns red in
  WSJT-X's own pane as well.
- For anything red in any log: a sound as the station starts calling, and a line
  above the list naming it, with an Answer button. ⌥⌘Return does the same.

**Approaches.**

1. *One more reason to be red, and an alert for whatever is red* — chosen. The
   award is a small check beside the multiplier check; the alert knows nothing
   about W1AW.
2. *A W1AW-only watcher.* No smaller, and dead on January 1.
3. *Answering by itself, as WSJT-Z does.* Against ARRL WAS rule 3
   (`docs/research/specialevent/SOURCES.md` section 4).

**Where the alert helps.** It follows the list's red, so it needs a log where
the callsign, the grid or a pota.app park makes the multiplier:

| Log | Does it help? |
| --- | --- |
| Event log chasing the W1AW states | Yes |
| TSPOTA | Yes, when pota.app has the station at a park still needed |
| QSO parties | No. A CQ has no county, and the contact earns no credit |
| Field Day, Winter Field Day, POTA | No. They count no multipliers |
| ARRL DX, Sweepstakes, 160 m, 10 m, the RTTY contests | No. FT8 does not count, or its exchange never arrives |

**Rules.**

- Nothing is sent to WSJT-X except on the operator's press.
- The first station heard keeps its place, so a later one cannot slide in under
  the press. Its newest CQ is the one answered.
- A station leaves the line two minutes after its last CQ, when WSJT-X changes
  band, when WSJT-X is already calling it, or when it is logged. It rings again
  only after going quiet that long.
- A replayed decode, one from a recording, or one WSJT-X marks as doubtful puts
  nobody forward.
- The sound is an alert sound, on the Mac's sound-effects output. A setting in
  the link's Setup turns it off.

**Limits.** Only CQs count. A W1AW station working a pile-up without calling CQ
is not put forward. States are needed only once the log holds a W1AW contact or
a state typed in Contest Setup, the sidebar section's own rule. A station
signing only its district (`W1AW/9`) names no state and is not marked.
