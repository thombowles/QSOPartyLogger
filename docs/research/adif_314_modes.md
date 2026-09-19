# ADIF 3.1.4 — modes and submodes the app writes

<https://adif.org/314/ADIF_314.htm>, *Mode Enumeration* and *Submode
Enumeration*, read 2026-09-19.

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
