"""
Context menu test: the marks of an enemy (sniper, shotgun) only on the players of the other side. SD without a match
(few rows: the scoreboard of the ESC menu is not scrolled), 3 bots, in the ready-up the human (allies) clicks the players
in the scoreboard of the ESC menu:

  1. an enemy (tc-b1): the marks are there; a mate (tc-a2): not there; a team has one sniper and one shotgun: the
     sniper of tc-b1 moves to tc-b5 when he is marked, tc-b1 then gets the shotgun (screenshots TAB and ESC menu)
  2. a second game client without a match login, before it joins a side (group "noteam", for CoD2x an enemy of both
     sides): not there; a bot of the other side sends the response of a mark on him (a client can send any response):
     he gets no mark; the bot (no RCON login) sends the responses of kick and ban on him: he stays
  3. a bot in the spectators (tc-b5): not there
  4. the second client as a streamer: not there
  Not tested: the groups "connecting" (a player that loads the map) and "nomod" (a player without the mod)

Usage (64-bit Python, a debug build of CoD2x in D:/CoD2x or $COD2X):
  python tests/test_context_menu.py [--keep]
Exit code 0 = all checks passed, 1 = a check failed, 2 = the game crashed. Results in tests/results/context_menu.
"""

import argparse
import sys
import time

sys.dont_write_bytecode = True
import zpamtest  # noqa: E402
from zpamtest import wait_until  # noqa: E402

MARKS = ("sniper", "shotgun")
BOTS = ("tc-a2", "tc-b1", "tc-b5")      # a mate, an enemy, an enemy that becomes a spectator


def check_marks(s, login, expected, what):
    """The human opens the context menu of the player: the marks are there (expected) or not."""
    items = s.scoreboard_open_context(login)
    shown = [k for k in MARKS if k in items and items[k]["state"] != "h"]
    s.check(bool(shown) == expected and (not expected or len(shown) == 2),
            "%s: the marks %s (%s)" % (what, "are there" if expected else "are not there", [k for k in items if "/" not in k]))
    s.close_menus()


def new_key(s, known):
    """The key of a player that is not in known (the keys of the players of the driver before he connected)."""
    return next((k for k in s.players() if k not in known), None)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--keep", action="store_true", help="do not quit the game at the end")
    args = parser.parse_args()

    with zpamtest.Session("context_menu", keep=args.keep, match=None) as s:
        s.start()
        result = s.gsc("bots " + " ".join(BOTS), 60)
        s.check(result.get("added") == str(len(BOTS)), "%s bots added" % result.get("added"))
        s.human_join("allies")
        s.check(wait_until(lambda: all(p["state"] == "playing" for p in s.players().values()) and len(s.players()) == 4, 30, 0.2),
                "the bots and the human play (%s)" % {k: v["team"] for k, v in s.players().items()})

        # 1. An enemy and a mate
        check_marks(s, "tc-b1", True, "enemy tc-b1")
        check_marks(s, "tc-a2", False, "mate tc-a2")

        # One sniper and one shotgun in a team: the mark moves from tc-b1 to tc-b5, the other mark stays
        def mark_of(login, rows=None):
            rows = rows or s.scoreboard_rows(lambda rows: True)
            return zpamtest.icon_name(rows.get(s.players()[login]["client"], {}).get("values", {}).get("mark"))
        s.scoreboard_menu_action("tc-b1", "sniper", lambda row: zpamtest.icon_name(row.get("values", {}).get("mark")) == "zpam_icon_sniper")
        s.scoreboard_menu_action("tc-b5", "shotgun", lambda row: zpamtest.icon_name(row.get("values", {}).get("mark")) == "zpam_icon_shotgun")
        s.scoreboard_menu_action("tc-b5", "sniper", lambda row: zpamtest.icon_name(row.get("values", {}).get("mark")) == "zpam_icon_sniper")
        rows = s.scoreboard_rows(lambda rows: not mark_of("tc-b1", rows))
        s.check(mark_of("tc-b5", rows) == "zpam_icon_sniper" and not mark_of("tc-b1", rows),
                "one sniper in a team: tc-b5 marked, tc-b1 not (%s, %s)" % (mark_of("tc-b5", rows), mark_of("tc-b1", rows)))
        s.scoreboard_menu_action("tc-b1", "shotgun", lambda row: zpamtest.icon_name(row.get("values", {}).get("mark")) == "zpam_icon_shotgun")
        rows = s.scoreboard_rows(lambda rows: mark_of("tc-b1", rows) == "zpam_icon_shotgun")
        s.check(mark_of("tc-b1", rows) == "zpam_icon_shotgun" and mark_of("tc-b5", rows) == "zpam_icon_sniper",
                "one shotgun in a team: tc-b1 has it, tc-b5 keeps the sniper (%s, %s)" % (mark_of("tc-b1", rows), mark_of("tc-b5", rows)))
        s.scoreboard_shot("marks")             # TAB (the match info under the table)
        s.cmd("key ESCAPE")
        time.sleep(0.5)
        s.screenshot("marks_menu")             # the ESC menu (also the rules of the score and hits)
        s.close_menus()

        # 2. A player without a side
        known = set(s.players())
        viewer = zpamtest.Client(s, "viewer", "Viewer", ["+set", "loc_textLanguage", "english"])
        viewer.start()
        key = wait_until(lambda: new_key(s, known), 30, 0.2)
        if s.check(key, "the client Viewer is in the game (%s)" % sorted(s.players())):
            client = s.players()[key]["client"]
            rows = s.scoreboard_rows(lambda rows: rows.get(client, {}).get("team") == "noteam")
            s.check(rows.get(client, {}).get("team") == "noteam", "Viewer is in the group without a team (%s)" % rows.get(client, {}).get("team"))
            check_marks(s, key, False, "Viewer without a side")
            s.gsc("response tc-b1 ingame contextmenu:scoreboard_player:sniper:%d" % client)
            rows = s.scoreboard_rows(lambda rows: rows.get(client, {}).get("values", {}).get("mark"), 2)
            s.check(not rows.get(client, {}).get("values", {}).get("mark"),
                    "a forged response of tc-b1 does not mark Viewer (%s)" % rows.get(client, {}).get("values", {}).get("mark"))
            # Kick and ban: the script checks the RCON login, the hidden items do not stop a client to send them
            for item in ("rcon/kick", "rcon/ban", "admin/kick"):
                s.gsc("response tc-b1 ingame contextmenu:scoreboard_player:%s:%d" % (item, client))
            time.sleep(1.5)
            s.check(key in s.players(), "forged kick and ban responses of tc-b1 (no RCON login) do not kick Viewer")

        # 3. A spectator
        s.gsc("team tc-b5 spectator")
        s.check(wait_until(lambda: s.players().get("tc-b5", {}).get("team") == "spectator", 10, 0.2), "tc-b5 is a spectator")
        check_marks(s, "tc-b5", False, "spectator tc-b5")

        # 4. A streamer
        viewer.human_streamer()
        s.check(wait_until(lambda: s.players().get(key, {}).get("team") == "streamer", 10, 0.2), "Viewer is a streamer")
        viewer.close_menus()
        check_marks(s, key, False, "streamer Viewer")
    return s.exit_code()


if __name__ == "__main__":
    sys.exit(main())
