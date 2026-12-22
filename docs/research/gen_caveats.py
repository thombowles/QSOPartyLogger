#!/usr/bin/env python3
"""Populate every bundled party's `caveats` array.

Article 2: `detail` is COPIED from the party's own notes by
`extract_caveats.items()`, never retyped. Only `kind` and `summary` below are
authored, because a classification is judgement rather than data.

The classification rule, applied to each item's full text:

  exportBlocking  the log this app writes cannot be submitted as-is
  scoreAffecting  the app's total will differ from the sponsor's
  ruleInference   the sponsor's text is ambiguous and this app inferred
  provenance      the source is stale/archived; costs the operator nothing now
  cosmetic        recorded for completeness; no scoring or export consequence

Items that only RECAP earlier ones ("(1) and (2) above are...") are dropped:
they carry no new fact, and repeating them would put the same warning on
screen twice. Where such a recap does introduce a new point, it is classified
on that point alone.

RUN THIS AFTER ANY PARTY GENERATOR. A `gen_<party>.py` rewrites its JSON file
whole and knows nothing about caveats, so it silently drops them. That is caught
rather than trusted: `CaveatRosterTests.testEveryBundledPartyWithMarkedNotesHasCaveats`
fails for any bundled party that has OPEN QUESTION / KNOWN LIMITATION prose but
no typed caveats. Re-running this script is idempotent and fixes it.

Run:  python3 docs/research/gen_caveats.py
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from extract_caveats import items  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
PARTIES = os.path.join(HERE, "..", "..", "Resources", "Parties")

# party id -> [(item index in notes, kind, summary)]
# A `None` index means the summary stands alone with no prose to copy.
KINDS = {
    "alqp": [],
    "arqp": [
        (0, "provenance", "The sponsor prints no contest hours; the window comes from the Challenge calendar."),
        (1, "scoreAffecting", "The 500-point live-streaming bonus is not applied."),
    ],
    "azqp": [
        (0, "ruleInference", "Arizona counting itself as a multiplier is inferred, and the rules are still the 2025 revision."),
    ],
    "bcqp": [
        (0, "cosmetic", "ADIF export writes “BC,<district>” in the CNTY field."),
        (1, "ruleInference", "Whether British Columbia counts as its own province multiplier is inferred — shipped as not counting."),
    ],
    "coqp": [],
    "cqp": [],
    "deqp": [
        (0, "provenance", "The sponsor prints no contest hours; the window comes from the Challenge calendar."),
        (1, "scoreAffecting", "A Delaware-to-Delaware contact is paid ten times the sponsor’s rate."),
        (2, "scoreAffecting", "Contacts on 6 m and up are paid at the HF rate."),
        (3, "scoreAffecting", "The 50-point electronic-submission bonus is not applied."),
        (4, "cosmetic", "FT8/FT4 use a Field Day exchange grammar that is not modelled."),
    ],
    "fobb": [
        (0, "ruleInference", "A log with contacts but no Bumblebees scores contacts × 3 — the printed default; the sponsor’s calculator has never been observed on that case."),
        (1, "cosmetic", "The Cabrillo CONTEST header is this app’s invention — results are self-reported totals on 3830scores.com, which the sidebar’s numbers serve."),
        (2, "cosmetic", "Between events the roster prefills the previous event’s numbers — log the number the station sends."),
        (None, "provenance", "Rules read from ars-qrp.com (fetched 2026-08-10); the page is edited in place, so re-check before each running — and ignore its stale HTML title."),
    ],
    "fqp": [
        (0, "scoreAffecting", "Maritime-mobile ITU regions are credited as DXCC countries, not as their own multiplier class."),
        (1, "ruleInference", "The out-of-state restriction is implied by the rules rather than stated."),
    ],
    "gaqp": [
        (0, "cosmetic", "The band list is inferred; multipliers count per mode, so no band list can change the score."),
        (1, "ruleInference", "No maximum for simultaneous counties is stated; the schema default of four ships."),
    ],
    "hqp": [
        (0, "provenance", "The sponsor’s stated 36 hours and its own local times disagree; the shipped window matches both."),
    ],
    "iaqp": [
        (0, "ruleInference", "Whether stations outside Iowa may work only Iowa stations is inferred; no rule says either way."),
    ],
    "idqp": [
        (0, "scoreAffecting", "QRP QSOs are worth 5 points to the sponsor and are paid the normal rate here."),
        (1, "scoreAffecting", "The dormant-county bonus is not applied."),
        (2, "ruleInference", "The sponsor’s own date block contradicts itself; three derivations agree on the shipped window."),
    ],
    # ILQP's FT4/FT8 bar is enforced since 2026-12-02 (excludedModes), which
    # closed its second scoreAffecting caveat; the open questions moved up to 1.
    # The same day the 2026 edition was adopted, which closed the open question
    # about the edition; the two inferences left are the NHQP pair.
    "ilqp": [
        (0, "scoreAffecting", "Dupes across CW and digital are not flagged."),
        (1, "ruleInference", "Whether Illinois counts itself, and whether outside stations may work only Illinois, are both inferred."),
    ],
    "in7qpne": [
        (0, "scoreAffecting", "The score here is indicative only — the four sponsors score differently. Logging and export are correct."),
        (1, "cosmetic", "Bands and modes are the union of four contests, so a QSO one member would ignore can still be logged."),
    ],
    "inqp": [],
    # Its FT4/8 Single-Op category joined 2026-12-02 as NEQP's FT8/FT4
    # competition did: a second entry with its own log and count, recorded but
    # costing the regular log nothing, so it raises no warning.
    "ksqp": [
        (0, "cosmetic", "The FT4/8 category is a separate entry with its own log and scoring, and is out of scope."),
    ],
    "kyqp": [
        (0, "scoreAffecting", "The 100-point log-submission bonus is not applied."),
        (1, "ruleInference", "County-line permission is per category in the rules and per party in this app."),
    ],
    "laqp": [
        (0, "provenance", "The 2026 date is derived — the rules still print 2025 and the sponsor’s dates page is missing."),
        (1, "scoreAffecting", "CW and digital are one mode for the sponsor and two here, which moves the score."),
    ],
    "mdc": [],
    "meqp": [
        (0, "ruleInference", "Whether Maine counts as its own state multiplier is not stated; shipped as not counting."),
    ],
    "miqp": [
        (0, "provenance", "Partial only because the 2026 rules came from an archive rather than a live page."),
    ],
    # The exportBlocking entry closed 2026-07-27: name exchanges landed
    # (forced in by the NAQP pair) and MNQP's flag is on, so the name is
    # logged and exported. The notes record the closure per Article 20.
    "mnqp": [
        (0, "provenance", "The 2026 rules were recovered from a web archive and cannot be re-fetched from the sponsor."),
    ],
    # The three NAQPs' caveats are also written by gen_naqp.py, which builds
    # notes and caveats from the same constants — these entries must match it
    # exactly, so running either generator leaves the files identical.
    "naqpcw": [
        (0, "scoreAffecting", "A Dominican Republic (HI) contact is credited as Hawaii - work both on one band and the score is one multiplier low."),
        (1, "cosmetic", "Entrants outside North America: contacts with other non-NA stations are credited here but removed by the sponsor. No effect on NA entrants."),
        (2, "cosmetic", "Log United Nations HQ as 4U1 - the checklist's '4U1/u' cannot be typed because '/' separates county lines."),
    ],
    "naqpssb": [
        (0, "scoreAffecting", "A Dominican Republic (HI) contact is credited as Hawaii - work both on one band and the score is one multiplier low."),
        (1, "cosmetic", "Entrants outside North America: contacts with other non-NA stations are credited here but removed by the sponsor. No effect on NA entrants."),
        (2, "cosmetic", "Log United Nations HQ as 4U1 - the checklist's '4U1/u' cannot be typed because '/' separates county lines."),
    ],
    "naqprtty": [
        (0, "scoreAffecting", "A Dominican Republic (HI) contact is credited as Hawaii - work both on one band and the score is one multiplier low."),
        (1, "scoreAffecting", "A station logged twice on one band with two different locations counts as two contacts - correct the first row instead."),
        (2, "ruleInference", "Single operators: contacts past your 10th operating hour are left out of the score. The rules set the limit but not what happens beyond it."),
        (3, "cosmetic", "Entrants outside North America: contacts with other non-NA stations are credited here but removed by the sponsor. No effect on NA entrants."),
        (4, "cosmetic", "Log United Nations HQ as 4U1 - the checklist's '4U1/u' cannot be typed because '/' separates county lines."),
    ],
    # The third scoreAffecting item — in-state rovers short the counties they
    # made 50 contacts from — left 2026-08-04 when `activatedCountyMultiplier`
    # landed, which also renumbered the open questions: the shipped set now
    # covers Missouri Expedition, which rule 3 does not name.
    "moqp": [
        (0, "scoreAffecting", "The 40 and 80 m daytime bonus is not applied."),
        (1, "scoreAffecting", "The 100-point electronic-submission bonus is not applied."),
        (2, "ruleInference", "An expedition is credited for the counties it activates, which rule 3 names only mobiles and portables for."),
    ],
    "msqp": [
        (0, "scoreAffecting", "Grid-square multipliers are not counted, and this is the biggest gap here."),
        (1, "scoreAffecting", "The FT4/8 exchange is a grid square, not a location."),
        (2, "scoreAffecting", "RTTY and FT4/8 are separate modes to the sponsor and one mode here."),
        (3, "scoreAffecting", "Portable and mobile stations score differently, which is not modelled."),
        (5, "ruleInference", "County lines are unmentioned in the rules; a two-county entry is refused on the reading that silence is not permission."),
    ],
    # NCQP carried three scoreAffecting caveats and now carries none. The
    # "Rarest of NC" 10× points and the 500-point sweep shipped 2026-07-28
    # (countyPointFactor and a designatedCountySweep bonus); the third, the
    # self-activation multiplier, shipped 2026-08-04. Every scoring rule of
    # this party is expressed, so it leaves the badge roster entirely.
    #
    # It stays `verified: partial` on a provenance item, which correctly
    # raises no warning (Article 3): the Cabrillo CONTEST value is the WA7BNM
    # registry's, not the committee's, whose rules omit the header.
    "ncqp": [
        (0, "provenance", "The Cabrillo CONTEST header comes from the WA7BNM registry; the sponsor's rules never state one."),
    ],
    # NDQP's FT8 bar is enforced since 2026-12-02 (excludedModes), which closed
    # its only caveat. What is left is the mode the rules do not name.
    "ndqp": [
        (0, "ruleInference", "Whether FT4 is barred with FT8 is not stated; shipped as allowed."),
    ],
    "neqp": [
        (0, "provenance", "The rules’ UTC figures and their local-time glosses are an hour apart; the sponsor’s UTC ships."),
        (1, "ruleInference", "Whether the bonus stations pay once or per QSO is ambiguous; the conservative reading ships."),
        (2, "cosmetic", "The FT8/FT4 competition is a separate contest with its own scoring, and is out of scope."),
        (3, "scoreAffecting", "Satellite QSOs are worth 4 points here and score as whichever mode they are logged under."),
        (4, "scoreAffecting", "The rare-grid bonus is not applied."),
    ],
    "newenglandqp": [
        (0, "ruleInference", "The sponsor counts 14 Canadian areas but names none of them; NF and LB ship as the split."),
    ],
    "nhqp": [
        (0, "ruleInference", "Whether NH counts itself as a multiplier, and whether outside stations may work only NH, are both inferred."),
    ],
    "njqp": [
        (0, "ruleInference", "The sponsor’s table has no DC row, so DC cannot be logged at all here."),
    ],
    "nmqp": [
        (0, "provenance", "The W1AW/5 bonus is 2026-only and must be removed when the 2027 rules are read."),
    ],
    # 2026-12-02: 33 cm and 23 cm joined, so of the sample log's microwave only
    # 10 GHz is left unloggable. The 2026 edition, banked the same day, changes
    # no encoded rule, so item 1 is no longer "the rules are the 2025 edition"
    # (provenance) but the two readings the definition infers (ruleInference).
    "nyqp": [
        (0, "cosmetic", "The sponsor’s own sample log has 10 GHz contacts, which cannot be logged here."),
        (1, "ruleInference", "Inferred: stations outside New York may work only New York stations, and 60 m is legal on the band sentence's literal reading."),
    ],
    "ohqp": [],
    # 2026-12-02: FT8 and FT4 are barred by name (excludedModes), so the
    # limitation that the app could not enforce the ban is gone, not reworded.
    "okqp": [
        (0, "cosmetic", "The sponsor wants a single free-text Cabrillo CATEGORY line; this app writes the standard split headers."),
        (1, "ruleInference", "Whether Oklahoma counts as its own state multiplier is inferred; shipped as counting."),
    ],
    "oqp": [
        (0, "scoreAffecting", "The five 10-point club stations are not modelled."),
        (1, "scoreAffecting", "The activation bonus can be over-credited, bounded at 300 points per multiplier area."),
        (2, "ruleInference", "Whether 60 m is legal is ambiguous; eight bands ship without it."),
    ],
    # Item 1 was provenance until 2026-12-02, when the banked 2026 rules named a
    # bonus station (K3ZMC) that the definition does not ship. A known bonus
    # left out moves the total, as with vaqp's, so it is scoreAffecting now.
    "paqp": [
        (0, "cosmetic", "630 m, 2200 m and anything above 23 cm are legal here but cannot be logged."),
        (1, "scoreAffecting", "The 2026 bonus station, K3ZMC (200 points a QSO), is not shipped, and the definition is built from the 2025 rules."),
    ],
    "qcqp": [
        (0, "scoreAffecting", "The mobile activation bonus can be over-credited when one station is worked on three bands."),
        (1, "ruleInference", "Whether 60 m is legal is ambiguous; seven bands ship without it."),
    ],
    # The activation multiplier landed 2026-08-04, which removed the party's
    # only scoreAffecting item and de-badged it. What is left is one item
    # carrying two inferences: the county-line default, and the additive
    # reading of 9.2.2's numbered list.
    "scqp": [
        (0, "ruleInference", "An activated county that was also worked counts twice, and the county-line cap is this app’s default of four."),
    ],
    "sdqp": [
        (0, "ruleInference", "Whether South Dakota counts itself, and whether outside stations may work only SD, are both inferred."),
    ],
    # 7QP's WSJT bar is enforced since 2026-12-02 (excludedModes), which closed
    # its cosmetic caveat; the counties question moved up to item 0.
    "sevenqp": [
        (0, "ruleInference", "No maximum for simultaneous counties is stated; the schema default of four ships."),
    ],
    "skeeter": [
        (0, "ruleInference", "A Mixed entry working one station on CW and SSB of the same band is credited twice — the sponsor names only bands."),
        (1, "cosmetic", "The Cabrillo CONTEST header is this app’s invention; the sponsor accepts email summaries only, and the sidebar carries every number the summary wants."),
        (2, "ruleInference", "“QRP station” is read as at most 5 W CW / 10 W phone, the event’s own power limits."),
        (3, "ruleInference", "A blank Skeeter-number field scores as a QRO station — the rate the rules allow for a station of unknown power."),
        (4, "ruleInference", "A callsign’s blackjack digit is its first digit (0 worth 10); list the qualifying calls in your summary email yourself."),
        (None, "provenance", "Rules read from W2LJ’s blog page (2026-08-04); the qsl.net page still carried 2025. Re-check on the eve — the bonus gimmick can change yearly."),
    ],
    # Written by gen_cwt.py too, from the same constants.
    "cwt": [
        (0, "scoreAffecting", "A station logged twice on one band with two different exchanges counts as two contacts - correct the first row instead."),
        (1, "cosmetic", "Only the standing Wednesday and Thursday sessions are known. The Academy class and the SO2R and Remote boxes are 3830 form choices."),
        (2, "cosmetic", "A bare Russian prefix (UA, R9) is refused - the DXCC list prints Russia's by call area. Type UA3, UA9 or DX; nothing counts the element."),
    ],
    # Written by gen_mst.py too, from the same constant.
    "mst": [
        (0, "cosmetic", "Only the standing Monday and Tuesday sessions are known. The 20-25 WPM band and the 5 W request on 7030 kHz are yours to keep."),
        (1, "cosmetic", "Names are prefilled from the CWT's call history file - the MST has none of its own upstream. A hint only: log the name you copy."),
    ],
    # Written by gen_sst.py too, from the same constants - these entries
    # must match it exactly, so running either leaves the file identical.
    "sst": [
        (0, "scoreAffecting", "Log Alaska and Hawaii the same way every time - mixing AK or HI with DX on one band counts the same place twice."),
        (1, "cosmetic", "Newfoundland is NF and Labrador is LB, from the sponsor's own table; NL is refused so the multiplier is not lost silently."),
        (2, "cosmetic", "Only the standing Monday and Friday sessions are known - the sponsor announces moved sessions on its page. The 20 WPM limit is yours to keep."),
    ],
    # Written by gen_wrt.py too, from the same constants - these entries
    # must match it exactly, so running either leaves the file identical.
    "wrt": [
        (0, "ruleInference", "The rules page names no dupe rule; read as once per band, as the CWT it follows, the NAQP it suggests and the sponsor's own N1MM module all count."),
        (1, "ruleInference", "A VE station's 'State' is read as its province - Canada has no states, and the call history file shows the provinces sent."),
        (2, "scoreAffecting", "A station logged twice on one band with two different exchanges counts as two contacts - correct the first row instead."),
        (3, "cosmetic", "Only the standing Friday 0145Z session is known. Setup offers High power, which this contest does not have - choose Low (100 W) or QRP (5 W)."),
        (4, "cosmetic", "A DX prefix must be in the DXCC list's own form - UA, R9, PY2 and YV5 are refused; type UA3, PY, YV or DX. Nothing counts the element."),
    ],
    "tnqp": [
        (0, "provenance", "Built from the 2025 rules; the 2026 edition is only partly re-read, and its K4TCG bonus wording differs."),
    ],
    "tqp": [],
    # The third item — in-state rovers short the county they work ten stations
    # from — left 2026-08-04, when `activatedCountyMultiplier` landed.
    "vaqp": [
        (0, "scoreAffecting", "Contacts with Virginia mobiles, expeditions and rovers are worth 3 points and are paid 1 or 2 here."),
        (1, "scoreAffecting", "The bonus stations are not shipped; confirm the list before submitting."),
    ],
    # The power multiplier's caveat is gone as of 2026-07-28: x1.5 is applied,
    # so the score is no longer a floor. What replaces it is narrower and
    # inferred -- where the W1AW/1 bonus points enter the formula.
    "vtqp": [
        (0, "scoreAffecting", "The W1AW/1 bonus is credited to Vermont entrants, who the sponsor says get nothing."),
        (1, "scoreAffecting", "RTTY and FT8 are one mode here and two for the sponsor."),
        (2, "cosmetic", "30, 17 and 12 m ship as fully valid although the sponsor allows them for FT8/FT4 only."),
        (3, "scoreAffecting", "Club-station and grid-square multipliers are missing entirely; add both by hand."),
        (4, "ruleInference", "The W1AW/1 bonus is added after the power multiplier; the sponsor never says where it belongs."),
        (5, "ruleInference", "Whether Vermont counts itself, and whether 60 m is legal, are both inferred."),
    ],
    # The colliding-prefix caveat left 2026-08-01, when the DXCC entity table
    # landed: a prefix that equals a state or province code is decided by the
    # callsign now, so the 10-DXCC allowance is reachable in full.
    "warun": [],
    # The power multiplier's caveat is gone as of 2026-07-28: x1.5 is applied,
    # so the score is no longer a floor. Only the two bonus rules remain.
    "wiqp": [
        (0, "scoreAffecting", "The 500-point county bonus is credited for your home county too; subtract it."),
        (1, "scoreAffecting", "The W9FK bonus is credited above 50 MHz, where the sponsor pays nothing; subtract it."),
        # Item 2 is the OPEN QUESTIONS recap of items 0 and 1. Its one extra
        # sentence, that 33 cm and 23 cm could not be logged, went 2026-12-02
        # when the two bands joined this party's list.
    ],
}

VALID_KINDS = {"exportBlocking", "scoreAffecting", "ruleInference", "provenance", "cosmetic"}


def main():
    files = sorted(f for f in os.listdir(PARTIES) if f.endswith(".json"))
    assert len(files) == 55, f"expected 55 bundled parties, found {len(files)}"

    unclassified = []
    badge_count = 0
    total = 0

    for name in files:
        path = os.path.join(PARTIES, name)
        with open(path) as f:
            party = json.load(f)
        pid = party["id"]

        if pid not in KINDS:
            unclassified.append(pid)
            continue

        bodies = {i: body for _, i, _, body in items(party.get("notes"))}
        caveats = []
        for index, kind, summary in KINDS[pid]:
            assert kind in VALID_KINDS, f"{pid}: bad kind {kind!r}"
            caveat = {"kind": kind, "summary": summary}
            if index is not None:
                assert index in bodies, f"{pid}: no item [{index}] in notes"
                # Article 2 -- the prose is copied, never retyped.
                caveat["detail"] = bodies[index]
            caveats.append(caveat)

        total += len(caveats)
        if any(c["kind"] in ("exportBlocking", "scoreAffecting") for c in caveats):
            badge_count += 1

        if caveats:
            party["caveats"] = caveats
        else:
            party.pop("caveats", None)

        with open(path, "w") as f:
            json.dump(party, f, indent=2, ensure_ascii=False)
            f.write("\n")

    assert not unclassified, f"unclassified parties: {unclassified}"
    print(f"{total} caveats across {len(files)} parties")
    print(f"{badge_count} parties raise a warning (was 39 under verified: partial)")


if __name__ == "__main__":
    main()
