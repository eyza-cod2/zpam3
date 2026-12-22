"""
Long match test: the whole life of a match, 3 rounds per side, overtime.

  1. The match is created, 9 bots with match logins and the human (tc-a1) join their sides, 5 vs 5
  2. Ready-up: a killed player respawns, a kill needs killing on for the victim, grenade damage is ignored,
     the human throws a real grenade (a new one comes after a few seconds) and kills a bot with a real head shot
  3. Bash: team 2 calls it in the ready-up, a pistol bash round is played, then the ready-up again (score 0:0)
  4. Round 1: team 1 calls a timeout in the strat time (ready-up of the timeout, the round starts again), team 1 wins
  5. A bot of team 2 disconnects after round 1 and reconnects in round 2: it is allowed and joins its side again
  6. Rounds 2, 3: 2:1 -> halftime, sides switched
  7. Rounds 4, 5, 6: 3:3 -> overtime (2 rounds per side, 3 more won rounds end it)
  8. Overtime round 1: team 2 calls a timeout in the live round, it runs before the next round
  9. Overtime: team 1 wins 3 rounds -> 6:3, end of the map, the match is finished and the result uploaded

Usage (64-bit Python, a debug build of CoD2x in D:/CoD2x or $COD2X):
  python tests/test_match_long.py [--keep]
Exit code 0 = all checks passed, 1 = a check failed, 2 = the game crashed. Results in tests/results/long.
"""

import argparse
import sys
import time

sys.dont_write_bytecode = True
import zpamtest  # noqa: E402
from zpamtest import HUMAN, wait_until  # noqa: E402


def readyup_actions(s):
    """The things players do in the ready-up."""

    # A killed player respawns
    mark = s.games.mark()
    s.gsc("suicide tc-b1")
    s.games.wait(r"TEST DEAD tc-b1 ", mark, 5)
    s.games.wait(r"TEST ALIVE tc-b1 ", mark, 5)
    s.check(True, "ready-up: tc-b1 killed himself and respawned")

    # Killing is off for the victim: no kill. On: the kill, a respawn
    result = s.gsc("kill tc-a2 tc-b2")
    s.check(result.get("alive") == "1", "ready-up: tc-b2 (killing off) survives a head shot of tc-a2")
    s.gsc("killer tc-b2 1")
    mark = s.games.mark()
    s.gsc("kill tc-a2 tc-b2")
    s.games.wait(r"TEST DEAD tc-b2 ", mark, 5)
    s.games.wait(r"TEST ALIVE tc-b2 ", mark, 5)
    s.check(True, "ready-up: tc-b2 (killing on) killed by tc-a2 and respawned")

    # Grenade damage is ignored in the ready-up
    result = s.gsc("damage tc-b3 tc-a3 50 MOD_GRENADE_SPLASH frag_grenade_german_mp")
    s.check(result.get("before") == result.get("after"), "ready-up: grenade damage ignored (health %s -> %s)" % (result.get("before"), result.get("after")))

    # The human throws a real grenade, a new one comes after a few seconds
    s.human_spawn()
    before = int(s.gsc("nades human")["count"])
    s.cmd("press +frag 400")
    thrown = wait_until(lambda: int(s.gsc("nades human")["count"]) < before, 5, 0.3)
    s.check(thrown and before > 0, "ready-up: the human threw a grenade (%d before)" % before)
    refilled = wait_until(lambda: int(s.gsc("nades human")["count"]) >= before, 15, 0.5)
    s.check(refilled, "ready-up: the human got a new grenade")
    s.check(s.players()[HUMAN]["hp"] == 100, "ready-up: the human is not hurt by his grenade")

    # The human kills a bot with a real head shot (the bot has killing on)
    s.human_spawn()
    s.gsc("killer tc-b4 1")
    client = s.gsc("place tc-b4")["client"]
    time.sleep(0.5)
    mark = s.games.mark()
    s.cmd("aim %s head hold" % client)
    time.sleep(0.5)
    for _ in range(3):
        s.cmd("fire")
        if s.games.find(r"TEST DEAD tc-b4 ", mark):
            break
        time.sleep(1.5)     # bolt action
    s.cmd("aim off")
    s.check(wait_until(lambda: s.games.find(r"TEST DEAD tc-b4 ", mark), 3), "ready-up: the human killed tc-b4 with a real shot")
    s.screenshot("02_readyup_kill")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--keep", action="store_true", help="do not quit the game at the end")
    args = parser.parse_args()

    with zpamtest.Session("long", keep=args.keep) as s:
        s.start()
        s.add_players()
        s.screenshot("01_readyup")

        # --- Ready-up
        readyup_actions(s)

        # --- Bash
        mark = s.games.mark()
        s.gsc("menu tc-b2 bash")
        s.check(s.games.wait(r"BASH_CALL;axis;", mark, 5), "bash called by tc-b2 (axis)")
        s.ready_all("before bash")
        st = s.wait_state(lambda st: st["bash"] == "1", 30, "bash round")
        s.check(True, "bash round started")
        s.screenshot("03_bash")
        result = s.gsc("wipe axis", 60)
        s.check(result.get("killed") == "5", "bash: %s axis players killed by pistol bash" % result.get("killed"))
        st = s.wait_state(lambda st: st["readyup"] == "1" and st["bash"] == "0", 60, "ready-up after bash")
        s.check(st["score"] == "0:0" and st["played"] == "0", "after bash: ready-up again, score %s, %s rounds played" % (st["score"], st["played"]))

        # --- Round 1 with a timeout in the strat time
        s.ready_all("after bash")
        s.wait_state(lambda st: st["strat"] == "1", 30, "strat time of round 1")
        mark = s.games.mark()
        s.gsc("menu tc-a2 timeout")
        s.check(s.games.wait(r"TO_CALL;allies;", mark, 5), "timeout called by tc-a2 (allies) in the strat time")
        s.wait_state(lambda st: st["timeout"] == "1" and st["readyup"] == "1", 30, "timeout")
        s.check(True, "timeout runs now (ready-up of the timeout)")
        s.screenshot("04_timeout")
        s.ready_all("timeout")
        s.check(s.games.wait(r"TOO;", mark, 10), "timeout over")
        s.win_round("team1", "round 1")

        # --- A bot disconnects after round 1 and reconnects in round 2
        s.gsc("disconnect tc-b3")
        s.check(wait_until(lambda: "tc-b3" not in s.players(), 10, 0.5), "tc-b3 disconnected")
        s.wait_state(lambda st: st["played"] == "1" and st["strat"] == "1", 60, "strat time of round 2")
        s.gsc("bots tc-b3")
        players = wait_until(lambda: (lambda p: p if p.get("tc-b3", {}).get("team") in ("allies", "axis") else None)(s.players()), 15, 0.5) or s.players()
        b3 = players.get("tc-b3", {})
        side2 = "axis" if s.team1_side() == "allies" else "allies"
        s.check(b3.get("allowed") and b3.get("team") == side2, "tc-b3 reconnected: allowed %s, side %s (team 2 plays %s)" % (b3.get("allowed"), b3.get("team"), side2))
        s.win_round("team2", "round 2")
        s.win_round("team1", "round 3")

        # --- Halftime
        st = s.wait_state(lambda st: st["readyup"] == "1" and st["halftime"] == "1", 60, "halftime ready-up")
        s.check(s.score(st) == (2, 1), "halftime, score team1:team2 = %d:%d" % s.score(st))
        s.check(s.team1_side(st) == "axis", "sides switched: team 1 plays %s" % s.team1_side(st))
        s.check(s.players()["tc-b3"]["team"] == "allies", "the reconnected tc-b3 plays allies after the halftime")
        s.ready_all("second half")
        s.win_round("team2", "round 4")
        s.win_round("team1", "round 5")
        s.win_round("team2", "round 6")

        # --- Overtime
        st = s.wait_state(lambda st: st["overtime"] == "1" and st["readyup"] == "1", 60, "overtime ready-up")
        s.check(s.score(st) == (3, 3), "overtime at 3:3")
        s.check(s.games.find(r"OverTime;"), "OverTime logged")
        s.screenshot("05_overtime")
        s.ready_all("overtime")

        # Timeout called in the live round 1 of the overtime, it runs before round 2
        s.wait_state(lambda st: st["live"] == "1" and st["ended"] == "0", 60, "overtime round 1 live")
        side2 = "axis" if s.team1_side() == "allies" else "allies"
        mark = s.games.mark()
        s.gsc("menu tc-b2 timeout")
        s.check(s.games.wait(r"TO_CALL;%s;" % side2, mark, 5), "overtime: timeout called by tc-b2 in the live round")
        s.check(s.state()["timeout"] == "0", "overtime: the timeout waits for the end of the round")
        s.win_round("team1", "overtime round 1")
        s.wait_state(lambda st: st["timeout"] == "1" and st["readyup"] == "1", 60, "overtime timeout")
        s.check(True, "overtime: the timeout runs before round 2")
        s.ready_all("overtime timeout")
        s.win_round("team1", "overtime round 2")

        st = s.wait_state(lambda st: st["readyup"] == "1" and st["halftime"] == "1", 60, "overtime halftime ready-up")
        s.check(s.score(st) == (5, 3), "overtime halftime at %d:%d" % s.score(st))
        s.ready_all("overtime second half")
        s.win_round("team1", "overtime round 3")

        # --- End of the match
        data = s.wait_match_finished()
        s.check_result(data, 6, 3)

    return s.exit_code()


if __name__ == "__main__":
    sys.exit(main())
