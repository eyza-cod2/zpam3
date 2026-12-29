"""
Screenshots of the scoreboard for the README: the states described in README.md (Scoreboard menu), in a real SD match
of the comp rules (MR12, the round length of the rules), in an English game without the snowman event. The players have
the names of two legendary CoD2 teams (eSuba and TEK-9, the tags in CoD2x colors; the human is
eSuba.luckeR HAL3000, match player A1); a
second game client "Streamer" (no match login) is the
streamer in round 13 (with a streamer the round end waits for his replay). The rounds are played fast: a side is killed
as soon as the round is live. With checks that the screenshot shows what it should.

  match_info   ready-up, before the players join: the team menu, the group "Missing players" (a row of each team, the names in red), the match
               info and the rules of the Score and Hits under the table
  readyup      TAB in the ready-up: the ready-up column (some players ready)
  context_menu ESC menu, live round 1: the context menu of an enemy with the match info, the marks and the submenu RCON
  live         TAB, live round 1: an enemy marked as sniper and one as shotgun, dead players, the enemy values hidden
  progress     TAB, live round 13 (7:5 after the first half): the match progress, a player that left in the round (red
               row) and is missing in the match (group "Missing players")
  xray         the start of round 13, the streamer client follows the human with XRAY on (X key), the enemies behind the
               wall in front of him, both teams in the HUD of the streamer and the radar (images/zpam414_xray.png)
  streamer     then the streamer menu of the streamer client (TAB), without the hints, all 10 players, before any kill: he
               sees all values, his own row only the ping
  end_of_map   the end of the map 13:5: everybody sees everything, the best players (top player, grenade expert)

The screenshots are in tests/results/screenshots (the size of the game window); --images writes them also into
images/zpam414_scoreboard_<name>.png in the size of the other README images (1280x720).

Usage (64-bit Python, Pillow, a debug build of CoD2x in D:/CoD2x or $COD2X):
  python tests/test_screenshots.py [--images] [--keep]
Exit code 0 = all checks passed, 1 = a check failed, 2 = the game crashed.
"""

import argparse
import os
import re
import sys
import time

sys.dont_write_bytecode = True
import zpamtest  # noqa: E402
from zpamtest import BOTS, HUMAN, wait_until  # noqa: E402

IMAGES = os.path.join(zpamtest.REPO, "images")
IMAGE_SIZE = (1280, 720)
ENGLISH = ["+set", "loc_textLanguage", "english"]       # the README is in English
# The players with the clan tags of their match teams (eSuba in blue, TEK-9 in the red of its logo), white nicks:
# &4eSuba$4.^7luckeR $4HAL3000 (&4 sky, $4 navy), ^1tek9&1.Steelpad ^7dAvyYyYYY (^1 red, &1 coral).
# At most 31 characters with the codes (MAX_NETNAME of the server).
# No "|" (the separator of the values in the console command "scoreboard"), no "~" (a space of the driver command bots).
TAG1, TAG2 = "&4eSuba$4.^7", "^1tek9&1.Steelpad ^7"
HUMAN_NAME = TAG1 + "luckeR $4HAL3000"                                          # tc-a1
NAMES = dict(zip(BOTS, [TAG1 + n + " $4HAL3000" for n in ("street", "BLX", "plague", "NiO")] +
                       [TAG2 + n for n in ("dAvyYyYYY", "fRiJeC", "moMa", "MITOX3", "OZWALD")]))   # tc-a2 .. tc-a5, tc-b1 .. tc-b5
assert all(len(n) <= 31 for n in [HUMAN_NAME] + list(NAMES.values()))
MATCH = "zpam-5v5-screenshots"       # the players of zpam-5v5, the teams eSuba and TEK-9
GRENADE = "frag_grenade_british_mp"        # tc-a4 (team 1) kills with grenades: the grenade expert needs 4 kills
# Winners of the rounds 2 - 12 (round 1: team 1): 7:5 at the halftime; the second half team 1 wins 6 rounds -> 13:5
FIRST_HALF = ["team2", "team1", "team1", "team2", "team1", "team2", "team1", "team2", "team1", "team2", "team1"]


def plain_name(name):
    """The name without its color codes (^N, CoD2x $N &N @N)."""
    return re.sub(r"[\^$&@][0-9]", "", name or "")


class Shots:
    """Screenshots of the session (or of the streamer client), with --images also into images/ for the README."""

    def __init__(self, s, images):
        self.s = s
        self.images = images
        self.saved = []

    def take(self, name, tab=False, until=None, client=None, image=None):
        """image: the name in images/ (default zpam414_scoreboard_<name>)."""
        if tab:
            self.s.scoreboard_shot(name, until)
        else:
            # No console lines in the top left corner (the TAB scoreboard hides them): no new prints until the old ones
            # are gone (con_notifytime does not change them)
            game = client or self.s
            game.cmd("set cl_noprint 1")
            time.sleep(4)
            game.screenshot(name)
            game.cmd("set cl_noprint 0")
        path = os.path.join(self.s.out, name + ".png")
        if not self.s.check(os.path.exists(path), "screenshot %s" % name):
            return
        if self.images:
            from PIL import Image
            target = os.path.join(IMAGES, "%s.png" % (image or "zpam414_scoreboard_" + name))
            Image.open(path).convert("RGB").resize(IMAGE_SIZE, Image.LANCZOS).save(target, optimize=True)
            self.saved.append(target)


def footer_lines(s, name):
    return [line for line in s.scoreboard_footer(name).splitlines() if line.strip()]


TAB_STATS = ["score", "kills", "deaths"]        # TAB is simple as the original
SD_STATS = TAB_STATS + ["assists", "hits", "grenades", "plants", "defuses"]     # the menus and the end of the map


def stats_of(drawn):
    """The columns of the statistics of the drawn columns."""
    drawn = [c[4:] if c.startswith("tab_") else c for c in drawn]     # the copies of TAB
    return [c for c in drawn if c not in ("space", "mark", "color", "status", "readyup", "name", "match_problem", "ping")]


def footer_places(s):
    """Where the sections under the table are shown: {name: letters t TAB, m menu, i end of the map}."""
    return {name: where for name, (where, _) in s.scoreboard_footers.items()}


def only_match_info(s):
    """The section "match" under the table has only the info of the match: the match and its id in one line, no warnings."""
    lines = footer_lines(s, "match")
    return len(lines) == 1 and lines[0].startswith("**Match:**") and "  |  **Match ID:**" in lines[0]


def missing_rows(s, count):
    """The names of the missing players when there are count of them (a row of each team)."""
    rows = s.scoreboard_rows(lambda rows: len(zpamtest.missing_players(rows)[0]) == count)
    return zpamtest.missing_players(rows)[0]


def streamer_tab(c, wanted):
    """TAB in the streamer menu until ui_scoreboard_visible is the wanted value (see test_match_fast.py)."""
    for _ in range(3):
        c.cmd("key TAB")
        if wait_until(lambda: c.dvar("ui_scoreboard_visible") == wanted, 2):
            return True
    return False


def kill(s, attacker, victim, grenade=False):
    if grenade:
        s.gsc("damage %s %s 200 MOD_GRENADE_SPLASH %s" % (attacker, victim, GRENADE))
    else:
        s.gsc("kill %s %s" % (attacker, victim))


def wait_live(s, what):
    return s.wait_state(lambda st: st["live"] == "1" and st["ended"] == "0" and st["readyup"] == "0" and st["timeout"] == "0",
                        90, "live round (%s)" % what)


def playing(s):
    """The number of the players in a team that play."""
    return sum(1 for p in s.players().values() if p["team"] in ("allies", "axis") and p["state"] == "playing")


def add_players(s):
    """The 9 bots with their names, the human joins team 1 (allies); 5 vs 5."""
    result = s.gsc("bots " + " ".join("%s:%s" % (login, NAMES[login].replace(" ", "~")) for login in BOTS), 60)
    s.check(result.get("added") == str(len(BOTS)), "%s bots added" % result.get("added"))
    s.human_join("allies")
    s.check(wait_until(lambda: playing(s) == 10, 30, 0.2), "5 vs 5 in the game (%d)" % playing(s))
    expected = sorted(plain_name(n) for n in [HUMAN_NAME] + list(NAMES.values()))
    tagged = lambda rows: sum(1 for r in rows.values() if plain_name(r["name"]) in expected) == 10
    rows = s.scoreboard_rows(tagged)
    names = sorted(plain_name(r["name"]) for r in rows.values() if r["team"] in ("allies", "axis"))
    s.check(names == expected, "the players have their names with the clan tags (%s)" % names)


def add_streamer(s):
    """The second game client joins as a streamer (the button of its team menu); no match login: not in the match."""
    streamer = zpamtest.Client(s, "streamer", "Streamer", ENGLISH)
    streamer.start()
    streamer.human_streamer()
    s.check(wait_until(lambda: any(p["team"] == "streamer" for p in s.players().values()), 10, 0.2), "the client Streamer is a streamer")
    rows = s.scoreboard_rows(lambda rows: any(r["team"] == "streamer" and r["values"].get("status") == "compassping_enemyfiring" for r in rows.values()))
    row = [r for r in rows.values() if r["team"] == "streamer"]
    s.check(row and row[0]["values"].get("status") == "compassping_enemyfiring" and row[0]["values"].get("match_problem") == "",
            "the streamer has the recording icon and no match problem (%s)" % (row and row[0]["values"]))
    s.check(only_match_info(s), "the streamer is not a problem of the match (%s)" % s.scoreboard_footer("match").replace("\n", " / "))
    streamer.close_menus()
    return streamer


def close_streamer_hints(s, c):
    """The streamer menu without the hints: SPACE confirms the welcome hint in the middle and toggles the help of the keys
    on the right (zPAM shows it after the welcome hint), until both are hidden."""
    s.check(wait_until(lambda: c.open_menu("quickmessage_streamersystem_menu"), 5), "streamer: the streamer menu is open")
    def dvar(name):
        try:
            return c.dvar(name)
        except RuntimeError:
            return ""       # not set yet: not shown
    hidden = lambda: dvar("ui_spectatorsystem_keys") != "1" and dvar("ui_spectatorsystem_keysWelcome") != "1"
    for _ in range(3):
        if hidden():
            break
        c.cmd("key SPACE")
        wait_until(hidden, 2)
    s.check(hidden(), "streamer: no hints of the streamer menu (keys %s, welcome %s)" %
            (dvar("ui_spectatorsystem_keys"), dvar("ui_spectatorsystem_keysWelcome")))


def xray(s, streamer, shots):
    """The streamer follows the human, the enemies stand behind the wall in front of him: the XRAY of CoD2x (X key)
    with both full teams in the HUD of the streamer and the radar."""
    players = s.players()
    side = players[HUMAN]["team"]
    enemies = sorted(login for login, p in players.items() if p["team"] in ("allies", "axis") and p["team"] != side)
    hidden = 0
    for i, login in enumerate(enemies):
        try:
            hidden += "client" in s.gsc("hide %s %d" % (login, (i - len(enemies) // 2) * 80))
        except RuntimeError:
            pass        # no place behind the wall there: he stays at his spawn
    s.check(hidden >= 3, "xray: %d enemies behind the wall in front of the human" % hidden)
    # The teammates of the human too, at the sides (they would stand in the view): both team colors of the XRAY
    mates = sorted(login for login, p in players.items() if p["team"] == side and login != HUMAN)
    for login, offset in zip(mates, (-300, -240, 240, 300)):
        try:
            s.gsc("hide %s %d" % (login, offset))
        except RuntimeError:
            pass
    streamer.cmd("key MOUSE3")  # the auto-spectator off: it would switch to another player
    time.sleep(1.5)             # the line of the settings (Auto-spectator: OFF) is shown for a second
    streamer.cmd("key 1")       # follows the first player of team 1: the human
    time.sleep(1)
    streamer.cmd("key x")
    time.sleep(1)
    shots.take("xray", client=streamer, image="zpam414_xray")
    streamer.cmd("key x")
    time.sleep(1.5)             # the line of the settings (XRAY: off) is shown for a second


def streamer_scoreboard(s, streamer, shots):
    """TAB of the streamer: both full teams, all values; his own row only the ping."""
    human = s.players()[HUMAN]["client"]
    rows = s.scoreboard_rows()
    s.check(sum(1 for r in rows.values() if r["team"] in ("allies", "axis") and r["client"] >= 0) == 10 and
            "missing" not in s.scoreboard_headings, "streamer: 10 players, nobody missing (%s)" % s.scoreboard_headings)
    s.check(streamer_tab(streamer, "1"), "streamer: TAB shows the scoreboard")
    shots.take("streamer", client=streamer)
    s.check(streamer_tab(streamer, "0"), "streamer: TAB hides the scoreboard")


def play_round(s, winner, what, killed=5, grenade_victim=None):
    """A round: tc-a4 kills the grenade victim first (team 1 wins), then the losing side is killed."""
    if grenade_victim:
        wait_live(s, what)
        kill(s, "tc-a4", grenade_victim, grenade=True)
    return s.win_round(winner, what, killed)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--images", action="store_true", help="write the screenshots also into images/ for the README")
    parser.add_argument("--keep", action="store_true", help="do not quit the game at the end")
    parser.add_argument("--live", action="store_true", help="stop after the screenshot live (to tune the layout of the scoreboard)")
    args = parser.parse_args()

    with zpamtest.Session("screenshots", keep=args.keep, match=MATCH) as s:
        s.restore_name = zpamtest.profile_name()
        s.game_args = ENGLISH + ["+set", "name", HUMAN_NAME]
        shots = Shots(s, args.images)
        s.start()

        # --- Ready-up before the players join: the missing players, the match info and the rules (team menu)
        names = missing_rows(s, len(BOTS))
        s.check(len(names) == len(BOTS), "match_info: %d missing players in the group (%s)" % (len(names), names))
        s.check(only_match_info(s) and len(footer_lines(s, "rules")) == 2,
                "match_info: the match and its id without a warning and the 2 rules under the table (%s | %s)" %
                (s.scoreboard_footer("match").replace("\n", " / "), s.scoreboard_footer("rules").replace("\n", " / ")))
        own = s.scoreboard_rows().get(s.players()[zpamtest.HUMAN]["client"], {}).get("values", {})
        s.check(not own.get("color"), "match_info: no arrow of the player color without a side (%s)" % own.get("color"))
        s.close_menus()
        s.cmd("key ESCAPE")
        s.check(wait_until(lambda: s.open_menu("ingame_scoreboard", "team_"), 3), "match_info: the menu has the scoreboard")
        shots.take("match_info")
        s.close_menus()

        # --- Ready-up of 5 vs 5: some players are ready (TAB)
        add_players(s)
        s.rcon_login()
        for login in ("tc-a2", "tc-a4", "tc-a5", "tc-b1", "tc-b2", "tc-b5"):     # the human readies up in ready_all (the use key toggles it)
            s.gsc("ready " + login)
        ready = lambda rows: sum(1 for r in rows.values() if r["values"].get("readyup") == "party_ready") >= 6
        rows = s.scoreboard_rows(ready)
        s.check(ready(rows) and "missing" not in s.scoreboard_headings and only_match_info(s),
                "readyup: 6 players ready, no missing players, the match info without a warning (%s)" %
                sorted(set(r["values"].get("readyup") for r in rows.values())))
        shots.take("readyup", tab=True, until=ready)
        tab, menu = stats_of(s.scoreboard_columns("tab")), stats_of(s.scoreboard_columns("menu"))
        s.check(tab == TAB_STATS and menu == SD_STATS, "readyup: TAB has the score, kills, deaths, the menu all statistics (%s | %s)" % (tab, menu))
        places = footer_places(s)
        s.check(places.get("match") == "mi" and places.get("rules") == "m",
                "readyup: under the table: the match info in the menu and at the end of the map, the rules only in the menu, TAB none (%s)" % places)

        # --- Round 1 live: marks of enemies, the context menu, kills (team 1 = allies)
        s.ready_all("first half")
        wait_live(s, "round 1")
        for login, mark in (("tc-b1", "sniper"), ("tc-b4", "shotgun")):
            row = s.scoreboard_menu_action(login, mark, lambda row: zpamtest.icon_name(row.get("values", {}).get("mark")) == "zpam_icon_" + mark)
            s.check(zpamtest.icon_name(row.get("values", {}).get("mark")) == "zpam_icon_" + mark, "live: %s marked as %s" % (login, mark))
            s.close_menus()

        items = s.scoreboard_open_context("tc-b2")
        s.check(all(k in items for k in ("name", "match_name", "match", "sniper", "shotgun", "rcon")),
                "context_menu: name, match name, match info, marks, RCON (%s)" % [k for k in items if "/" not in k])
        s.contextmenu_click("rcon")
        s.check("rcon/kick" in s.contextmenu()[2], "context_menu: the submenu RCON is open")
        shots.take("context_menu")
        s.close_menus()

        kill(s, "tc-a2", "tc-b2")
        kill(s, "tc-b4", "tc-a3")
        kill(s, "tc-a4", "tc-b5", grenade=True)
        players = s.players()
        human, a3 = players[HUMAN]["client"], players["tc-a3"]["client"]
        dead = lambda rows: rows.get(a3, {}).get("values", {}).get("status") == "hud_status_dead"
        rows = s.scoreboard_rows(dead)
        enemies = [r for r in rows.values() if r["relation"] == "e" and r["team"] in ("allies", "axis")]
        s.check(len(enemies) == 5 and all(r["values"].get("score") == "-" for r in enemies) and rows.get(human, {}).get("values", {}).get("score") != "-",
                "live: the enemies show - in the team columns")
        s.check(dead(rows), "live: the dead teammate tc-a3 has the icon (%s)" % sorted(set(r["values"].get("status") for r in rows.values())))
        shots.take("live", tab=True)
        if args.live:
            return
        s.win_round("team1", "round 1", killed=3)

        # --- Rounds 2 - 12, fast -> halftime 7:5 (tc-a4 gets 2 more grenade kills, the 4th in round 13)
        grenades = {3: "tc-b1", 4: "tc-b2"}
        for i, winner in enumerate(FIRST_HALF):
            number = i + 2
            victim = grenades.get(number) if winner == "team1" else None
            play_round(s, winner, "round %d" % number, killed=4 if victim else 5, grenade_victim=victim)
        st = s.wait_state(lambda st: st["readyup"] == "1" and st["halftime"] == "1", 60, "halftime ready-up")
        s.check(s.score(st) == (7, 5), "halftime 7:5 (%d:%d)" % s.score(st))

        # The streamer only for the round 13: the round end waits for the replay (killcam) of a streamer
        streamer = add_streamer(s)

        # --- Round 13 live (team 1 = axis): a bot of team 2 leaves (a red row, missing in the match - in the ready-up it
        # would stop it), the progress (TAB of the human), the streamer menu (TAB of the streamer)
        s.ready_all("second half")
        # The streamer first, before the kills (an empty killfeed) and with all 10 players: a screenshot of the listen
        # server (the human) stops its frames for a moment, the client would show "Connection Interrupted"
        wait_live(s, "round 13")
        close_streamer_hints(s, streamer)
        xray(s, streamer, shots)
        streamer_scoreboard(s, streamer, shots)
        kill(s, "tc-a4", "tc-b5", grenade=True)
        b3client = s.players()["tc-b3"]["client"]
        b3name = s.scoreboard_rows(lambda rows: b3client in rows).get(b3client, {}).get("name")
        s.gsc("disconnect tc-b3")
        s.check(wait_until(lambda: "tc-b3" not in s.players(), 10, 0.2), "tc-b3 left the match")
        left = lambda rows: ("left " + str(b3name)) in rows
        rows = s.scoreboard_rows(left)
        head = s.scoreboard()[0] or {}
        s.check(left(rows) and rows["left " + str(b3name)]["background"], "progress: the red row of tc-b3 (%s)" % b3name)
        names = missing_rows(s, 1)
        s.check(names == ["B3"], "progress: tc-b3 is in the group of the missing players (%s)" % names)
        s.check(head.get("rounds") == 2, "progress: the 2 halves (%s sections)" % head.get("rounds"))

        shots.take("progress", tab=True, until=left)
        streamer.quit()
        s.check(wait_until(lambda: not any(p["team"] == "streamer" for p in s.players().values()), 15, 0.5), "the client Streamer left")
        s.win_round("team1", "round 13", killed=3)

        # --- Rounds 14 - 18 -> 13:5, the end of the map
        for number in range(14, 19):
            play_round(s, "team1", "round %d" % number, killed=4)
        s.wait_state(lambda st: st["state"] == "intermission", 60, "end of the map")
        rows = s.scoreboard_rows(lambda rows: sum(1 for r in rows.values() if r["team"] == "best") == 2, 5)
        s.check(all("-" not in r["values"].values() for r in rows.values() if r["team"] in ("allies", "axis")),
                "end_of_map: everybody sees all values")
        best = [r["name"] for r in rows.values() if r["team"] == "best"]
        s.check(len(best) == 2 and "best" in s.scoreboard_headings,
                "end_of_map: the top player and the grenade expert in the group of the best players (%s)" % best)
        s.check("missing" not in s.scoreboard_headings and only_match_info(s),
                "end_of_map: no missing players and no warning of the match (%s)" % s.scoreboard_headings)
        s.check(left(rows), "end_of_map: the red row of tc-b3 stays")
        drawn = stats_of(s.scoreboard_columns("last"))
        s.check(drawn == SD_STATS, "end_of_map: all statistics (%s)" % drawn)
        shots.take("end_of_map")

        data = s.wait_match_finished()
        s.check_result(data, 13, 5)

    for path in shots.saved:
        print("  " + os.path.relpath(path, zpamtest.REPO))
    return s.exit_code()


if __name__ == "__main__":
    sys.exit(main())
