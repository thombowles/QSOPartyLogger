# Qt QDataStream wire forms used by the WSJT-X protocol

Fetched 2026-12-06. Summarised in our own words.

**What the named page does and does not say.** Qt's "Serializing Qt Data Types"
(https://doc.qt.io/qt-5/datastreamformat.html) is only a list of the types
`QDataStream` can write (`bool`, `qint8`, `QByteArray`, `QColor`, `QDate`,
`QDateTime`, `QTime`, ...) and says the encoding depends on the stream version
set with `setVersion`. It prints **no byte layouts**. The layouts below
therefore come from Qt's own source, qtbase branch 5.15, fetched the same day:

- `src/corelib/serialization/qdatastream.cpp` (https://raw.githubusercontent.com/qt/qtbase/5.15/src/corelib/serialization/qdatastream.cpp)
- `src/corelib/time/qdatetime.cpp` (https://raw.githubusercontent.com/qt/qtbase/5.15/src/corelib/time/qdatetime.cpp)

WSJT-X schema 3 uses `QDataStream::Qt_5_4` (header comment, `NetworkMessage.hpp`),
big-endian throughout, floats written as 64-bit IEEE doubles.

| Type | Wire form |
| --- | --- |
| `bool` | One byte (`qint8`). Any non-zero byte reads as true; the writer emits 0 or 1. |
| `QByteArray` / WSJT-X "utf8" | `quint32` length, then that many bytes, no terminator. A null array has length `0xFFFFFFFF` (stated by `NetworkMessage.hpp`, not by the Qt page); an empty one has length 0. |
| `QTime` | `quint32` milliseconds since midnight (Qt 4.0 and later). |
| `QDate` | `qint64` Julian day number (Qt 5.0 and later; Qt 4 wrote 32 bits). |
| `QDateTime` (Qt 5.2 and later) | the `QDate` (8 bytes), the `QTime` (4 bytes), then a `quint8` time spec: 0 local, 1 UTC, 2 offset from UTC, 3 time zone. Spec 2 is followed by a `qint32` offset in seconds; spec 3 by a serialized `QTimeZone`. `NetworkMessage.hpp` says WSJT-X avoids spec 3. |
| `QColor` | See below. Written (Highlight Callsign), never read. |

## `QColor`

Fetched 2026-12-06 from qtbase branch 5.15:

- `src/gui/painting/qcolor.cpp` (https://raw.githubusercontent.com/qt/qtbase/5.15/src/gui/painting/qcolor.cpp):
  `operator<<(QDataStream &, const QColor &)`, `operator>>`, `QColor::invalidate()`,
  `QColor::setRgb(int, int, int, int)`, `QColor::fromRgb`.
- `src/gui/painting/qcolor.h` (https://raw.githubusercontent.com/qt/qtbase/5.15/src/gui/painting/qcolor.h):
  `enum Spec { Invalid, Rgb, Hsv, Cmyk, Hsl, ExtendedRgb }`, so `Invalid` is 0
  and `Rgb` is 1; the private `argb` struct holds `ushort` alpha, red, green,
  blue, pad, in that order.

The writer branches on the stream version. Below version 7 it writes one
`quint32` (the colour's 8-bit `QRgb`, or `0x49000000` for an invalid colour).
From version 7 on it writes 11 bytes:

| Field | Type |
| --- | --- |
| spec | `qint8` — the colour's `Spec` |
| alpha | `quint16` |
| red | `quint16` |
| green | `quint16` |
| blue | `quint16` |
| pad | `quint16` |

WSJT-X writes with `Qt_5_4` (schema 3) or `Qt_5_2` (schema 2). The numeric
values of the `QDataStream::Version` enumerators are read from `qdatastream.h`
(banked beside this note: `qdatastream.h`, from
https://raw.githubusercontent.com/qt/qtbase/5.15/src/corelib/serialization/qdatastream.h,
the same qtbase 5.15 branch as `qcolor.cpp`, fetched 2026-12-06):
`Qt_4_0 = 7`, `Qt_5_2 = 15`, `Qt_5_4 = 16`. Both versions WSJT-X writes with
are 7 or above, so both take the 11-byte path — read, no longer inferred.
Nothing was tried against a running WSJT-X.

- **A valid RGB colour:** spec 1, alpha `0xFFFF` for opaque, then each
  component as 16 bits. `setRgb` and `fromRgb` store an 8-bit component as
  `c * 0x101` (so `0xFF` is `0xFFFF`), and set pad to 0.
- **An invalid colour** (`QColor::invalidate()`): spec 0, alpha `0xFFFF`
  (`USHRT_MAX`), red, green, blue and pad 0. The reader takes spec 0 as invalid
  whatever follows.
