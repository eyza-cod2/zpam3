"""
Long match test: the whole life of a match, 3 rounds per side, overtime.

  1. The match is created, 9 bots with match logins and the human (tc-a1) join their sides, 5 vs 5 (the human clicks
     the team and the weapon in the menus)
  2. Ready-up: a killed player respawns, a kill needs killing on for the victim, grenade damage is ignored,
     the human throws a real grenade (a new one comes after a few seconds) and kills a bot with a real head shot;
     the scoreboard of CoD2x hides the team columns of the enemies
  3. Bash: the human (team 1) calls it in the quick message menu, a pistol bash round is played, then the ready-up
     again (score 0:0)
  4. Round 1: the human calls a timeout in the strat time (a click in the ESC menu; ready-up of the timeout, the round
     starts again); he marks enemies in the scoreboard of the ESC menu; team 1 wins
  5. A bot of team 2 disconnects after round 1 (a red row of the script with his statistics, also after the round
     restart) and reconnects in round 2: it is allowed and joins its side again; it gets its old name, so from round 3
     zPAM knows it is the same player and the red row is gone
  6. Rounds 2, 3: 2:1 -> halftime, sides switched (a bot of team 1 left in round 3: his red row goes to the other side)
  7. Rounds 4, 5, 6: 3:3 -> overtime (2 rounds per side, 3 more won rounds end it)
  8. Overtime round 1: the human calls a timeout in the live round, it runs before the next round
  9. Overtime: team 1 wins 3 rounds -> 6:3, end of the map (the scoreboard shows everything and the best players),
     the match is finished and the result uploaded; in the last round tc-b1 makes a kill as the last alive of the
     losing team (exit frags)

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


TEAM_COLUMNS = ("score", "assists", "hits", "grenades", "plants", "defuses")     # only for the own team
ALL_COLUMNS = ("kills", "deaths", "ping")
STATS_COLUMNS = ("score", "kills", "deaths", "assists", "hits", "grenades", "plants", "defuses")
SD_COLUMNS = 25     # space, mark, color, status, ready-up, name, match problem, 8 statistics, ping, the copies of TAB (score, kills, deaths, ping), 5 hidden ones for the context menu


def scoreboard_hidden(row):
    """True if the row shows "-" in the columns of the team and the values of the other columns."""
    values = row.get("values", {})
    return all(values.get(c) == "-" for c in TEAM_COLUMNS) and all(values.get(c) not in ("-", None) for c in ALL_COLUMNS)


def scoreboard_enemies(s, rows):
    """The rows of the enemies of the human."""
    side = s.players()[HUMAN]["team"]
    return [r for r in rows.values() if r["team"] in ("allies", "axis") and r["team"] != side]


def scoreboard_readyup(s):
    """The scoreboard of CoD2x in the ready-up: its columns, the enemies show "-" in the columns of the team, the match
    columns, the status icon of the ready-up, the RCON items of the context menu."""
    head = s.scoreboard()[0] or {}
    s.check(head.get("active") == 1 and head.get("columns") == SD_COLUMNS, "scoreboard: defined, %s columns" % head.get("columns"))
    side = s.players()[HUMAN]["team"]

    def complete(rows):
        return len([r for r in rows.values() if r["team"] in ("allies", "axis")]) == 10
    rows = s.scoreboard_rows(complete)
    enemies = scoreboard_enemies(s, rows)
    s.check(len(enemies) == 5 and all(scoreboard_hidden(r) for r in enemies), "scoreboard: the 5 enemies show - in the team columns")
    own = [r for r in rows.values() if r["team"] == side]
    s.check(len(own) == 5 and all("-" not in r["values"].values() for r in own), "scoreboard: the own team shows all values")
    players = [r for r in rows.values() if r["team"] in ("allies", "axis")]
    s.check(all(r["values"]["readyup"].startswith("party_") and not r["values"]["status"].startswith("party_") for r in players),
            "scoreboard: the ready-up icons in their own column (%s), not in the status (%s)"
            % (sorted(set(r["values"]["readyup"] for r in players)), sorted(set(r["values"]["status"] for r in players))))
    s.check(all(r["values"]["match_problem"] == "" for r in players) and all(r["values"]["match_name"] not in ("", "-") for r in players),
            "scoreboard: no player has a match problem, every player has his match name")
    human = rows.get(s.players()[HUMAN]["client"], {}).get("values", {})
    s.check(human.get("match_name") == "A1" and human.get("match_team") not in (None, "", "-"),
            "scoreboard: the human is the match player A1 of tc-a1 (%s, team %s)" % (human.get("match_name"), human.get("match_team")))
    s.scoreboard_shot("sb_01_readyup", complete)

    # The context menu: the match info, the marks of an enemy, the RCON items only after the login (ESC menu)
    items = s.scoreboard_open_context("tc-b1")
    s.check(items.get("name", {}).get("state") == "i" and items.get("match_name", {}).get("text") == "B1" and "match" in items and
            "sniper" in items and "shotgun" in items, "context menu of an enemy: his name, match name, the match info and the marks (%s)" % list(items))
    s.check("rcon" not in items, "context menu: no RCON items before the RCON login")
    s.contextmenu_click("match")
    items = s.contextmenu()[2]
    s.check(items.get("match/name", {}).get("text", "").endswith(": B1") and items.get("match/side", {}).get("state") == "i",
            "context menu: the match info of tc-b1 (%s)" % {k: v["text"] for k, v in items.items() if k.startswith("match/")})
    s.screenshot("sb_01_context_match")
    s.close_menus()
    s.rcon_login()
    items = s.scoreboard_open_context("tc-b1")
    s.check("rcon" in items, "context menu: the RCON items after the RCON login")
    s.contextmenu_click("rcon")
    items = s.contextmenu()[2]
    s.check("rcon/kick" in items and "rcon/ban" in items, "context menu: kick and ban in the submenu RCON")
    s.screenshot("sb_01_context_rcon")
    s.close_menus()


def scoreboard_marks(s):
    """In the live round the human marks enemies in the ESC menu: a mark is set, the same action removes it."""
    s.wait_state(lambda st: st["live"] == "1", 60, "round 1 live (marks)")
    row = s.scoreboard_menu_action("tc-b1", "sniper", lambda row: mark_of(row) == "zpam_icon_sniper")
    s.check(mark_of(row) == "zpam_icon_sniper", "scoreboard: tc-b1 marked as sniper in the ESC menu (%s)" % mark_of(row))
    s.check(scoreboard_hidden(row), "scoreboard: in the live round the enemy tc-b1 shows - in the team columns")
    s.screenshot("sb_02_live_mark_sniper")
    s.close_menus()
    row = s.scoreboard_menu_action("tc-b2", "shotgun", lambda row: mark_of(row) == "zpam_icon_shotgun")
    s.check(mark_of(row) == "zpam_icon_shotgun", "scoreboard: tc-b2 marked as shotgun (%s)" % mark_of(row))
    s.close_menus()
    row = s.scoreboard_menu_action("tc-b2", "shotgun", lambda row: mark_of(row) == "")
    s.check(mark_of(row) == "", "scoreboard: the same item again removed the mark of tc-b2 (%s)" % mark_of(row))
    s.screenshot("sb_03_mark_removed")
    s.close_menus()


def mark_of(row):
    """The mark of the row: the icon in the column "mark" (without its color and size), "" = none."""
    return zpamtest.icon_name(row.get("values", {}).get("mark"))


def scoreboard_mark(s, login, wanted):
    """The mark of the player in the scoreboard, after the table with the wanted one (or 3 s)."""
    client = s.players()[login]["client"]
    return mark_of(s.scoreboard_rows(lambda rows: mark_of(rows.get(client, {})) == wanted).get(client, {}))


def left_row(s, name, until=lambda row: True, timeout=3):
    """The red row of the player that left (None if there is none after the timeout)."""
    rows = s.scoreboard_rows(lambda rows: "left " + name in rows and until(rows["left " + name]), timeout)
    return rows.get("left " + name)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--keep", action="store_true", help="do not quit the game at the end")
    args = parser.parse_args()

    with zpamtest.Session("long", keep=args.keep) as s:
        s.start()
        s.add_players()
        s.screenshot("01_readyup")
        scoreboard_readyup(s)

        # --- Ready-up
        readyup_actions(s)

        # --- Bash
        mark = s.games.mark()
        s.human_bash()
        s.check(s.games.wait(r"BASH_CALL;allies;", mark, 5), "bash called by the human (allies) in the quick message menu")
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
        s.human_timeout()
        s.check(s.games.wait(r"TO_CALL;allies;", mark, 5), "timeout called by the human (allies) in the strat time (ESC menu)")
        s.wait_state(lambda st: st["timeout"] == "1" and st["readyup"] == "1", 30, "timeout")
        s.check(True, "timeout runs now (ready-up of the timeout)")
        s.screenshot("04_timeout")
        s.scoreboard_shot("sb_04_timeout")
        s.ready_all("timeout")
        s.check(s.games.wait(r"TOO;", mark, 10), "timeout over")
        scoreboard_marks(s)
        s.win_round("team1", "round 1")

        # --- A bot disconnects after round 1 and reconnects in round 2
        b3client = s.players()["tc-b3"]["client"]
        b3before = s.scoreboard_rows(lambda rows: b3client in rows).get(b3client, {})
        b3name = b3before.get("name")
        s.gsc("disconnect tc-b3")
        s.check(wait_until(lambda: "tc-b3" not in s.players(), 10, 0.2), "tc-b3 disconnected")
        row = left_row(s, b3name)
        s.check(row is not None and row["background"] and row["values"]["status"] == "scoreboard_disconnected",
                "scoreboard: the red row of the disconnected tc-b3 (%s) with the icon scoreboard_disconnected" % b3name)
        s.check(row is not None and row["team"] == b3before.get("team") and row["values"]["kills"] == b3before.get("values", {}).get("kills")
                and row["values"]["ping"] == "", "scoreboard: the row has his team and statistics, no ping")
        s.scoreboard_shot("sb_05_disconnected")
        s.wait_state(lambda st: st["played"] == "1" and st["strat"] == "1", 60, "strat time of round 2")
        s.check(left_row(s, b3name) is not None, "scoreboard: the red row of tc-b3 is there again after the round restart")
        s.check(scoreboard_mark(s, "tc-b1", "zpam_icon_sniper") == "zpam_icon_sniper", "scoreboard: the mark of tc-b1 stays in the next round")
        s.scoreboard_shot("sb_06_mark_next_round")
        s.gsc("bots tc-b3")
        players = wait_until(lambda: (lambda p: p if p.get("tc-b3", {}).get("team") in ("allies", "axis") else None)(s.players()), 15, 0.5) or s.players()
        b3 = players.get("tc-b3", {})
        side2 = "axis" if s.team1_side() == "allies" else "allies"
        s.check(b3.get("allowed") and b3.get("team") == side2, "tc-b3 reconnected: allowed %s, side %s (team 2 plays %s)" % (b3.get("allowed"), b3.get("team"), side2))
        # A bot comes back with another name and without a guid: CoD2x cannot match him to the row he left (a player keeps
        # his guid / name), so only his new row is checked
        b3client = players["tc-b3"]["client"]
        rows = s.scoreboard_rows(lambda rows: b3client in rows)
        s.check(b3client in rows and "left " + b3name in rows, "scoreboard: the reconnected tc-b3 has a new row (a new name), the red one stays")
        s.gsc("rename tc-b3 " + b3name)      # from the next round: zPAM knows him by the name
        s.win_round("team2", "round 2")
        s.wait_state(lambda st: st["played"] == "2" and st["strat"] == "1", 60, "strat time of round 3")
        rows = s.scoreboard_rows(lambda rows: "left " + b3name not in rows and rows.get(b3client, {}).get("name") == b3name)
        s.check("left " + b3name not in rows and rows.get(b3client, {}).get("name") == b3name,
                "scoreboard: tc-b3 is back with his old name, the red row is gone")

        # A bot of team 1 leaves in round 3: his row goes to the other side in the halftime
        a5name = s.scoreboard_rows(lambda rows: True).get(s.players()["tc-a5"]["client"], {}).get("name")
        side1 = s.team1_side()
        s.gsc("disconnect tc-a5")
        row = left_row(s, a5name)
        s.check(row is not None and row["team"] == side1, "scoreboard: the red row of tc-a5 on the side of team 1 (%s)" % side1)
        s.win_round("team1", "round 3")

        # --- Halftime
        st = s.wait_state(lambda st: st["readyup"] == "1" and st["halftime"] == "1", 60, "halftime ready-up")
        s.check(s.score(st) == (2, 1), "halftime, score team1:team2 = %d:%d" % s.score(st))
        s.check(s.team1_side(st) == "axis", "sides switched: team 1 plays %s" % s.team1_side(st))
        s.check(s.players()["tc-b3"]["team"] == "allies", "the reconnected tc-b3 plays allies after the halftime")
        # CoD2x shows the old table for 1 s after map_restart
        head = wait_until(lambda: (lambda h: h if h and h.get("allies") == 2 and h.get("score") == (1, 2) else None)(s.scoreboard()[0]), 5) or s.scoreboard()[0] or {}
        s.check(head.get("allies") == 2 and head.get("score") == (1, 2), "scoreboard after the halftime: team 2 plays allies, score %s" % (head.get("score"),))
        s.check(scoreboard_mark(s, "tc-b1", "zpam_icon_sniper") == "zpam_icon_sniper", "scoreboard: the mark of tc-b1 stays after the halftime")
        row = left_row(s, a5name, lambda row: row["team"] == s.team1_side())
        s.check(row is not None and row["team"] == s.team1_side(), "scoreboard: after the halftime the red row of tc-a5 is on the new side of team 1 (%s)"
                % (row or {}).get("team"))
        s.human_spawn()     # the weapon menu of the new side
        items = s.scoreboard_open_context("tc-b1")
        s.check("rcon" in items, "context menu: the RCON items stay after the halftime (the states are set again)")
        s.close_menus()
        s.scoreboard_shot("sb_07_halftime")
        s.gsc("bots tc-a5")
        s.check(wait_until(lambda: s.players().get("tc-a5", {}).get("team") == s.team1_side(), 15, 0.5), "tc-a5 reconnected")
        s.ready_all("second half")
        s.win_round("team2", "round 4")
        s.win_round("team1", "round 5")
        s.win_round("team2", "round 6")

        # --- Overtime
        st = s.wait_state(lambda st: st["overtime"] == "1" and st["readyup"] == "1", 60, "overtime ready-up")
        s.check(s.score(st) == (3, 3), "overtime at 3:3")
        s.check(s.games.find(r"OverTime;"), "OverTime logged")
        s.screenshot("05_overtime")
        head = s.scoreboard()[0] or {}
        s.check(head.get("rounds") == 3, "scoreboard in the overtime: the progress keeps halves of %s rounds" % head.get("rounds"))
        s.scoreboard_shot("sb_08_overtime")
        s.ready_all("overtime")

        # Timeout called in the live round 1 of the overtime, it runs before round 2
        s.wait_state(lambda st: st["live"] == "1" and st["ended"] == "0", 60, "overtime round 1 live")
        mark = s.games.mark()
        s.human_timeout()
        s.check(s.games.wait(r"TO_CALL;%s;" % s.team1_side(), mark, 5), "overtime: timeout called by the human in the live round (ESC menu)")
        s.check(s.state()["timeout"] == "0", "overtime: the timeout waits for the end of the round")
        s.win_round("team1", "overtime round 1")
        s.wait_state(lambda st: st["timeout"] == "1" and st["readyup"] == "1", 60, "overtime timeout")
        s.check(True, "overtime: the timeout runs before round 2")
        s.scoreboard_shot("sb_09_overtime_timeout")
        s.ready_all("overtime timeout")
        s.win_round("team1", "overtime round 2")

        st = s.wait_state(lambda st: st["readyup"] == "1" and st["halftime"] == "1", 60, "overtime halftime ready-up")
        s.check(s.score(st) == (5, 3), "overtime halftime at %d:%d" % s.score(st))
        s.ready_all("overtime second half")
        # Exit frags: tc-b1 kills one player with his mates alive (not counted) and one as the last alive, his team loses
        s.wait_state(lambda st: st["live"] == "1" and st["ended"] == "0", 60, "overtime round 3 live")
        for attacker, victim in (("tc-b1", "tc-a3"), ("tc-a2", "tc-b2"), ("tc-a2", "tc-b3"), ("tc-a2", "tc-b4"),
                                 ("tc-a2", "tc-b5"), ("tc-b1", "tc-a4")):
            s.check(s.gsc("kill %s %s" % (attacker, victim)).get("alive") == "0", "exit frags: %s killed %s" % (attacker, victim))
        s.win_round("team1", "overtime round 3", killed=1)

        # --- End of the map: the scoreboard with everything and the best players
        s.wait_state(lambda st: st["state"] == "intermission", 60, "intermission")
        rows = s.scoreboard_rows()
        s.check(rows and all(r["values"].get(c) != "-" for c in STATS_COLUMNS for r in rows.values() if r["team"] in ("allies", "axis"))
                and all(mark_of(r) == "" for r in rows.values()), "scoreboard at the end of the map: all values of both teams, no marks")
        s.screenshot("sb_10_end_of_map")

        # --- End of the match
        data = s.wait_match_finished()
        s.check_result(data, 6, 3)
        exits = dict((p.get("uuid"), p.get("exit_frags")) for p in (data or {}).get("players", []) if p.get("uuid"))
        s.check(exits.pop("tc-b1", None) == "1" and set(exits.values()) == {"0"}, "uploaded exit frags: tc-b1 has 1, the others 0")

    return s.exit_code()


if __name__ == "__main__":
    sys.exit(main())
