#!/usr/bin/env python3
"""Bank the owner's-manual passages RTTY on the Elecraft radios and the QMX
rests on: what the displayed frequency means in each data mode, the audio
connections, and the radio's own text decode.

Article 2 — never hand-type data that exists in a file. Every line of the
`*_excerpts.txt` files this writes is sliced out of `pdftotext -layout`
output, and each slice is asserted against a fingerprint, so the script
fails loudly rather than banking the wrong passage.

Usage, from anywhere, with a directory holding the five extracted texts:

    pdftotext -layout "E740107 K3 Owner's man D10.pdf"    k3_owners_d10.txt
    pdftotext -layout "K3S Owner's man A1.pdf"            k3s_owners_a1.txt
    pdftotext -layout "KX2 owner's man B2.pdf"            kx2_owners_b2.txt
    pdftotext -layout "E740163 KX3 Owner's man Rev C5.pdf" kx3_owners_c5.txt
    pdftotext -layout operation_1_04_004.pdf              qmx_operation_1_04_004.txt
    python3 -I gen_rtty_manual_excerpts.py --source-dir <dir> --out-dir .
"""

from __future__ import annotations

import argparse
import pathlib
import sys

FETCHED = "2026-12-17"

# name: (source text, output file, title, url, pdf bytes, ranges)
# range: (first_line, last_line, note, fingerprint that must appear in it)
MANUALS = {
    "k3": (
        "k3_owners_d10.txt", "k3_owners_d10_data_excerpts.txt",
        "Elecraft K3 Owner's Manual, Revision D10",
        "https://ftp.elecraft.com/K3/Manuals%20Downloads/"
        "E740107%20K3%20Owner's%20man%20D10.pdf", 4103324,
        [
            (914, 962, "LINE IN and LINE OUT — the sound-card connections",
             "transformer-isolated"),
            (1540, 1680, "Data Modes — connections, DATA A / AFSK A / FSK D / "
             "PSK D, what the VFO shows, the dual-tone filter, FSK polarity",
             "RTTY mark frequency"),
            (1681, 1780, "Text Decode And Display, and CW-to-DATA",
             "The K3 can decode CW, PSK31 and RTTY"),
        ],
    ),
    "k3s": (
        "k3s_owners_a1.txt", "k3s_owners_a1_data_excerpts.txt",
        "Elecraft K3S Owner's Manual, Revision A1 (May 26, 2015)",
        "https://ftp.elecraft.com/K3S/Manuals%20Downloads/"
        "K3S%20Owner's%20man%20A1.pdf", 5530524,
        [
            (774, 806, "USB Port (Control and Audio) — the built-in sound card",
             "built-in USB sound card"),
            (953, 1004, "LINE IN and LINE OUT, and how they relate to USB audio",
             "line input will override the USB"),
            (1580, 1690, "Data Modes — connections, sub-modes, what the VFO shows",
             "RTTY mark frequency"),
            (1688, 1810, "Text Decode And Display, and CW-to-DATA",
             "DATA Text Decode Setup"),
        ],
    ),
    "kx2": (
        "kx2_owners_b2.txt", "kx2_owners_b2_data_excerpts.txt",
        "Elecraft KX2 Owner's Manual, Revision B2",
        "https://ftp.elecraft.com/KX2/Manuals%20Downloads/"
        "KX2%20owner's%20man%20B2.pdf", 3450977,
        [
            (901, 986, "Data Modes — FSK D, PSK D, DATA A and AFSK A",
             "mark frequency. Lower sideband is the default"),
            (1459, 1461, "MENU:ALT MD — the data sub-modes' sidebands",
             "FSK D use LSB"),
            (1655, 1657, "MENU:PITCH — the FSK D mark tone",
             "the mark tone is 915 Hz (fixed)"),
            (1797, 1803, "MENU:VOX MD — VOX and PTT in the audio data modes",
             "VOX starts transmit when a computer connected to the mic jack"),
            (2097, 2099, "Alert — audio data modes take their audio at the "
             "MIC jack", "CONNECT DATA IN TO MIC JACK"),
        ],
    ),
    "kx3": (
        "kx3_owners_c5.txt", "kx3_owners_c5_data_excerpts.txt",
        "Elecraft KX3 Owner's Manual, Revision C5",
        "https://ftp.elecraft.com/KX3/Manuals%20Downloads/"
        "E740163%20KX3%20Owner's%20man%20Rev%20C5.pdf", 3620054,
        [
            (883, 964, "Data Modes and Text Decode And Display",
             "the mark frequency. Lower sideband is the default"),
            (711, 715, "PITCH — the mark pitch is shown in some data modes",
             "or center pitch is shown in some data modes"),
        ],
    ),
    "qmx": (
        "qmx_operation_1_04_004.txt", "qmx_operation_1_04_004_digi_excerpts.txt",
        "QRP Labs QMX operating manual, firmware 1_04_004",
        "https://www.qrp-labs.com/images/qmx/manuals/operation_1_04_004.pdf",
        4696798,
        [
            (349, 358, "The USB connection — a sound card and a serial port",
             "USB sound card"),
            (1515, 1617, "Digi menu — VOX, the rise and fall thresholds, minimum "
             "cycles and samples (100 measurements a second), discard, TX shift",
             "there will be 100 measurements"),
            (1618, 1632, "Digi interface menu — Sideband",
             "demodulation sideband in DiGi mode"),
            (1660, 1679, "SSB menu — Input: the SSB exciter's audio source",
             "The QMX built-in USB soundcard receiving audio"),
            (2696, 2705, "Display — the mode characters, D for Digi mode",
             "D: Digi mode"),
            (3030, 3037, "IQ Mode — not for Digi mode programs",
             "IQ Mode is not suitable"),
            (3104, 3106, "The USB sound card's format",
             "24-bit Stereo 48ksps USB sound card"),
            (5213, 5231, "Input Analysis — 10 ms per row, 100 frequency "
             "measurements a second, and a tone change seen",
             "100 frequency measurements"),
            (3890, 3910, "Digital modes — which mode for FSK signals",
             "be sure to"),
            (4074, 4084, "The radio must be in DIGI mode to transmit",
             "must be put into DIGI mode"),
        ],
    ),
}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source-dir", type=pathlib.Path, required=True)
    parser.add_argument("--out-dir", type=pathlib.Path, required=True)
    args = parser.parse_args()

    for name, (source, out, title, url, size, ranges) in MANUALS.items():
        path = args.source_dir / source
        if not path.exists():
            path = args.source_dir / name / source
        # Bytes, split on LF only: the line numbers are the ones `sed -n` and
        # `grep -n` give. Text mode would also split on the lone CRs pdftotext
        # leaves, and splitlines() on form feeds.
        lines = path.read_bytes().decode("utf-8", errors="replace").split("\n")
        parts = [
            f"{title} — the passages RTTY rests on",
            "=" * 78,
            "",
            f"Source: {url}",
            f"Fetched {FETCHED}; {size}-byte PDF; extracted with "
            "`pdftotext -layout`;",
            "sliced by gen_rtty_manual_excerpts.py (line numbers are the "
            "extracted text's).",
            "",
        ]
        for first, last, note, fingerprint in ranges:
            chunk = lines[first - 1:last]
            text = "\n".join(chunk)
            assert fingerprint in text, (name, first, last, fingerprint)
            parts += [f"---- lines {first}-{last}: {note} ----", ""]
            parts += [line.replace("\f", "").replace("\r", " ").rstrip() for line in chunk]
            parts += [""]
        (args.out_dir / out).write_text("\n".join(parts) + "\n")
        print(out, sum(last - first + 1 for first, last, _, _ in ranges), "lines")
    return 0


if __name__ == "__main__":
    sys.exit(main())
