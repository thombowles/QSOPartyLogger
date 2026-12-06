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
| `QColor` | **Not decoded by this app.** The codec implements no message that carries one (Highlight Callsign is not sent), so the layout was not banked. |
