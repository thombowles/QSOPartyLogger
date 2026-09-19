# ADIF 3.1.4 — modes and submodes the app writes

<https://adif.org/314/ADIF_314.htm>, *Mode Enumeration* and *Submode
Enumeration*, read 2026-09-19.

This is a transcription of the rows this app relies on, not a verbatim capture of
the page: the two enumerations run to hundreds of rows, and the page was read
through a summarising fetch, asked one narrow factual question per row below.
Every row was confirmed against the page on the read date; to re-verify, open the
URL and find the named Mode in *Mode Enumeration* and its *Submodes* column.

| App raw mode | ADIF `MODE` | ADIF `SUBMODE` | From the tables |
| --- | --- | --- | --- |
| `CW` | `CW` | — | Mode |
| `SSB`, `USB`, `LSB` | `SSB` | — (not written) | Mode; its Submodes are "LSB, USB" |
| `FM` | `FM` | — | Mode |
| `AM` | `AM` | — | Mode |
| `RTTY` | `RTTY` | — | Mode |
| `FT8` | `FT8` | — | Mode, "Franke-Taylor design, 8-FSK modulation" |
| `FT4` | `MFSK` | `FT4` | `FT4` is a Submode of `MFSK` |
| `PSK31` | `PSK` | `PSK31` | `PSK31` is a Submode of `PSK` |

The sideband is deliberately not written as a submode: the exporter has written
`MODE SSB` alone since the first release and every banked fixture depends on it.
A raw mode not in this table is written upper-cased as `MODE`, as before.
