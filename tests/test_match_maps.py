"""
Match over more maps: the scoreboards of the finished maps in the menus (CoD2x scoreboardSaveSnapshot, saveSnapshot of
_menu_scoreboard.gsc) and the player colors of the match (setPlayerColor, the arrow in the column color).

  1. A BO3 of the local match server (Toujane, Burgundy, Carentan), 1 round per side; 9 bots with match logins and the
     human (tc-a1) join their sides
  2. Map 1: the colors of the positions in the match team (the human is the first one: red), the teammates have the
     arrow in their color in the column color, the enemies an empty cell and no color; no buttons of maps in the ESC
     menu; in the last round a bot of team 2 leaves (a red row); team 1 wins 2:0
  3. Map 2: the buttons [Toujane 2:0] [the map now]; a click on the first one shows the scoreboard of map 1 (the score,
     the players, the red row of the bot that left)
  4. The round restart of the halftime and a reconnect of the human keep the button
  5. Team 1 wins map 2: the match is finished, CoD2x kicks everyone and stops the listen server; the human starts a
     map without a match, the saved scoreboards are removed (no button)

Usage (64-bit Python, a debug build of CoD2x in D:/CoD2x or $COD2X):
  python tests/test_match_maps.py [--keep]
Exit code 0 = all checks passed, 1 = a check failed, 2 = the game crashed. Results in tests/results/maps.
"""

import argparse
import sys
import time

sys.dont_write_bytecode = True
import zpamtest  # noqa: E402
from zpamtest import HUMAN, wait_until  # noqa: E402

MATCH = "zpam-5v5-bo3"
FIRST_MAP_LABEL = "Toujane 2:0"     # the map and the score of the match team 1 first


def esc_tabs(s):
    """The buttons of the maps under the scoreboard of the ESC menu: (saved, shown, tabs), the menu stays open."""
    opened = False
    for _ in range(3):      # after joining a side zPAM may still open and close the weapon menu
        if s.open_menu("weapon_"):      # ESC does not close it, the weapon must be chosen
            s.click(zpamtest.BOLT_ACTION)
            time.sleep(0.5)
        s.close_menus()
        s.cmd("key ESCAPE")
        opened = wait_until(lambda: s.open_menu("ingame_scoreboard"), 3)
        if opened:
            break
    s.check(opened, "the ESC menu has the scoreboard (%s)" % [name for name, _ in s.menus()[0]])
    time.sleep(0.5)
    return s.scoreboard_tabs()


def rgb(text):
    """"rrggbb" -> (r, g, b) 0 - 1 with 2 decimals, as the icon values of the command "scoreboard"."""
    return tuple(round(int(text[i:i + 2], 16) / 255.0, 2) for i in (0, 2, 4))


def player_colors(s):
    """The human (team 1, allies) sees the colors of his mates: on the rows and as the arrow in the column color,
    smaller than the other icons; the enemies have none and an empty cell."""
    players = s.players()
    clients = {p["client"]: login for login, p in players.items()}

    def ready(rows):
        return sum(1 for r in rows.values() if r["team"] == "allies" and "@" in r["values"].get("color", "")) == 5
    rows = s.scoreboard_rows(ready, 5)
    mates = [r for r in rows.values() if r["team"] == "allies" and r["client"] >= 0]
    enemies = [r for r in rows.values() if r["team"] == "axis" and r["client"] >= 0]
    human = rows.get(players[HUMAN]["client"], {})
    s.check(human.get("color") == "ff1a33", "the human, the first of team 1, has red (%s)" % human.get("color"))
    colors = set(r["color"] for r in mates)
    s.check(len(mates) == 5 and "-" not in colors and len(colors) == 5, "the 5 players of team 1 have different colors: %s" %
            ", ".join("%s=%s" % (clients.get(r["client"]), r["color"]) for r in mates))
    wrong = [clients.get(r["client"]) for r in mates if r["color"] == "-" or
             r["values"].get("color") != "compass_friendly_w@%.2f,%.2f,%.2f" % rgb(r["color"])]
    s.check(not wrong, "team 1: the arrow in the color of the player, the full size of its cell (wrong: %s, e.g. %s)" %
            (wrong, mates[0]["values"].get("color") if mates else None))
    wrong = [clients.get(r["client"]) for r in enemies if r["color"] != "-" or r["values"].get("color", "") != ""]
    s.check(len(enemies) == 5 and not wrong, "team 2: no color, an empty cell of the arrow for the human (wrong: %s)" % wrong)


def wrong_side_colors(s):
    """tc-b1, the first of team 2 (red as the human), joins the side of team 1: the mates have different colors, the
    human (on the side of his match team) keeps red, tc-b1 gets a free color; back on his side the 5 mates of the human
    have their colors again."""
    def mates(count):
        def test(rows):
            found = [r for r in rows.values() if r["team"] == "allies" and r["client"] >= 0 and r["color"] != "-"]
            return found if len(found) == count else None
        return test

    players = s.players()
    clients = {p["client"]: login for login, p in players.items()}
    s.gsc("team tc-b1 allies")
    rows = s.scoreboard_rows(mates(6), 10)
    found = [r for r in rows.values() if r["team"] == "allies" and r["client"] >= 0]
    colors = {clients.get(r["client"]): r["color"] for r in found}
    s.check(len(found) == 6 and "-" not in colors.values() and len(set(colors.values())) == 6 and colors.get(HUMAN) == "ff1a33",
            "tc-b1 on the side of team 1: 6 mates with different colors, the human red (%s)" %
            ", ".join("%s=%s" % c for c in sorted(colors.items())))
    s.gsc("team tc-b1 axis")
    rows = s.scoreboard_rows(mates(5), 10)
    found = [r for r in rows.values() if r["team"] == "allies" and r["client"] >= 0]
    s.check(len(found) == 5 and len(set(r["color"] for r in found)) == 5, "tc-b1 back: the 5 mates of the human, different colors")


def join_again(s, what):
    """After a new map or a reconnect: the missing bots connect again, the human joins team 1; 5 vs 5."""
    wait_until(lambda: len(s.players()) >= 1 + len(zpamtest.BOTS), 15, 0.5)
    missing = [b for b in zpamtest.BOTS if b not in s.players()]
    if missing:
        s.gsc("bots " + " ".join(missing), 60)
    players = s.players()
    if players[HUMAN]["team"] not in ("allies", "axis"):
        s.human_join(s.team1_side())
    elif wait_until(lambda: s.open_menu("weapon_"), 3):     # a reconnect keeps the side, zPAM asks for the weapon
        s.click(zpamtest.BOLT_ACTION)
        time.sleep(0.5)

    def sides():
        players = s.players()
        playing = [p for p in players.values() if p["team"] in ("allies", "axis") and p["state"] == "playing"]
        return players if len(playing) == 10 else None
    players = wait_until(sides, 40, 0.3) or s.players()
    s.check(sum(1 for p in players.values() if p["team"] in ("allies", "axis")) == 10, "%s: 5 vs 5 play (%s)" % (what,
            ", ".join("%s=%s" % (k, v["team"]) for k, v in sorted(players.items()))))


def wait_map(s, name, timeout=120):
    """The next map is loaded and the human is in its ready-up."""
    s.check(wait_until(lambda: s.dvar("mapname") == name, timeout, 0.5), "the map %s is loaded" % name)
    s.check(wait_until(lambda: "cl_ingame=1" in " ".join(s.cmd("!state")), 90, 0.5), "the human is in the game on %s" % name)
    s.wait_state(lambda st: st.get("readyup") == "1", 90, "the ready-up of %s" % name)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--keep", action="store_true", help="do not quit the game at the end")
    args = parser.parse_args()

    with zpamtest.Session("maps", keep=args.keep, match=MATCH) as s:
        s.start()
        s.add_players()

        # --- Map 1
        player_colors(s)
        wrong_side_colors(s)
        player_colors(s)
        saved, shown, tabs = esc_tabs(s)
        s.check(saved == 0 and not tabs, "map 1: no buttons of maps in the ESC menu (%d saved, %s)" % (saved, [t["text"] for t in tabs]))
        s.scoreboard_shot("01_map1_colors")
        s.close_menus()

        s.ready_all("map 1, first half")
        s.win_round("team1", "map 1, round 1")
        s.wait_state(lambda st: st["readyup"] == "1" and st["halftime"] == "1", 60, "map 1, halftime ready-up")
        s.ready_all("map 1, second half")

        # A bot of team 2 leaves in the last round: his red row is in the saved scoreboard
        s.wait_state(lambda st: st["readyup"] == "0" and st["ended"] == "0" and st["state"] == "playing", 90, "map 1, round 2 start")
        s.gsc("disconnect tc-b5")
        s.check(wait_until(lambda: "tc-b5" not in s.players(), 10, 0.2), "tc-b5 disconnected")
        s.win_round("team1", "map 1, round 2", killed=4)

        # --- Map 2: the button of map 1
        wait_map(s, "mp_burgundy_fix")
        join_again(s, "map 2")
        saved, shown, tabs = esc_tabs(s)
        texts = [t["text"] for t in tabs]
        s.check(saved == 1 and len(tabs) == 2 and texts[0] == FIRST_MAP_LABEL and tabs[1]["snapshot"] == 0 and tabs[1]["selected"],
                "map 2: the buttons [%s] [the map now] (%d saved, %s)" % (FIRST_MAP_LABEL, saved, texts))
        if len(tabs) == 2:
            s.screenshot("02_map2_buttons")
            s.cmd("click %g %g" % (s.click_x(tabs[0]["x"]), tabs[0]["y"]))
            s.check(wait_until(lambda: s.scoreboard_tabs()[1] == tabs[0]["snapshot"], 3), "a click shows the scoreboard of map 1")
            head, rows = s.scoreboard(drawn=True)
            playing = [r for r in rows if r["team"] in ("allies", "axis")]
            left = [r for r in playing if r["client"] < 0 and r["background"]]
            s.check(head is not None and head["score"] == (0, 2) and head["allies"] == 2,
                    "map 1: the score allies:axis 0:2, team 1 played axis (%s)" % head)
            s.check(len(playing) == 10 and len(left) == 1, "map 1: 9 players and the red row of tc-b5 (%d rows, %d red)" % (len(playing), len(left)))
            # The end of the map has no icons of the players: no arrows, dead icons, ready-up, match problems, marks
            icons = ["%s=%s" % (r["name"], r["values"][c]) for r in playing
                     for c in ("mark", "color", "status", "readyup", "match_problem") if r["values"].get(c)]
            s.check(not icons, "map 1: no icons of the players, the red row only red (%s)" % icons)
            s.check(head is not None and head["rounds"] >= 2, "map 1: the progress has the rounds (%s)" % (head and head["rounds"]))
            s.screenshot("03_map1_snapshot")
        s.close_menus()

        # The round restart of the halftime and a reconnect keep the button
        s.ready_all("map 2, first half")
        s.win_round("team1", "map 2, round 1")
        s.wait_state(lambda st: st["readyup"] == "1" and st["halftime"] == "1", 60, "map 2, halftime ready-up")
        saved, shown, tabs = esc_tabs(s)
        s.check(saved == 1 and len(tabs) == 2, "map 2, halftime: the button stays (%d saved, %s)" % (saved, [t["text"] for t in tabs]))
        s.close_menus()

        s.cmd("reconnect")
        time.sleep(2)
        s.check(wait_until(lambda: "cl_ingame=1" in " ".join(s.cmd("!state")), 60, 0.5), "the human reconnected")
        join_again(s, "map 2, reconnect")
        saved, shown, tabs = esc_tabs(s)
        s.check(saved == 1 and len(tabs) == 2 and tabs[0]["text"] == FIRST_MAP_LABEL,
                "map 2, after the reconnect: the button stays (%d saved, %s)" % (saved, [t["text"] for t in tabs]))
        s.close_menus()

        s.ready_all("map 2, second half")
        s.win_round("team1", "map 2, round 2")

        # --- The end of the match: no match, no buttons
        # The listen server stops after the match, the human starts a map without a match: the id of the match differs
        s.wait_match_finished(120)
        time.sleep(3)
        s.cmd("map mp_toujane_fix")
        s.check(wait_until(lambda: "cl_ingame=1" in " ".join(s.cmd("!state")), 90, 0.5), "after the match: a map without a match")
        s.wait_state(lambda st: st.get("readyup") == "1", 90, "the ready-up without a match")
        saved, shown, tabs = esc_tabs(s)
        s.check(saved == 0 and not tabs, "after the match: no saved scoreboards, no buttons (%d, %s)" % (saved, [t["text"] for t in tabs]))
        s.close_menus()

    return s.exit_code()


if __name__ == "__main__":
    sys.exit(main())
