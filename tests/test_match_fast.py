"""
Fast match test: the basic flow of a match, 1 round per side.

  1. The match of the local match server is created, zPAM starts in the ready-up
  2. 9 bots with match logins connect, they and the human (tc-a1) join their sides: team 1 allies, team 2 axis
  3. Everyone readies up (the human with the use key), the ready-up ends
  4. Round 1: team 1 wins -> halftime, sides are switched, ready-up
  5. Round 2: team 1 wins -> 2:0, end of the map, the match is finished and the result uploaded

Usage (64-bit Python, a debug build of CoD2x in D:/CoD2x or $COD2X):
  python tests/test_match_fast.py [--keep]
Exit code 0 = all checks passed, 1 = a check failed, 2 = the game crashed. Results in tests/results/fast.
"""

import argparse
import sys

sys.dont_write_bytecode = True
import zpamtest  # noqa: E402


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--keep", action="store_true", help="do not quit the game at the end")
    args = parser.parse_args()

    with zpamtest.Session("fast", keep=args.keep) as s:
        s.start()
        s.add_players()
        s.screenshot("01_readyup")

        s.ready_all("first half")
        st = s.win_round("team1", "round 1")

        st = s.wait_state(lambda st: st["readyup"] == "1" and st["halftime"] == "1", 60, "halftime ready-up")
        s.check(s.score(st) == (1, 0), "halftime, score team1:team2 = %d:%d" % s.score(st))
        s.check(s.team1_side(st) == "axis", "sides switched: team 1 plays %s" % s.team1_side(st))
        players = s.players()
        s.check(players[zpamtest.HUMAN]["team"] == "axis", "the human plays axis after the halftime")
        s.screenshot("02_halftime")

        s.ready_all("second half")
        st = s.win_round("team1", "round 2")

        data = s.wait_match_finished()
        s.check_result(data, 2, 0)

    return s.exit_code()


if __name__ == "__main__":
    sys.exit(main())
