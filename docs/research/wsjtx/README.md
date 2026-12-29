# WSJT-X network protocol sources

Banked for the UDP message codec (`Sources/Core/Digital/WSJTXMessage.swift`)
and the Commander protocol codec (`Sources/Core/Digital/CommanderProtocol.swift`).
Constitution Article 1: the codecs' field lists and literals trace to these files.

| File | Source | Fetched |
| --- | --- | --- |
| `NetworkMessage.hpp` | https://sourceforge.net/p/wsjt/wsjtx/ci/master/tree/Network/NetworkMessage.hpp?format=raw (WSJT-X's own header; its comment is the protocol's definition) | 2026-12-06 |
| `DXLabSuiteCommanderTransceiver.cpp` | https://sourceforge.net/p/wsjt/wsjtx/ci/master/tree/Transceiver/DXLabSuiteCommanderTransceiver.cpp?format=raw (WSJT-X's own client for the DX Lab Commander protocol: every command it writes, every reply it parses, its mode names) | 2026-12-06 |
| `DXLabSuiteCommanderTransceiver.hpp` | https://sourceforge.net/p/wsjt/wsjtx/ci/master/tree/Transceiver/DXLabSuiteCommanderTransceiver.hpp?format=raw (its header) | 2026-12-06 |
| `qdatastream.h` | https://raw.githubusercontent.com/qt/qtbase/5.15/src/corelib/serialization/qdatastream.h (qtbase 5.15: the numeric values of `QDataStream::Version`, which decide `QColor`'s wire form) | 2026-12-06 |
| `wsjtx_3_0_2_logging_and_status_excerpts.txt` | https://github.com/WSJTX/wsjtx at tag v3.0.2 — `widgets/logqso.cpp`, `widgets/mainwindow.cpp`, `Configuration.ui`, `Configuration.cpp`, read whole and recorded as facts with line numbers (what decides whether the Log QSO window is shown; what Status's Tx Message holds; the standard messages' shapes). Authority for the logging instruction in the README and Setup pane, and for `Sources/Core/Digital/DigitalProgress.swift` | 2026-12-07 |
| `wsjtx_3_0_2_reply_excerpts.txt` | https://github.com/WSJTX/wsjtx at tag v3.0.2 — `Network/MessageClient.cpp`, `widgets/mainwindow.cpp`, `Decoder/decodedtext.cpp`, the parts a Reply goes through, recorded as facts with line numbers (what WSJT-X does with a Reply, and with a CQ from a compound call such as W1AW/5TX) | 2026-12-29 |
| `qt-datastream-format.md` | https://doc.qt.io/qt-5/datastreamformat.html, "Serializing Qt Data Types", summarised in our own words; the layouts from qtbase 5.15's own source (`qdatastream.cpp`, `qdatetime.cpp`, and for `QColor` `qcolor.cpp` and `qcolor.h`) | 2026-12-06 |
