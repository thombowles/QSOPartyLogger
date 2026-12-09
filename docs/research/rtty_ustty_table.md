# US-TTY five-bit code (American Teletype), as banked for the RTTY modem

Fetched 2026-12-09. Provenance status: **partial** (see "Open questions").

## Sources read on the page

1. Baudot / ITA2 Character Code guide, section 3.1 comparison chart (ITA1, ITA2,
   USTTY side by side) and section 1.3 "The American Variant: USTTY".
   https://prc68.com/I/pdf/Baudot_ITA2_Guide.pdf (PDF text extracted locally
   with pdftotext; fetched 2026-12-09).
2. Teletype (TTY-) Code, ITA2 5-bit table, bits shown most significant bit
   left. https://gheinz.de/techdocs/telexcode_5bit.htm (fetched 2026-12-09).
   Its figures column is the US-TTY assignment (it carries `$ ! & # ' ; "` and
   BELL on S).
3. Cross-check only: Wikipedia, "Baudot code", US-TTY table and "differences
   from ITA2" notes. https://en.wikipedia.org/wiki/Baudot_code (fetched
   2026-12-09). Not the authority.
4. Context, no table: https://www.aetherltd.animats.com/ttyfonts.html (fetched
   2026-12-09) states AT&T and US military Teletypes used the USTTY set, that
   the main differences are BELL and apostrophe, and cites Teletype Bulletin
   1048 (Model 14 parts manual) and Bulletin 144 (Model 15 description).

Sources 1, 2 and 3 agree on every one of the 32 rows below. A fourth page,
https://www.ece.unb.ca/tervo/ee4253/baudot.shtml, was read and disagrees: its
"USTTY" and "ITA2" figures columns appear transposed (it puts ENQ on D and `+`
on Z under USTTY, which sources 1 and 3 give to ITA2), so it was not used.

## Bit-order and numeric convention (our decision)

The code value is the five bits as written in the table, **leftmost bit = most
significant bit**, so letter A, written 00011, is the byte `0x03`. Bit 0 (the
rightmost, least significant) is **sent first**, immediately after the start
bit; bit 4 is sent last, then the stop bit(s). None of the sources states the
transmit order (the Wikipedia page says only that its table puts Baudot's
element 1 in the least significant place); LSB-first is the working
convention to be confirmed against a real signal in the demodulator task.

Shift codes: LTRS = `0x1F` (11111), FIGS = `0x1B` (11011). NUL = `0x00`.

## The table (letters shift, figures shift)

| Hex | Bits | Letters | Figures |
|---|---|---|---|
| 0x00 | 00000 | NUL | NUL |
| 0x01 | 00001 | E | 3 |
| 0x02 | 00010 | LF | LF |
| 0x03 | 00011 | A | - |
| 0x04 | 00100 | SP | SP |
| 0x05 | 00101 | S | BEL |
| 0x06 | 00110 | I | 8 |
| 0x07 | 00111 | U | 7 |
| 0x08 | 01000 | CR | CR |
| 0x09 | 01001 | D | $ |
| 0x0A | 01010 | R | 4 |
| 0x0B | 01011 | J | ' |
| 0x0C | 01100 | N | , |
| 0x0D | 01101 | F | ! |
| 0x0E | 01110 | C | : |
| 0x0F | 01111 | K | ( |
| 0x10 | 10000 | T | 5 |
| 0x11 | 10001 | Z | " |
| 0x12 | 10010 | L | ) |
| 0x13 | 10011 | W | 2 |
| 0x14 | 10100 | H | # |
| 0x15 | 10101 | Y | 6 |
| 0x16 | 10110 | P | 0 |
| 0x17 | 10111 | Q | 1 |
| 0x18 | 11000 | O | 9 |
| 0x19 | 11001 | B | ? |
| 0x1A | 11010 | G | & |
| 0x1B | 11011 | FIGS | FIGS |
| 0x1C | 11100 | M | . |
| 0x1D | 11101 | X | / |
| 0x1E | 11110 | V | ; |
| 0x1F | 11111 | LTRS | LTRS |

## Where US-TTY differs from ITA2 (figures shift only; letters are identical)

| Code | US-TTY | ITA2 |
|---|---|---|
| 0x05 (S) | BEL | ' |
| 0x09 (D) | $ | WRU (who are you) |
| 0x0B (J) | ' | BEL |
| 0x11 (Z) | " | + |
| 0x14 (H) | # | national use (Wikipedia: pound sign) |
| 0x1E (V) | ; | = |

Source 1 also lists `!` (F) and `&` (G) and `#` (H) as US-TTY-only, where ITA2
leaves them unassigned. Source 3 lists `!` and `&` in both. Either way the
US-TTY assignment used here is the same.

## Open questions

- No Teletype Corporation bulletin page was read; the table rests on three
  consistent secondary sources. Teletype Bulletin 144 / 1048 would be the
  primary check if one can be obtained.
- Transmit bit order is a convention (above), unconfirmed by any source read.
