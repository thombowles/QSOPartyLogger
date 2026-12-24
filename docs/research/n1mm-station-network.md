# N1MM Logger+ station-to-station network — what is known, and from where

Read 2026-12-24. **Nothing here has been checked against a running N1MM.** No
code may rely on a line marked *third-party* until a trace from real stations
confirms it (Constitution, Article 1).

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

## Open, for the trace to answer

1. Does every line above hold in the version the team runs?
2. Which of the 43 fields carries the received county, state, section, name or
   number in each contest used? How does a county line arrive?
3. The contest name and subtype N1MM sends for each of those contests.
4. The exact order of messages when a station joins and when it returns.
5. Number and date formats on the wire under US Windows settings.
