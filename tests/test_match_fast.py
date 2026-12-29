"""
Fast match test: the basic flow of a match, 1 round per side.

  1. The match of the local match server is created, zPAM starts in the ready-up; the scoreboard has the 9 players of
     the match that are not connected in the group "missing" (a row of each team, red names) and the match info under the table, the rules of the statistics only in the menus (ESC menu screenshot)
  2. 9 bots with match logins connect, they and the human (tc-a1) join their sides: team 1 allies, team 2 axis
     (the human clicks the team and the weapon in the menus); the group "missing" is gone
  3. Everyone readies up (the human with the use key), the ready-up ends
  4. Round 1: team 1 wins -> halftime, sides are switched, ready-up; the human is a streamer for a moment (the team
     menu; TAB shows the scoreboard of CoD2x in the streamer menu, he is in the group "streamer" and sees all values)
     and plays again
  5. Round 2: team 1 wins -> 2:0, end of the map, the match is finished and the result uploaded

Usage (64-bit Python, a debug build of CoD2x in D:/CoD2x or $COD2X):
  python tests/test_match_fast.py [--keep]
Exit code 0 = all checks passed, 1 = a check failed, 2 = the game crashed. Results in tests/results/fast.
"""

import argparse
import re
import sys
import time

sys.dont_write_bytecode = True
import zpamtest  # noqa: E402
from zpamtest import wait_until  # noqa: E402


def streamer_tab(s, wanted):
    """TAB in the streamer menu until ui_scoreboard_visible is the wanted value: a key in the frame the menu opens is
    lost (the server answers within a moment, a second TAB after 2 s does not undo the first one)."""
    for _ in range(3):
        s.cmd("key TAB")
        if wait_until(lambda: s.dvar("ui_scoreboard_visible") == wanted, 2):
            return True
    return False


def match_info(s, missing):
    """The match info of the scoreboard: the players of the match that are not connected are red rows of the group
    "missing" (no warning of their number under the table), the section "match" of the footer is in the menus and at
    the end of the map (not with TAB), the rules of SD only in the menus."""
    rows = s.scoreboard_rows(lambda rows: len(zpamtest.missing_players(rows)[0]) == missing)
    names, missing_rows = zpamtest.missing_players(rows)
    s.check(len(names) == missing, "scoreboard: %d players of the match are not connected (expected %d): %s" % (len(names), missing, names))
    # The pipe of CoD2x removes the color codes, the console log has them: the last rows of the group in the log
    logged = re.findall(r"^row -1 team missing .*?\|name=([^|]*)", s.console.since(), re.MULTILINE)[-len(missing_rows):] if missing_rows else []
    s.check(len(missing_rows) <= 2 and not any(r["background"] for r in missing_rows) and all("^1" in name for name in logged),
            "scoreboard: a row of each team, the names in red, no background (%s)" % (logged or [r["name"] for r in missing_rows]))
    where, text = s.scoreboard_footers.get("match", ("", ""))
    lines = [line for line in text.splitlines() if line.strip()]
    s.check(where == "mi" and len(lines) == 1 and lines[0].startswith("**") and lines[0].count("**") == 4,
            "scoreboard: the match info and its id in one line under the table (the menus, the end of the map), no warning (%s)" % text.replace("\n", " | "))
    where, text = s.scoreboard_footers.get("rules", ("", ""))
    s.check(where == "m" and text.count("**") == 4, "scoreboard: the rules of the score and hits only in the menus (%s)" % text.replace("\n", " | "))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--keep", action="store_true", help="do not quit the game at the end")
    args = parser.parse_args()

    with zpamtest.Session("fast", keep=args.keep) as s:
        s.start()
        match_info(s, len(zpamtest.BOTS))
        human = s.players()[zpamtest.HUMAN]["client"]
        rows = s.scoreboard_rows(lambda rows: rows.get(human, {}).get("team") == "noteam")
        s.check(rows.get(human, {}).get("team") == "noteam" and "noteam" in s.scoreboard_headings and "allies" not in s.scoreboard_headings,
                "the human without a team is in the group \"Without a team\", not under a team (headings %s)" % s.scoreboard_headings)
        s.close_menus()
        s.cmd("key ESCAPE")
        s.check(wait_until(lambda: s.open_menu("ingame_scoreboard"), 3), "the ESC menu has the scoreboard")
        time.sleep(0.5)
        s.screenshot("01_esc_match_info")
        s.close_menus()
        s.add_players()
        match_info(s, 0)
        s.screenshot("01_readyup")

        s.ready_all("first half")
        st = s.win_round("team1", "round 1")

        st = s.wait_state(lambda st: st["readyup"] == "1" and st["halftime"] == "1", 60, "halftime ready-up")
        s.check(s.score(st) == (1, 0), "halftime, score team1:team2 = %d:%d" % s.score(st))
        s.check(s.team1_side(st) == "axis", "sides switched: team 1 plays %s" % s.team1_side(st))
        players = s.players()
        s.check(players[zpamtest.HUMAN]["team"] == "axis", "the human plays axis after the halftime")
        s.screenshot("02_halftime")

        # Streamer (the button of the team menu): TAB of the streamer menu shows the scoreboard of CoD2x, then the
        # human plays again
        s.human_spawn()
        s.human_streamer()
        s.check(wait_until(lambda: s.players()[zpamtest.HUMAN]["team"] == "streamer", 10, 0.2), "the human is a streamer (team menu)")
        s.check(wait_until(lambda: s.open_menu("quickmessage_streamersystem_menu"), 5), "the streamer menu is open")
        s.check(streamer_tab(s, "1"), "streamer: TAB shows the scoreboard")
        human = s.players()[zpamtest.HUMAN]["client"]
        rows = s.scoreboard_rows(lambda rows: rows.get(human, {}).get("team") == "streamer")
        s.check(rows.get(human, {}).get("team") == "streamer" and "streamer" in s.scoreboard_headings,
                "streamer: the human is in the group of the streamers (%s, headings %s)" % (rows.get(human, {}).get("team"), s.scoreboard_headings))
        players = [r for r in rows.values() if r["team"] in ("allies", "axis")]
        s.check(len(players) == 9 and all("-" not in r["values"].values() for r in players), "streamer: he sees all values of both teams")
        arrows = [r["name"] for r in players if r["values"].get("color")]
        s.check(not arrows, "streamer: no arrows of the player colors, they are only for the mates (%s)" % arrows)
        own = rows.get(human, {}).get("values", {})
        stats = dict((c, v) for c, v in own.items() if c.replace("tab_", "") in
                     ("score", "kills", "deaths", "assists", "hits", "grenades", "plants", "defuses") and v)
        s.check(own.get("ping") and not stats, "streamer: his row has only the ping (ping %s, values %s)" % (own.get("ping"), stats))
        time.sleep(0.3)
        s.screenshot("03_streamer_scoreboard")
        s.check(streamer_tab(s, "0"), "streamer: TAB again hides it")
        s.human_join(s.team1_side())

        s.ready_all("second half")
        st = s.win_round("team1", "round 2")

        data = s.wait_match_finished()
        s.check_result(data, 2, 0)

    return s.exit_code()


if __name__ == "__main__":
    sys.exit(main())
