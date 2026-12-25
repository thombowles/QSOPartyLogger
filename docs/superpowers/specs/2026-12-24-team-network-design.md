# Team logs over the network — design

2026-12-24. Status: Part 1 being built for Tom to try; not yet approved by him.
Part 2 waits for a trace from real N1MM stations.

**Intent.** Tom asked: "build in networking mode where multiple instances ont he
same network can sync their logs as a team, just like N1MM does. Then build in
compatability with the N1MM networking protocol so qsoparty logger can
interoperate with n1mm clients (some on the team use windows some use mac)".
Then, the same day: "Also needs a way to identify the operator call sign vs
station callsign", "see how N1MM handles that", and "make the ux world class".

**What N1MM does** (its manual, read 2026-12-24: [Multiple Computer and Multiple
Op Contesting](https://n1mmwp.hamdocs.com/manual-operating/multiple-computer-and-multiple-op-contesting/),
[Network Status Window](https://n1mmwp.hamdocs.com/manual-windows/network-status-window/)).
Every computer keeps the whole log. Stations on one subnet running the same
version find each other. A contact logged at one is sent to all. A station that
drops off keeps logging and catches up when it returns, but only on *new*
contacts: edits and deletions made meanwhile are not applied.

**Its two network features are different things.** The documented *External UDP
Messages* — what this app already sends to RUMlogNG — are one-way
announcements. N1MM does not read contacts from them into its log. Sharing a log
needs the station-to-station link on port 12070, which N1MM does not document.

## Part 1 — Macs share a log

**Goals.** Two or more Macs keep one log. Dupes, multipliers, score and the next
serial number are the team's. Losing the network loses nothing: every Mac keeps
logging and catches up, edits and deletions included.

**Must not happen.** A log that is not shared behaves, and is written to disk,
exactly as in 1.14.0. Last year's log never merges into this year's. A network
fault never blocks logging.

**What the operator sees.** A **Team** toolbar button, `⌥⌘N`. One form, one
button, and the pane stays open as it becomes the list of stations:

```
Operator   [KE5CW       ]               7KQM-R4TX        Copy Invitation
Team code  [7KQM-R4TX   ]  New Code     Operator   [KE5CW   ]
This Mac   [RUN-1       ]          →    This Mac   [RUN-1   ]
> On Tailscale, or not showing up?      ● MULT-2  W0BH   40m CW 7034 S&P  212
              ( Share This Log )        ● TENT    K5KNA  20m USB 14262 Run 212
```

The first trial (Tom, 2026-12-24) had sign-on in a popover of its own, which
closed this one and left the log unshared; asked for "Transmitter 0 1" without
saying what it was; and did not say that stations on Tailscale are not
discovered. So: sign-on is in the form; the transmitter is asked only where the
contest's Cabrillo has the column, in words; and there are addresses.

- Every Mac on the team types the same code. On one local network the stations
  find each other by Bonjour, which is multicast, and Tailscale and other VPNs do
  not carry it. There, one Mac's address is typed on the others, or comes with
  the invitation pasted as the code. Each station tells its teammates who it is
  joined to and where they listen, so one address brings in the whole team.
- A log with no Contest Setup takes the team's without asking, when every
  station offers the same one.
- Two Macs never write one file. In the first two-Mac trial (Tom, 2026-12-24)
  both had one log open from iCloud Drive, and macOS stopped them with "changed by
  another application"; the file's versions carry both Macs' sign-ons. A hello
  names the file (log id and synced path, hashed), and the Mac that began sharing
  later saves its log as a file of its own. A log just shared waits five seconds
  before it is first saved as such, so the two can meet first.
- One open log is shared at a time, as in N1MM. Sharing another by hand moves
  sharing to it; a log rejoining by itself never takes it from one that has it.
- The switch belongs to the log. Reopening a log whose last contact is under
  three days old rejoins by itself; an older one waits to be asked.

**After the second trial** (Tom, 2026-12-25): "needs to handle at least 5 but more
is better", "can I add multiple by IP address?", "turning on the feature shouldn't
require the operator callsign, but adding a QSO in network mode should", and
"the wording 'Share This Log' is misleading. It's more about joinin a multi-op
network." So the feature is the Multi-Op Network, joined and left; the form asks
for the code first; addresses are rows, each saying who answered; and a contact is
not logged on the network until somebody has signed on. Our calls: the check
comes last, before anything is keyed, and leaves the contact in the row. A WSJT-X
contact is over already, so it is kept and its operator asked for. Twelve
stations are simulated in the tests.

A file kept its old name on taking a teammate's contest. Trials 16 and 17 did not
rename. In a test app a save to the old place during the rename brought the old
name back, so saves wait for it, ten seconds at most. A file already misnamed is
put right when its log next joins.

**Rules.**

- Stations join only with the same contest, the same station callsign and the
  same code. Otherwise the pane names what differs.
- If both logs hold contacts and their date ranges are over 14 days apart, they
  do not join: that is another year's log.
- The latest edit wins, whichever station made it. A deletion is an edit. The
  order comes from a hybrid clock, so a Mac with a slow clock cannot lose an
  edit it made after seeing the other's.
- Contacts that arrive are not undoable here: `⌘Z` undoes only what this Mac did.
- Contacts that arrive are not sent to RUMlogNG and are not copied into linked
  in-state logs. The Mac that logged them does that.
- Contest Setup is not kept in step. A log with no contacts may take a
  teammate's in one press, without the entrant's name, email and address.
- A station that drops out without a goodbye stays on the list as missing.
- Each contact records its station, operator and transmitter: ADIF `OPERATOR`,
  and the Cabrillo transmitter column where the contest has one.
- Serial numbers: each station holds the next free number and tells the others.
  It stays held from the first letter of a call until logged or cleared. Two
  stations that take one number in the same instant both keep it: it went out on
  the air.
- A clock more than 2 seconds from another station's is flagged.

**The operator.** N1MM (manual read 2026-12-24: [Entry
Window](https://n1mmwp.hamdocs.com/manual-windows/entry-window/), [Contest
Setup](https://n1mmwp.hamdocs.com/setup/contest-setup/), and the two pages above)
sets the station callsign in its station data and the operator with Ctrl+O or
`OPON`, one per computer; stores the operator on each contact; shows it large,
and to the other stations; and fills the Cabrillo operator list from the log
when a button is pressed. Here: the same two ways in, team or no team. Our calls:

- The sign-on is kept in the log file with this Mac's id, so a club weekend's
  guest is never credited in next week's own log, nor by a copied file.
- Nobody signed on is said in orange, not guessed. Such contacts export as before.
- The Cabrillo list adds missing operators by itself. A forgotten button would
  leave a person out of the entry.
- Recordings and F-key messages follow the operator (Tom, 2026-12-24: the team
  operates phone). N1MM ([function
  keys](https://n1mmwp.hamdocs.com/setup/function-keys/), [Configurer, Other
  tab](https://n1mmwp.hamdocs.com/setup/the-configurer/), read 2026-12-24) keeps
  a folder of wav files per operator, and optionally a copy of the message file
  made at each operator's first sign-on; the station callsign's operator edits
  the master. Its manual does not say what plays when an operator's file is
  missing, beyond a warning. Our calls: always on; no copy until the operator
  changes something, so a correction to the station's set reaches the rest; and
  the station's recording stands in for a missing one, named as the station's on
  screen, but never under a name the operator has changed.

**Approaches.**

1. *A protocol of our own between Macs, N1MM's beside it* — chosen. Contacts
   travel whole (county lines, parks, every exchange element), and edits and
   deletions survive an outage. It does not depend on an undocumented format.
2. *Macs speak N1MM's protocol to each other too.* One network, one format. But
   its contact has 43 fixed fields that do not hold everything a row here does,
   and Macs would inherit its limits and our unverified reading of it.
3. *One Mac is the server.* Simplest to reason about; the team stops syncing
   when that Mac sleeps. N1MM has no server either.

**How.**

- `Sources/Core/Team/`, pure: `TeamStamp` (hybrid clock), `TeamLedger` (a stamp
  per contact, deletions included; local change → operations, operations → what
  changes here, what a peer is missing), `TeamMessage` and its framing,
  `TeamCompatibility`, `TeamSerials`.
- `Sources/Hardware/Team/TeamTransport`: Bonjour `_qsopartylog._tcp`, TCP
  under TLS with a key derived from the team code (Network.framework). A
  protocol, so tests join two teams in memory and open no socket (Article 5).
- `Sources/App/TeamLink`: one per app; owns the transport and the shared log.
- On connecting, two stations compare stamps and exchange what either lacks.
  Every 5 seconds they compare a fingerprint, and repeat the exchange if it
  differs. This repairs anything missed, and passes contacts along a chain.
- In the file: an optional `team` block, and optional `loggedBy`, `operatorCall`
  and `transmitter` on a row. Absent unless used, schema stays 2. An older build
  opens such a log but drops the block when it saves.
- The team code is a join code, read aloud across a tent. It is kept in
  preferences, not the keychain.

**Not in Part 1.** Messages between operators, shared spots, passing stations,
transmit lockouts, sharing over the internet.

## Part 2 — N1MM stations on the same team

**What is known.** N1MM's manual gives port 12070 and the behaviour above. One
third-party write-up describes the messages:
[s53zo/n1mm-network-protocol](https://github.com/s53zo/n1mm-network-protocol)
(MIT, read 2026-12-24). It was made by decompiling two N1MM builds and says of
itself: "Runtime interoperability remains untested." Notes are in
[`docs/research/n1mm-station-network.md`](../../research/n1mm-station-network.md).
It is a map to check against, not authority (Article 1).

**What must be observed.** N1MM can record its own traffic: *Trace Networked
Computer messages* writes `MultiUserMessages.txt`. From two N1MM PCs on one
network, with a throwaway database: log three contacts on each, edit one, delete
one, unplug one PC, log two on each, reconnect. Once for each contest the team
will use, because which field carries a county, section or name differs by
contest.

**Shape it will take.** Each Mac joins as an ordinary N1MM station, next to its
Mac link, and announces only contacts made on that Mac. Contacts from Windows
stations become rows whose id is N1MM's own contact id, so a contact that reaches
a Mac twice is one row. N1MM accepts only its exact version, so the Mac must
announce the version it hears. Reading comes first and writing second, with
writing off until a test against a throwaway N1MM database passes.
