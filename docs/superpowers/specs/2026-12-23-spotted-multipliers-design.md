# Multipliers on the air, one click away — design

2026-12-23. Status: built for Tom to try; not yet approved by him.

**Intent.** Tom asked: "for any contest, when there is a spot for one of the
multipliers, mark the multipler so that when I click the mult in the score
sheet it tunes to that spot. N1mm does something like this, but take the
oppotunitiy to make it even better if there is room for improvement."

"Score sheet" is read as the multiplier lists in the score sidebar.

**What N1MM does.** Its Multipliers window colours a multiplier's band block red
(single) or green (double) while a spot offers it, and a left click tunes radio
A there: this band's spot first, else the newest on any band. It follows the
Telnet window's filters. Read 2026-12-23,
<https://n1mmwp.hamdocs.com/manual-windows/multipliers-window/>.

**What this does.**

- A needed multiplier somebody has spotted wears a red outline and bold red
  text in its list, and its block for that band turns red. A faint outline means
  the station is on another band.
- A click tunes to the best station for it: this band and mode, then this band,
  then this mode, then anywhere; a location the spot or the callsign proves
  before one looked up; then the newest. Clicking again while still on that
  frequency goes to the next station for the same multiplier.
- The tooltip and the right-click menu list every such station with its
  frequency, mode, and where its location came from.
- Lists with no checklist (DXCC entities, prefixes, a party's DX) show the
  spotted ones as chips above the worked text. A collapsed list still says how
  many are spotted.
- `⌘G` / `⇧⌘G` tunes to the next / previous spotted multiplier, up or down in
  frequency, across bands.

**Better than N1MM's.** Clicks step through the stations; the tooltip says how
the location is known; where the exchange decides the multiplier the app looks
the station up instead of trusting its callsign; there is a keyboard path.

**Approaches.**

1. *One pure finder over the spot list, one small model per window* — chosen.
   Scoring stays in `ScoreEngine`; the finder asks it which keys a contact with
   that station would add.
2. *Ask per chip, in the view.* 300 chips times 1000 spots on every render.
3. *Hang it off `BandMapModel`.* It judges one band, and only for parties.

**Rules.**

- What is needed is the engine's answer (`newMultiplierKey`, which
  `wouldAddMultiplier` now shares), less anything past a class's cap, a dupe
  under the contest's own dupe rule, or a side the entrant may not work.
- An unknown location is never guessed. Such a station marks nothing.
- The band map's filters apply, except *Hide worked*: a station worked before
  may be in a new county or park now. The band map and `⌘↑`/`⌘↓` are unchanged.
- A spot whose comment names a mode the contest does not count marks nothing.
- Your own call, superseded calls and stations from your own log mark nothing.
- Lists kept for awards, and the W1AW states, are not multipliers and are not
  marked. POTA, Field Day and Winter Field Day count none.

**Not done.** In contests that are their own exchange spec (ARRL DX,
Sweepstakes…) the band map still draws every new station blue, multiplier or
not. The finder could colour it; it was not asked for.
