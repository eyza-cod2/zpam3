"""
Screenshots of the scoreboard in the ESC menu of every gametype for the README (Scoreboard menu): an English game of
the comp rules without the snowman event, the players with the names of test_screenshots.py (the human eSuba.luckeR HAL3000), a live
round with a few kills (CTF: also the flags taken, captured and returned), so the table has values. One game per gametype:

  sd, re, tdm, ctf, hq, htf   with the match: the match info under the table (SD, RE: the progress, the rules)
  dm                          without a match (a match of two teams would show every player in a wrong team)
  strat                       without a match, no test driver there: zPAM adds the bots (their own names)

images/zpam414_scoreboard_menu_<gametype>.png in the size of the other README images (1280x720); the screenshots of the
game are in tests/results/screenshots_<gametype> (SD: tests/results/screenshots).

Usage (64-bit Python, Pillow, a debug build of CoD2x in D:/CoD2x or $COD2X):
  python tests/test_screenshots_menus.py [gametype ...]       (default: all of them)
Exit code 0 = all checks passed, 1 = a check failed, 2 = the game crashed.
"""

import argparse
import sys
import time

sys.dont_write_bytecode = True
import zpamtest  # noqa: E402
from zpamtest import BOTS, wait_until  # noqa: E402
from test_screenshots import ENGLISH, HUMAN_NAME, MATCH, NAMES, Shots, wait_live  # noqa: E402

GAMETYPES = ["sd", "re", "dm", "tdm", "ctf", "hq", "htf", "strat"]
NO_MATCH = ("dm", "strat")
# Kills of the live round (attacker, victim): SD and RE end the round when a side is dead, so a few of them
KILLS = {"round": [("tc-a2", "tc-b1"), ("tc-b3", "tc-a4"), ("tc-a5", "tc-b2"), ("tc-a2", "tc-b4")],
         "time": [("tc-a2", "tc-b1"), ("tc-b3", "tc-a4"), ("tc-a5", "tc-b2"), ("tc-a2", "tc-b4"), ("tc-b5", "tc-a3"),
                  ("tc-a2", "tc-b3"), ("tc-b1", "tc-a5"), ("tc-a4", "tc-b5")]}


def add_players(s, gametype):
    """The 9 bots with their names, the human joins allies; 10 players play."""
    result = s.gsc("bots " + " ".join("%s:%s" % (login, NAMES[login].replace(" ", "~")) for login in BOTS), 60)
    s.check(result.get("added") == str(len(BOTS)), "%s bots added" % result.get("added"))
    playing = lambda: sum(1 for p in s.players().values() if p["state"] == "playing")
    s.human_join("allies")
    s.check(wait_until(lambda: playing() == 10, 30, 0.2), "10 players play (%d)" % playing())


def ctf_flags(s):
    """CTF: tc-a2 takes the enemy flag and captures it, tc-b3 takes the flag of allies, he is killed and tc-a5 returns
    it; the flags are in the table."""
    def flags(rows):
        total = lambda name: sum(int(r["values"].get(name) or 0) for r in rows.values() if (r["values"].get(name) or "").isdigit())
        return (total("flags_taken"), total("flags_returned"))
    for login, which, wait in (("tc-a2", "enemy", 1), ("tc-a2", "own", 1), ("tc-b3", "enemy", 1)):
        s.gsc("flag %s %s" % (login, which))
        time.sleep(wait)
    s.gsc("kill tc-a5 tc-b3")
    time.sleep(1)
    s.gsc("flag tc-a5 own")
    rows = s.scoreboard_rows(lambda rows: flags(rows) == (2, 1))
    s.check(flags(rows) == (2, 1), "ctf: 2 flags taken and 1 returned in the table %s" % (flags(rows),))


def esc_menu(s, shots, gametype):
    s.close_menus()
    s.cmd("key ESCAPE")
    s.check(wait_until(lambda: s.open_menu("ingame_scoreboard"), 3), "%s: the ESC menu has the scoreboard" % gametype)
    s.cmd("click 636 476")      # the cursor into the empty corner: no item is highlighted (the click hits nothing)
    shots.take(gametype, image="zpam414_scoreboard_menu_" + gametype)
    s.close_menus()


def run(gametype, keep):
    match = None if gametype in NO_MATCH else MATCH      # the teams eSuba and TEK-9
    with zpamtest.Session("screenshots", keep=keep, gametype=gametype, match=match) as s:
        s.restore_name = zpamtest.profile_name()
        s.game_args = ENGLISH + ["+set", "name", HUMAN_NAME]
        shots = Shots(s, True)
        s.start()
        if gametype == "strat":
            s.human_join("allies")
            rows = {}
            for _ in range(8):      # addtestclient fails for a while after the start of the map
                s.cmd("set scr_bots_add %d" % (10 - max(len(rows), 1)))
                rows = s.scoreboard_rows(lambda rows: len(rows) == 10, 4)
                if len(rows) >= 10:
                    break
            s.check(len(rows) == 10, "strat: 10 players in the table (%d)" % len(rows))
        else:
            add_players(s, gametype)
            s.ready_all("first half")
            if gametype in ("sd", "re"):
                wait_live(s, gametype)
            else:       # the time based gametypes have no live round: the ready-up is over
                s.wait_state(lambda st: st["readyup"] == "0" and st["strat"] == "0", 60, "the game (%s)" % gametype)
                time.sleep(2)
            if gametype == "ctf":
                ctf_flags(s)
            for attacker, victim in KILLS["round" if gametype in ("sd", "re") else "time"]:
                s.gsc("kill %s %s" % (attacker, victim))
            kills = lambda rows: sum(int(r["values"].get("kills") or 0) for r in rows.values()
                                     if (r["values"].get("kills") or "").isdigit()) >= 2
            s.check(kills(s.scoreboard_rows(kills)), "%s: the kills are in the table" % gametype)
        esc_menu(s, shots, gametype)
    for path in shots.saved:
        print("  " + path)
    return s.exit_code()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("gametypes", nargs="*", default=GAMETYPES, help="the gametypes")
    parser.add_argument("--keep", action="store_true", help="do not quit the game at the end")
    args = parser.parse_args()

    codes = {}
    for gametype in args.gametypes:
        print("===== %s" % gametype, flush=True)
        codes[gametype] = run(gametype, args.keep)
    print("results: %s" % ", ".join("%s=%s" % (g, "PASS" if c == 0 else "FAIL") for g, c in codes.items()))
    return max(codes.values()) if codes else 1


if __name__ == "__main__":
    sys.exit(main())
