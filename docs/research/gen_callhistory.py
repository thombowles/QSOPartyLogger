#!/usr/bin/env python3
"""Generate `callHistory` blocks for the bundled parties from the N1MM
call history file listing (constitution Article 2: the mapping is derived
from the site's own inventory and verified against the files' own
`# QSOPARTY` declarations, never hand-typed).

Two phases:

  --fetch   Scrape the listing (11 pages as of 2026-07-28) into
            n1mm_callhistory_inventory.json, then download each mapped
            party's newest file and record its `#` comment tokens and
            `!!Order!!` line into n1mm_callhistory_verify.json.
            Network. Re-run before a new season.

  --fetch-party <id> [<id> ...]
            The same, for the named parties only: scrape the listing,
            add the party's files to the banked inventory, download the
            newest and record it. For adding one party without
            re-banking the other forty-odd (Article 9). Network.

  (default) Read the two banked files, assert the roster, and patch
            Resources/Parties/*.json with `callHistory` blocks.
            Offline; deterministic from the banked data.

RUN THE DEFAULT PHASE AFTER ANY PARTY GENERATOR, exactly as with
gen_caveats.py. A `gen_<party>.py` rewrites its JSON file whole and knows
nothing about `callHistory`, so it silently drops the block. That is caught
rather than trusted — `CallHistorySourceTests.testExactlyThreePartiesHaveNoCallHistoryFile`
fails, naming the party as a fourth file-less one — and re-running this is
idempotent and fixes it.

Provenance: docs/research/n1mm_callhistory.md.
"""

import json
import re
import sys
import time
from pathlib import Path

HERE = Path(__file__).parent
PARTIES = HERE.parent.parent / "Resources" / "Parties"
INVENTORY = HERE / "n1mm_callhistory_inventory.json"
VERIFY = HERE / "n1mm_callhistory_verify.json"

BASE = "https://n1mmwp.hamdocs.com"
USER_AGENT = "QSOPartyLogger-research/1.0"
LISTING = BASE + "/mmfiles/categories/callhistory/"

# Parties served by one combined file for the shared May weekend. The file's
# own header declares every one of these tokens ("There will be only one file
# for all, in 2026").
COMBINED_PREFIX = "QSOP_IN7QPNE_DE"
COMBINED_TOKENS = {
    "inqp": "QSOPARTY IN",
    "sevenqp": "QSOPARTY 7QP",
    "newenglandqp": "QSOPARTY NEWE",
    "deqp": "QSOPARTY DE",
    "in7qpne": "QSOPARTY IN7QPNE",
}

# The NAQPs are N1MM contest modules, not QSOPARTY sub-states; their files
# carry the module name as a bare comment.
NAQP = {"naqpcw": ("NAQPCW", "NAQPCW"), "naqpssb": ("NAQPSSB", "NAQPSSB"),
        "naqprtty": ("NAQPRTTY", "NAQPRTTY")}

# The standing weekly CW contests are N1MM contest modules too (a built-in
# log type or the sponsor's User Defined Contest); their files carry the
# module name as a bare comment. Verified per party with --fetch-party.
#
# cwt: the CWOPS_nnnn.txt series (CWOPS_4047.txt on 2026-12-04; -BBB and
# -CCC interim copies share the prefix and lose to the newest by date). Its
# Exch1 column is what the station sends: a member number, or a state,
# province or prefix - the location slot takes either.
#
# mst: BORROWS THE CWT'S FILE, FOR ITS NAMES (KE5CW, 2026-12-07). The MST's
# own file - ICWC-MST-055.txt, listed 2026-07-27 (banked inventory) - is
# gone: on 2026-12-07 the listing holds no ICWC or MST file under any name
# and the old pages answer 404. It was never downloaded, so its comment
# token is unknown. The MST exchanges a name and a number and no location,
# so only the Name column is read; the CWOPS file's number-or-place column
# is ignored. If an ICWC-MST file returns, map `mst` to it here and verify
# it with --fetch-party.
#
# wrt: the WRT-nnn.txt series (WRT-075.txt, listed 2026-10-29), maintained
# with the organizers' data ("Thanks WV4P/NJ4P for updated data"). Its Exch1
# column is the state, province or DX prefix the station sends.
WEEKLY = {
    "cwt": ("CWOPS", "CWOPS"),
    "mst": ("CWOPS", "CWOPS"),
    "sst": ("K1USNSST", "K1USNSST"),
    "wrt": ("WRT", "WRT"),
}

# Verified against the full inventory 2026-07-28: no call history file exists
# for these parties under any name (no QSOP_AZ, QSOP_MD/MDC, QSOP_VT).
EXPECTED_UNMAPPED = {"azqp", "mdc", "vtqp"}

# Parties whose prefill comes from a sponsor page, not the N1MM listing
# (CallHistorySource.kind other than n1mm). The Skeeter Hunt has no N1MM
# file under any name (same inventory sweep, re-checked 2026-08-04); its
# roster is a Google Sheet whose id changes yearly, discovered at use time
# from the blog page below. The app does the discovery and conversion; this
# script only pins the exact block so a party-generator rerun cannot drop
# or drift it.
ROSTER_BLOCKS = {
    "skeeter": {
        "kind": "w2ljRosterPage",
        # HTTPS, not the http:// the sponsor links: ATS refuses plain HTTP,
        # so the http form fails before a request is ever made.
        "pageURL": "https://w2lj.blogspot.com/p/njqrp-skeeter-hunt.html",
        "filePrefix": "SKEETER",
        "token": "SKEETER ROSTER",
    },
    # FOBB likewise has no N1MM file under any name (inventory grep
    # 2026-08-10), and its roster is the sponsor's own self-serve number
    # report — one HTML table at a URL that does not change, so there is no
    # discovery hop to make. Numbers are reissued per event, so the app
    # re-fetches on the daily clock.
    "fobb": {
        "kind": "arsFobbRoster",
        "pageURL": "https://ars-qrp.com/FOBB/Process_Get_All_By_Number.php",
        "filePrefix": "FOBB",
        "token": "FOBB ROSTER",
    },
}


def bundled_parties():
    out = {}
    for f in sorted(PARTIES.glob("*.json")):
        with open(f) as fh:
            out[f.stem] = json.load(fh)
    return out


def mapping_for(pid: str, party: dict):
    """(filePrefix, token) for a party's N1MM listing file, or None when no
    such file is expected — including the roster-page parties, whose blocks
    are pinned separately."""
    if pid in EXPECTED_UNMAPPED or pid in ROSTER_BLOCKS:
        return None
    if pid in COMBINED_TOKENS:
        return (COMBINED_PREFIX, COMBINED_TOKENS[pid])
    if pid in NAQP:
        return NAQP[pid]
    if pid in WEEKLY:
        return WEEKLY[pid]
    state = party["homeState"]
    return (f"QSOP_{state}", f"QSOPARTY {state}")


def matches(filename: str, prefix: str) -> bool:
    """The app's rule, mirrored: prefix followed by a separator, so QSOP_NE
    cannot claim QSOP_NEWE and QSOP_IN cannot claim QSOP_IN7QPNE_DE."""
    up, pre = filename.upper(), prefix.upper()
    return any(up.startswith(pre + sep) for sep in "-_.")


def newest(inventory, prefix):
    """Newest inventory entry for a prefix: by listed date, then by listing
    position (the listing was scraped sort=newest)."""
    cands = [
        (e["date"], -i, e)
        for i, e in enumerate(inventory)
        if matches(e["title"], prefix)
    ]
    return max(cands)[2] if cands else None


# --- fetch phase -----------------------------------------------------------

def scrape_listing():
    import urllib.error
    import urllib.request

    def get(url):
        req = urllib.request.Request(
            url, headers={"User-Agent": USER_AGENT}
        )
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.read().decode("utf-8", "replace")

    entries, page = [], 1
    while True:
        url = (
            f"{LISTING}?view=list&sort=newest"
            if page == 1
            else f"{LISTING}page/{page}/?view=list&sort=newest"
        )
        try:
            html = get(url)
        except urllib.error.HTTPError as e:
            if e.code == 404:  # one page past the end
                break
            raise
        found = re.findall(
            r'<a href="(https://n1mmwp\.hamdocs\.com/mmfiles/[^"]+)">\s*'
            r'<span class="cmdm-list-item-title">([^<]+)</span>\s*</a>\s*'
            r'<div class="cmdm-list-item-desc">\s*([^<]*?)\s*</div>',
            html,
        )
        if not found:
            break
        entries.extend(
            {"pageURL": u, "title": t, "date": d} for u, t, d in found
        )
        print(f"page {page}: {len(found)}")
        page += 1
        time.sleep(1)
    return entries


def fetch_inventory():
    entries = scrape_listing()
    assert len(entries) > 400, f"suspiciously small inventory: {len(entries)}"
    with open(INVENTORY, "w") as f:
        json.dump(entries, f, indent=1)
    return entries


def download_file(page_url):
    import http.cookiejar
    import urllib.request

    cj = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(
        urllib.request.HTTPCookieProcessor(cj)
    )
    opener.addheaders = [("User-Agent", USER_AGENT)]
    html = opener.open(page_url, timeout=30).read().decode("utf-8", "replace")
    action = re.search(
        r'class="CMDM-downloadForm" action="([^"]+)"', html
    ).group(1)
    nonce = re.search(r'name="cmdm_nonce" value="([^"]+)"', html).group(1)
    fid = re.search(r'name="id" value="([^"]+)"', html).group(1)
    req = urllib.request.Request(
        action,
        data=f"cmdm_nonce={nonce}&id={fid}".encode(),
        headers={"Referer": page_url, "User-Agent": USER_AGENT},
    )
    return opener.open(req, timeout=60).read()


def verify_entry(prefix, token, entry, body):
    """The banked record of one downloaded file: what it is, and whether
    it declares the token the app will demand of it."""
    text = body.decode("utf-8", "replace")
    # The app's rule, mirrored: a token matches when some comment line,
    # uppercased with all whitespace removed, equals it. Whitespace-blind
    # because QSOP_OH-2025-003.txt writes "# QSO PARTY OH" where every
    # sibling writes "# QSOPARTY XX".
    squeeze = lambda s: "".join(s.upper().split())
    matched = next(
        (line.strip() for line in text.splitlines()
         if line.startswith("#")
         and squeeze(line.lstrip("#")) == squeeze(token)),
        None,
    )
    order = next(
        (l.strip() for l in text.splitlines()
         if l.strip().upper().startswith("!!ORDER!!")),
        None,
    )
    return {
        "filePrefix": prefix,
        "token": token,
        "resolvedFile": entry["title"],
        "pageURL": entry["pageURL"],
        "listedDate": entry["date"],
        "bytes": len(body),
        "orderLine": order,
        "matchedComment": matched,
        "tokenVerified": matched is not None,
    }


def fetch_party(pids):
    """Bank the named parties' files without touching anyone else's
    record: the listing's entries for each party's prefix join the
    inventory (newest first, as the listing is scraped), and the newest
    is downloaded and verified."""
    parties = bundled_parties()
    inventory = json.load(open(INVENTORY))
    verify = json.load(open(VERIFY))
    listing = scrape_listing()
    for pid in pids:
        assert pid in parties, f"{pid} is not a bundled party"
        m = mapping_for(pid, parties[pid])
        assert m, f"{pid} has no N1MM listing mapping"
        prefix, token = m
        known = {e["pageURL"] for e in inventory}
        fresh = [e for e in listing
                 if matches(e["title"], prefix) and e["pageURL"] not in known]
        inventory = fresh + inventory
        entry = newest(inventory, prefix)
        assert entry, f"{pid}: no listing file matches {prefix}"
        print(f"{pid}: downloading {entry['title']}")
        verify[pid] = verify_entry(prefix, token, entry, download_file(entry["pageURL"]))
        time.sleep(1)
    with open(INVENTORY, "w") as f:
        json.dump(inventory, f, indent=1)
    with open(VERIFY, "w") as f:
        json.dump(verify, f, indent=1, sort_keys=True)


def fetch_verify(inventory):
    parties = bundled_parties()
    verify, seen_pages = {}, {}
    for pid, party in sorted(parties.items()):
        m = mapping_for(pid, party)
        if not m:
            continue
        prefix, token = m
        entry = newest(inventory, prefix)
        assert entry, f"{pid}: no inventory file matches {prefix}"
        if entry["pageURL"] in seen_pages:
            body = seen_pages[entry["pageURL"]]
        else:
            print(f"{pid}: downloading {entry['title']}")
            body = download_file(entry["pageURL"])
            seen_pages[entry["pageURL"]] = body
            time.sleep(1)
        verify[pid] = verify_entry(prefix, token, entry, body)
    with open(VERIFY, "w") as f:
        json.dump(verify, f, indent=1, sort_keys=True)
    return verify


# --- patch phase -----------------------------------------------------------

def patch():
    inventory = json.load(open(INVENTORY))
    verify = json.load(open(VERIFY))
    parties = bundled_parties()

    mapped = {p for p in parties if mapping_for(p, parties[p])}
    unmapped = set(parties) - mapped - set(ROSTER_BLOCKS)
    assert unmapped == EXPECTED_UNMAPPED, (
        f"unmapped drifted: {sorted(unmapped)}"
    )
    assert len(mapped) == (
        len(parties) - len(EXPECTED_UNMAPPED) - len(ROSTER_BLOCKS)
    ), (
        f"expected {len(parties) - len(EXPECTED_UNMAPPED) - len(ROSTER_BLOCKS)} "
        f"mapped, got {len(mapped)}"
    )
    assert set(verify) == mapped, "verify file out of step with the catalog"

    for pid in sorted(ROSTER_BLOCKS):
        assert pid in parties, f"{pid} has a roster block but is not bundled"
        block = ROSTER_BLOCKS[pid]
        path = PARTIES / f"{pid}.json"
        data = json.load(open(path))
        if data.get("callHistory") != block:
            data["callHistory"] = block
            with open(path, "w") as f:
                json.dump(data, f, indent=2, ensure_ascii=False)
                f.write("\n")
            print(f"patched {pid}: {block}")

    for pid in sorted(mapped):
        prefix, token = mapping_for(pid, parties[pid])
        v = verify[pid]
        assert v["filePrefix"] == prefix, f"{pid}: banked prefix drifted"
        assert newest(inventory, prefix), f"{pid}: no file matches {prefix}"
        assert v["tokenVerified"], (
            f"{pid}: {v['resolvedFile']} does not declare '{token}' — "
            "re-run --fetch and inspect before shipping a token the app "
            "will reject good files over"
        )
        block = {"filePrefix": prefix, "token": token}

        path = PARTIES / f"{pid}.json"
        data = json.load(open(path))
        if data.get("callHistory") == block:
            continue
        data["callHistory"] = block
        with open(path, "w") as f:
            json.dump(data, f, indent=2, ensure_ascii=False)
            f.write("\n")
        print(f"patched {pid}: {block}")

    print(f"OK: {len(mapped)} parties mapped, "
          f"{sorted(ROSTER_BLOCKS)} on sponsor rosters, "
          f"{sorted(EXPECTED_UNMAPPED)} verified file-less")


if __name__ == "__main__":
    if "--fetch-party" in sys.argv:
        fetch_party(sys.argv[sys.argv.index("--fetch-party") + 1:])
    elif "--fetch" in sys.argv:
        inv = fetch_inventory()
        fetch_verify(inv)
    patch()
