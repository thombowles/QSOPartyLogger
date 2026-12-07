"""The N1MM call history file a contest that is its own exchange spec reads.

Shared by the contest generators (gen_arrl10m.py, gen_arrl160.py, gen_arrldx.py,
gen_arrlss.py, gen_wfd.py, gen_arrlfd.py). The facts are banked in
n1mm_contest_callhistory_verify.json - what the listing and each file showed
on the day it was read - and nothing about a file is typed into a generator:
a generator names the columns it maps, and this module refuses a mapping the
banked record does not bear out.

Hint data only (Constitution, Article 1): the block written here tells the app
which file to download and which column holds which piece of the exchange.
Nothing from the file reaches scoring, and the app offers a value only where
the contest's own validator takes it.
"""

import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
BANK = os.path.join(HERE, "n1mm_contest_callhistory_verify.json")
SEPARATORS = "-_."            # CallHistorySource.claims(fileNamed:)


def _bank():
    with open(BANK, encoding="utf-8") as f:
        return json.load(f)


def _columns(order_line):
    parts = [p.strip() for p in order_line.split(",")]
    assert parts[0].lower() == "!!order!!", order_line
    return [p.lower() for p in parts[1:] if p]


def source(contest_id, fields, exchange):
    """The `sources.callHistory` block for `contest_id`.

    `fields` maps an exchange element id to the file's column names that
    carry it, in trust order. `exchange` is the contest's exchange as the
    generator is about to write it. Asserted before anything is returned:
    the banked file declares the contest's token, its name is one the prefix
    claims, every mapped column is one its !!Order!! lines declare and the
    bank tallied, and every mapped element exists and says it may be offered
    from a call history file.
    """
    bank = _bank()
    assert contest_id not in bank["noFile"], f"{contest_id}: the bank records no file for it"
    rec = bank["contests"][contest_id]
    prefix, token, name = rec["filePrefix"], rec["token"], rec["resolvedFile"]
    assert rec["tokenVerified"] and token in rec["declares"], f"{contest_id}: {name} does not declare {token}"
    assert name.upper().startswith(prefix.upper()) and name[len(prefix)] in SEPARATORS, \
        f"{contest_id}: {prefix} does not claim {name}"
    assert rec["records"] > 0 and rec["orderLines"], contest_id

    declared = set()
    for line in rec["orderLines"]:
        columns = _columns(line)
        assert columns[0] == "call", line
        declared.update(columns)
    tallied = {c.lower() for c in rec["columns"]}
    by_id = {e["id"]: e for e in exchange}
    assert fields, contest_id
    for element, names in fields.items():
        assert element in by_id, f"{contest_id}: no exchange element '{element}'"
        assert "callHistory" in by_id[element].get("prefill", []), \
            f"{contest_id}: element '{element}' does not say it may be offered from a call history file"
        assert names, element
        for column in names:
            assert column.lower() in declared, f"{contest_id}: {name} declares no column '{column}'"
            assert column.lower() in tallied, f"{contest_id}: the bank has no tally of column '{column}'"
    return {"filePrefix": prefix, "token": token, "fields": {k: list(v) for k, v in fields.items()}}


def absent(contest_id):
    """Asserts the bank records that `contest_id` has no file upstream, and
    returns the banked sentence saying so."""
    bank = _bank()
    assert contest_id not in bank["contests"], f"{contest_id}: the bank records a file for it"
    return bank["noFile"][contest_id]


def describe(contest_id):
    """One line for a generator's closing print."""
    rec = _bank()["contests"][contest_id]
    return f"call history {rec['resolvedFile']} (listed {rec['listedDate']}, {rec['records']} stations)"
