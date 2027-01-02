# N1MM Logger+ station-to-station network — what is known, and from where

N1MM publishes no description of this format. What the app relies on is what
two real stations were recorded saying; a line marked *third-party* is a hint
until a recording shows it (Constitution, Article 1).

## Recorded — two N1MM 1.0.11545 stations

Made for this project on 2026-12-31: two Windows 10 virtual PCs, N1MM-A and
N1MM-B, no radio, made-up contacts, packets captured at both. Extracts are
`Tests/Fixtures/N1MM/*.txt`, and the tests play them to a Mac log.

### Winter Field Day (`wfd.txt`)

- **Being found**: UDP to 255.255.255.255:12070 every 20 s, and when another
  station is first heard: `N1MM-A%?%12070%1.0.11545.0%KE5CW%%`. The address is
  `?`, so a receiver goes by where it came from. The operator may be empty.
- **Connections**: each station opens one to the other's TCP 12070 and speaks
  only on the one it opened. `ECHO` answers `ECHOREQ` on the answerer's own.
- **Messages**: `DATA__00%N1MM-B%FREQ%1420000%~__DATA`. Commands come in
  mixed case (`ReEditQSO`, `ReserveNr`).
- **On joining**: `FREQ` and `LASTQAT`; then every 10 s `ECHOREQ`,
  `CONTESTNAME`, `STATUS`, and every 20 s `QSONRS`. `LASTQAT` of an empty log
  is three days before now.
- `ECHOREQ` carries the sender's **local** date and time. Contacts are UTC.
- `CONTESTNAME%N1MM-B%WFD%%`: sender, contest, subtype (empty).
- `STATUS%1403000%1403000%0%KE5CW%60%60%CW%MULTI-OP%UNLIMITED%VK9W%1.0.11545.0%0%0%0%0%0%0%`:
  two frequencies in tens of hertz (either may be 0), running, operator, two
  rates, mode (`SB` for USB and LSB), operator and transmitter category,
  country file, version, seven flags.
- **A contact**: `ReserveNr%1%1403000%` when the exchange is typed, then `QSO`
  with `1900-01-01 00:00:00` and 43 fields, then `ADDSPOT`.
- **An edit**: `ReEditQSO`, the old time and call, then the 43 fields. The id
  stays. When B edits A's contact it sends the station as N1MM-A and *original*
  as 0, and N1MM-A then stores 0 for its own contact.
- **Fields used**: class in *Exchange1*, section in *Sect*. *SentNr* counts
  contacts though the contest sends no number. *Band* is `14.00` or `7.00`,
  frequencies `14030.00`, mode `CW`, `USB`, `LSB`. After an edit, empty text
  fields come back as one space.
- **A deletion**: `QSODELETE%K3GHI%2026-12-31 05:02:09%`, call and time only.
- **Catching up**, after an outage: each says `LASTQAT`. One that hears of a
  later contact than its last from that station asks for the rest:
  `CHECKSUM%start%end%checksum%WFD%KE5CW%minutes%False%False%`, where `start` is
  the last contact it has. The answer is `DELETEQS%start%station%minutes%`, one
  `ReSyncQSO` for each of the answerer's own contacts from `start`, and
  `CONFIRMED%start%end%checksum%minutes%`. The next question starts past `end`,
  is answered by `CONFIRMED` with 0, and N1MM reports "Resync complete".
  Equal checksums: `CONFIRMED` alone.
- **The checksum** is CRC-32, signed, of the contacts by time and call: each
  field in the order of the wire, nothing between, without the station's own
  *CountryPrefix*, *Points*, the three multipliers, *WPXPrefix*, *Continent*,
  *IsOriginal* and *ContestNR*; numbers as `14030` and `14`; a space for an empty
  grid, misc text, contact type or rover location. All four recorded match.
- **An edit made while unplugged is lost**: B's change of N5MNO never reached A,
  and both said the catch-up was complete.
- **N1MM's database** keys contacts by time and call together, so no two
  contacts with one call can have the same second.

### Kansas QSO Party (`ksqp.txt`)

Both stations outside Kansas, sending TX, unless noted.

- `CONTESTNAME%N1MM-A%QSOPARTY%KS%`: every QSO party is `QSOPARTY`, and the
  subtype says which. The subtype is not cleared when the contest changes: after
  this N1MM-A said `WFD%KS`, so it means nothing in another contest.
- **Fields used**: the county in *Exchange1*, `KS` in *Sect* on every contact.
  Points 3 for CW, 2 for SSB.
- **A county line** (`JOH/WYA` typed) is two `QSO` messages two seconds apart,
  06:21:07 and 06:21:09, each with its own id. Both have the same *SentNr* and
  `JOH/WYA` as the comment. Catching up may bring only one of them.
- **Inside Kansas** (`ksqp-inside.txt`, both sending JOH) a state, province or
  `DX` is in *Exchange1* and *Sect* alike; a DX contact's country is only in the
  prefix and zone. Correcting the exchange changes *Exchange1* and leaves
  *Sect* (W5TTT, TX to OK), so *Exchange1* is what the app reads. No message says
  whether a station is inside the state or outside.
- A deleted contact stays in N1MM's database with *ContestNR* -1.
- All the checksums in it match the recipe above.

### ARRL RTTY Roundup (`arrlrtty.txt`)

Both stations in the W/VE entry.

- `CONTESTNAME%N1MM-A%ARRLRTTY%%`, no subtype. Mode `RTTY` in a contact and `DG` in
  `STATUS`. 1 point each.
- **Fields used**: a state or province in *Sect* and *Exchange1*, *NR* 0. A DX
  station's number in *NR* and *Exchange1*, *Sect* empty, and it counts the second
  multiplier instead of the first. Correcting the exchange changes both fields.
- *SentNr* again counts contacts nobody was sent a number in. After an outage
  two contacts had number 6, and N1MM did not renumber or say so.
- All the checksums in it match the recipe above.

### The other contests (`contacts.txt`)

The same two stations, 2026-12-31, a log for each contest and made-up contacts.
`contacts.txt` holds every contact and correction as N1MM sent it, and the tests
play each both ways. The contest names are its `=` lines.

**QSO parties.** All are `QSOPARTY` with a subtype, the county or place in
*Exchange1* and the state in *Sect*. Recorded from inside each state, except
IN7QPNE, from Texas, which takes only that weekend's counties.

- *Newfoundland*: `NF`, `NL` and `LB` are all saved as `NL`. Idaho, Maine, New
  England, Ontario and Quebec instead refuse `NL` and save `NF` and `LB`. Missouri
  refuses `NF` and `LB` and takes `NL`.
- `NT`, `PE` and `YT` are saved as typed, but Ohio, Ontario and Quebec refuse `NT` and
  take `NWT`, and Ohio saves `YT` and `NU` as `NWT` too. North Dakota takes `NU`, which
  its sponsor's list has not.
- *Pennsylvania*: *Sect* is the ARRL section, `EPA` for 34 counties and `WPA` for
  33, all recorded.
- *DC*: taken in Florida, Georgia, Illinois, Kentucky, Michigan, Minnesota, North
  Carolina, North Dakota, Ohio, Ontario, Quebec, South Carolina, Virginia and Hawaii; Pennsylvania takes
  the section `MDC`. Every other party tried refuses it and logs `MD`, and the Mac
  sends `MD` there.
- *DX stations*: some take `DX`, with it or nothing in *Sect*. The others refuse
  it and save the country's prefix, *Sect* empty. North Dakota, Ohio, Quebec and Hawaii refuse
  a prefix. Where this app's operator logs one and N1MM's the other (New Mexico,
  North Dakota, Ontario, Texas) the Mac translates.
- *Hawaii*: Lanai is `LAN` in N1MM, which refuses the `LNI` of the sponsor's list. A
  station is inside Hawaii to N1MM only with a KH6 call and section `PAC`.
- What N1MM fills in can come from the last QSO party log in its database.
- Also sent: *NR* in California, Virginia and Pennsylvania; *Name* in Minnesota.
- *MiscText* keeps what was typed in 7QP, IN7QPNE, Delaware, Indiana and New England.
- Indiana saves another state's county as its state.
- A county line is one contact for each county, the pair in *Comment*.
- In Alabama and Pennsylvania N1MM also flags a second multiplier for some
  counties. The app sends one flag. N1MM stores the flag it was sent.

**Contests.**

| N1MM name | Where the exchange is |
| --- | --- |
| `ARRL10M` | State or number as in the RTTY Roundup; a ship's region is `R1`, `R2`, `R3` |
| `ARRL160` | Section in *Sect* and *Exchange1*, DX empty; a ship's region is `R2` in *Exchange1* alone |
| `ARRLDXCW`, `ARRLDXSSB` | State or province in *Sect*, power in *Power*; *Exchange1* empty |
| `FD` | Class in *Exchange1*, section in *Sect* |
| `SSCW`, `SSSSB` | *NR*, *Precedence*, *CK*, *Sect*, and the whole of it in *Exchange1* (`101A 71 EMA`). A corrected section changes *Sect* and leaves *Exchange1* |
| `CQWPXRTTY` | *NR* |
| `NAQP…` | *Name*, place in *Sect*; *Exchange1* empty; `NF` and `LB` saved as `NL`; our `4U1` is `4U1U` and `HK0` is `HK0/A`; `HI` is Hawaii or the Dominican Republic, by the call |
| `CWOPS` | *Name*; number or place in *Exchange1* only, as typed |
| `K1USNSST`, `WRT`, `FLTOTBBS`, `SKEETER` | Place in *Exchange1* and *Sect*. FOBB: bee number in *Comment*, power in *MiscText*. Skeeter: the other way round |
| `ICWC-MST`, `WRT` | The station's own call again in *MiscText* |
| POTA | *Name*; place in *Exchange1* and *Sect*; park in *MiscText* without its hyphen, several run together. A correction changes both place fields |
| `TX-PARKS` | Park as `US3051` in *Exchange1* and *Sect* |
| `DX` (our special event log) | *Name* and *Comment*. The state stays on the Macs |

**What does not cross**: the state in a special event log; a second park in
Texas State Parks on the Air.

### A Mac beside them (2026-12-31)

The same two stations and this app's own code on a third machine, made-up logs.

- N1MM accepts a Mac that announces the version it hears, and is not put off by
  the mark in the beacon's last field.
- It stores what it is sent as it is sent: points, zone, prefix and multipliers
  are the sender's. 0 in an edit costs the contact its points.
- **Only the station that logged a contact can delete it.** N1MM's own window
  refuses ("Ask the operator of MAC-TEST to delete it"), and a `QSODELETE` from
  another station is ignored without a word. Edits are taken from anyone.
- `ReSyncQSO` is stored whenever it comes, but N1MM's log window does not show
  it until `CONFIRMED` follows. A `CONFIRMED` nobody asked for is taken.
- It asks `CHECKSUM` within 0.1 s of a connection, before it has said its contest.
- After losing its network it is reached before it reaches back, and does not
  answer until its own connection is up. It can drop one end and leave the
  other open, answering no `ECHOREQ`.
- **Leaving**: N1MM, quitting, closes its own connection and then the other's, 1.4 ms
  apart, and says nothing (*wfd*, 05:15:29). The other shows it in red and tries to
  connect every 20 s. The Mac does the same. It used to say `DISCONNECT_ME` first,
  which is in no recording and only in the third-party notes. N1MM then closes the
  connections itself, and once in 73 times (20:00:07 UTC, 2026-12-31) it began to
  read from one it had just closed: an unhandled `ObjectDisposedException` in
  `MultiStation.ReadCallback`, and N1MM ended. Tried again on purpose, it did not
  happen in 120 times after a burst of messages nor in 200 on a quiet connection,
  and then at the 10th (21:26:11 UTC) when said 0.3 s after N1MM changed contest.
  Left by only closing the connections, 0.2 to 0.5 s after such a change, 153
  times at each of two stations: no error and no exit (22:18 to 23:32 UTC). N1MM
  closes its side seconds later, and a Mac back at once was connected both ways
  again after 3 to 33 s. Until then it is told and asked in vain.
- **Changing contest**: N1MM stays connected and says the new `CONTESTNAME`. So does
  the Mac, also when another log takes the place of the one on the network.
- **Another log of the same contest**: N1MM says only the contest. Which log it has
  open shows in the callsign, when that differs: to a `CHECKSUM` naming another it
  says `TALK%[N1MM-A] My callsign KH6ZZZ, yours: KE5CW`, and then answers all the
  same. It also stores what it is sent, and a contact it has in another log leaves
  that one: 16 of the Mac's went from a Hawaii log under KE5CW to one under KH6ZZZ
  (23:51:55 UTC). So the Mac hands over nothing before it has been answered without
  that objection, and to a station that comes back only what it has never had.
- A station gives a newcomer only the contacts it logged itself. Those of one that
  has left were given by nobody, and no message said so: `QSONRS` holds the
  highest contact number by band, not a count.
- A correction told to all while the contact's own station was away was undone
  at the others by that station's catching up, from the last contact they had of
  its own. The Mac says it to them again: in the RTTY Roundup N1MM-A went back
  from CT to NY when N1MM-B returned, and to CT 30 seconds later.
- In Kansas the three logs ended with the same 17 contacts, through a county
  line each way, a repeated edit (no second contact, no error), half a line
  deleted, and corrections to a contact whose station was unplugged. In the RTTY
  Roundup they ended with the same 16.
- Points are the sender's too. Ours and N1MM's agreed for every contact recorded but
  these: Flight of the Bumblebees (3 for a power, N1MM 1) and Skeeter Hunt (2 for a
  power, N1MM 0), where the app follows the sponsor; and POTA, Texas State Parks, special
  events and the May weekend, which have no such points here. N1MM's manual
  (*Operating a Contest*, *The Entry Window*) has *Tools › Rescore Current Contest* put
  points and multipliers right by its own rules.
- Two N1MM stations that stayed connected while each changed logs did not ask each
  other for contacts afterwards; the Mac, joining, asked both.
- Which contact is ticked as a multiplier can differ between stations after one
  has caught up. N1MM keeps the flag it was sent, and it is not in the checksum.
- A Mac that joins with an empty log is asked for nothing, since its `LASTQAT` is
  older than N1MM's own, so "Resync complete" never appears for it. What it logs
  afterwards comes as `QSO` and is shown at once.
- A `STATUS` with no category or country file version brings a red warning.

### What a station says of its own setup (2027-01-01)

Tom had GOV on the Mac and KIN in N1MM, then TX on the Mac with N1MM inside Kansas,
and neither was pointed out.

- **`STATUS`: two categories**, in every contest: its eighth and ninth fields, the
  operator and transmitter categories the manual asks stations to match (below).
  The Mac compares both with its own. It used to send N1MM's own back, so that N1MM
  itself showed no warning about the Mac; now it sends its own. Values seen: `MULTI-OP`, `SINGLE-OP` and
  `UNLIMITED`, `ONE`; one that is not a Cabrillo value this app has is left alone.
- **Its county, in a contact's 36th field**, N1MM's `RoverLocation`, only in rover mode.
  N1MM's *Setup QSO Parties* page
  (`n1mmwp.hamdocs.com/manual-supported/contests-setup/setup-qsop-contests/`, read
  2027-01-01) says rover mode is on with Station Category Rover, Mobile, Rover-Limited or
  Rover-Unlimited, and in a QSO party also with Expedition. That fits the recordings:
  Tom's station (1.0.11437, `EXPEDITION`) sent `KIN`, and every station recorded before it
  left the field empty. Nothing else on the station network gives a fixed station's county.
  Where the field is filled in, the Mac compares it and keeps the contact as sent from
  there; where not, the row takes the Mac's own.
- **Its own park, class and section: never.** The Texas State Parks, POTA, Field Day and
  Winter Field Day contacts recorded have only the worked station's. The row takes the
  Mac's own for each.
- **Its points.** N1MM gave 3 for a contact with a Texas station, made from
  inside. Kansas's rules give an outside station nothing for that, so points there are
  a sign that N1MM is inside. What N1MM gives one that does not count for its side is not
  recorded; none at all is taken to say nothing. 48 of the 68 contests limit who one
  side may work. Seen from inside, an outside station's contacts all count, so
  nothing shows.
- **Its external messages**, a separate one-way feed (`n1mm-udp-contactinfo.md`), off by
  default: *Config › Configure Ports › Broadcast Data*, *Contacts* and *Score*, to addresses
  with ports. Recorded from Tom's station, sent to this Mac's UDP 12070, which the app
  already has open. `contactinfo` came with the contact, with
  `<SentExchange>KIN</SentExchange>` ("the contents of the Sent Exchange box in the
  contest setup dialog window") and `<RoverLocation>KIN</RoverLocation>`.
  `dynamicresults` came every 10 seconds, with a `station` the page does not show:

  ```
  <class power="LOW" assisted = "ASSISTED" transmitter="ONE" ops="SINGLE-OP" bands="ALL" mode="MIXED" overlay="N/A" station="EXPEDITION" ></class>
  ```

### What N1MM itself does about a mismatch (2027-01-01)

Two 1.0.11545.0 stations in Winter Field Day, one setting changed at a time. Only another
contest stopped contacts. Otherwise contacts, edits and deletions crossed both ways, and
*Send* and *Receive* stayed "Ok".

| Differs | N1MM says |
| --- | --- |
| Operator or transmitter category | Red, once per connection, at both: "The OPERATOR CATEGORY or TRANSMITTER CATEGORY for Station N1MM-B is different than this station. This must be corrected." |
| `wl_cty.dat` | Black, about every 10 s |
| Callsign | Nothing while logging. At a resync, red: "[N1MM-B] My callsign W1AW, yours: KE5CW". The contacts are copied all the same |
| Contest | Red, about every 10 s: "Your contest is: WFD but station N1MM-B Is logging using FD." Each contact: "Database QSO operation from a networked computer canceled due to program version or contest name." |
| Clock (2, 5, 10, 60 s), power, assisted, band, mode, overlay, Station category, Sent Exchange, section | Nothing |

- After a correction N1MM does not say so. The lines stop.
- The callsign is only in a `CHECKSUM` and in each contact, so the Mac asks before it gives.
- `RoverLocation` is empty for `PORTABLE`. For `ROVER` N1MM demands a location and sends it
  (`NTX`), in Winter Field Day too.
- So the Mac is stricter than N1MM, on purpose (Tom, 2027-01-01), and does nothing for two
  N1MM stations that differ from each other.

Field Day is the same in all of this. There `ROVER` wants a grid square, and a location
typed earlier for Winter Field Day was still sent.

**Texas State Parks.** The log setup has no transmitter, station or assisted category, and
its operator list is SINGLE-OP, SINGLE-OP-ASSISTED, MULTI-ONE, MULTI-TWO, MULTI-MULTI,
SCHOOL-CLUB, CHECKLOG, SINGLE-OP-PORTABLE, ROVER, MULTI-UNLIMITED and MULTI-LIMITED: no
MULTI-OP. A new log sends `SINGLE-OP-ASSISTED` and `ONE` in `STATUS`, whatever the log
before it had, and `ONE` with MULTI-MULTI too. Two stations that differ get the red line
there as well. So the Mac compares no transmitter category there, takes every MULTI- for
its own MULTI-OP, lists the category nobody has picked to compare by eye, and answers in
the station's own words.

### The Mac beside two stations that differ (2027-01-01)

The app's own network code, with a made-up Winter Field Day log, beside N1MM-A
(`MULTI-OP`, `UNLIMITED`) and N1MM-B (`SINGLE-OP`, `ONE`), all 1.0.11545.0. The Mac's
categories were changed from B's to A's and back, twice.

- The one that differed asked for contacts at once and was given none, and what it logged
  was dropped. 3 to 6 seconds after the change the other way, the two caught up in both
  directions: contacts, and a deletion made while it was kept out.
- B held A's contacts as well as its own, and offered the Mac only its own. So nothing
  reaches the Mac from a station kept out through one that is not.
- N1MM listed the Mac with *Send* and *Receive* "Ok" throughout, and showed the red category
  line once per connection: nothing new when the Mac stopped matching again. Only the Mac's
  own list says who is kept out.
- No contact doubled, and no error at N1MM.

### Two versions on one network (2027-01-01)

Two 1.0.11545.0 stations and a 1.0.11437.0 one, with a Mac among them running 1.18.0.
N1MM says in red: "KE5CW-MACBOOK-C (op: N0Z) is attempting to connect while using N1MM+
version 1.0.11437.0.  This station is running 1.0.11545.0. Software versions must match.
Update N1MM+." Then a script stood in for
a station of another version, beside a 1.0.11545.0 one:

- *In its broadcast*, another version: N1MM does not call it, but accepts its connection
  and connects back 0.5 s later, with that red line about every 20 s.
- *In its `STATUS`*: N1MM drops its contacts. Red each time: "This program version:
  1.0.11545.0, Computer: FAKE-VER program version: 1.0.11437.0. These must be the same for
  proper program operation".
- It never closed a connection over the version. It did over its own computer name, within
  half a second: "169.254.174.88 tried to connect as Stn N1MM-A".

1.18.0 announced whichever
version it had heard last, so it set off the same warning. The Mac now keeps to one, in
both places. With two about it goes by the more common, so that one computer nobody has
updated does not cut off all the others.

### A Mac that heard nothing (2027-01-01)

The first live use, from a packet capture and the system log on the Mac. macOS
refused 1.17.0 the local network for about a second as it joined ("Local network
prohibited"), though it was allowed in System Settings; the copy had just been
updated. N1MM's next three broadcasts reached the Mac and the app heard none.
Its ports were opened again at 14:47:10 and it heard the next one. That the old
ports stayed deaf is inferred, not reproduced. The app now opens them again every
30 seconds until it hears something.

## Official — N1MM's manual

Pages: `https://n1mmwp.hamdocs.com/manual-operating/multiple-computer-and-multiple-op-contesting/`
(MC) and `https://n1mmwp.hamdocs.com/manual-windows/network-status-window/` (NSW).

- Data arrives on port 12070 (NSW). The message format is not described.
- Same-version stations on one subnet connect automatically (MC, NSW).
- To match: N1MM version, contest, station callsign, operator and transmitter
  category, country file (MC, NSW). Computer names unique, 15 characters or
  fewer (NSW).
- Each computer holds all contacts; the one that logged a contact is its
  "keeper" (MC). Any station may edit or delete, but the keeper must be
  connected (NSW).
- Rejoining brings new contacts only. Edits and deletions made during the outage
  are not applied (NSW).
- Clocks should agree within 2 seconds (NSW).
- *Trace Networked Computer messages* writes `MultiUserMessages.txt` (NSW).

The *External UDP Messages* (`n1mm-udp-contactinfo.md`) are a separate one-way
feature.

## Third-party — s53zo/n1mm-network-protocol

`https://github.com/s53zo/n1mm-network-protocol`, MIT, commit `30d75344`
(2026-11-16). Made by decompiling N1MM 1.0.11364 and 1.0.11469. Its
`docs/evidence.md`: "Runtime interoperability remains untested."

- Discovery: UDP 12070 broadcast,
  `station%ip%port%version%operator%vpn%`. A receiver wants an exact version match.
- Links: TCP 12070, one each way; each side sends on the connection it opened.
- Frame: `DATA__00%station%COMMAND%fields…%~__DATA`, UTF-8, `%` between fields.
- Contacts: `QSO` (old time + 43 fields), `REEDITQSO` (old time, old call + 43),
  `QSODELETE` (call, time), `RESYNCQSO`. Stored only when version and contest
  name match exactly; for `QSOPARTY` the subtype too.
- Catch-up: `LASTQAT`, then `CHECKSUM` / `DELETEQS` / `RESYNCQSO` / `CONFIRMED`
  over time windows, with a CRC-32 of database text.
- Liveness: `ECHOREQ` / `ECHO`; a station silent for 20 seconds is not working.

**Every contest, live** (13:00 UTC on 2026-12-31 to 00:22 on 2027-01-01). N1MM-A
opened each of its 71 logs in turn, for all 68 contests, and the Mac logged copies
of the recorded contacts under calls of its own, corrected the first and deleted
the last. N1MM-A's database had every contact as sent, every correction but the
state of a special event, and no deleted contact. Kansas was left for a minute and
returned to: the contact and the correction made meanwhile arrived once, and so did
N1MM-A's. In Sweepstakes CW and CQ WPX RTTY the Mac told both stations of its number
1.5 s before each contact, and no two contacts that stand have the same one.

## Open

1. Whether other N1MM versions say the same. Only 1.0.11545.0 was recorded. On
   2027-01-01 a 1.0.11437.0 station and the released 1.17.0 found each other,
   connected both ways and answered each other's `ECHOREQ`, both in KSQP. Its
   beacon gives its real address, not `?`. No contact had crossed yet.
2. More than two N1MM stations, and a Mac whose network goes without its
   connections being closed. Each time it left live, they were closed.
3. An N1MM station restarted on a new, empty log under the same callsign. It
   asks for what it lacks as it connects, and is answered as by another N1MM.
