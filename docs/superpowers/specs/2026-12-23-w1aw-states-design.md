# W1AW states worked and needed — design

2026-12-23. Status: built for Tom to try; not yet approved by him.

**Intent.** Tom asked: "for the special event log, tell me which states i've
worked so I can get the W1AW on WAS 250." ARRL has all fifty W1AW/portable
stations on the air until 2359 UTC December 31, so the list has to be in front
of him while he operates.

**What it does.** A special event log with a W1AW/portable contact in it gains a
W1AW STATES section in the sidebar: count of 50, needed states by call district,
worked states. Contest Setup gains one row for states worked in other logs.

**Approaches.**

1. *A section in the event log's sidebar, read from the calls* — chosen. No new
   log type; his log for the hunt already is a special event log.
2. *A WAS-250 hunting contest with states as multipliers.* It would colour the
   band map as well, but he would have to move a log he is already using, and it
   is dead on January 1.
3. *Reading every log in the folder.* His January and February contacts are in
   RUMlogNG, not in this app's logs, so it would still miss them. A typed row
   covers both.

**Rules.** In `docs/research/specialevent/SOURCES.md` section 3. The call
outranks the State field; a contact whose state cannot be read is reported, not
guessed.

**Not done.** LoTW confirmations; marking needed W1AW stations on the band map;
the affiliated-club and Triple Play endorsements.

**My calls, for Tom to overturn.** Headquarters W1AW does not count for
Connecticut. The section never shows in a log operated as W1AW. The Setup row
goes away in 2027 unless the log uses it.
