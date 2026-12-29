"""
Scoreboard test: the scoreboard of CoD2x in the gametypes other than SD (SD is in test_match_fast / test_match_long).
One game per gametype, each in tests/results/scoreboard_<gametype>:

  1. 9 bots with match logins and the human (tc-a1, clicks in the menus) join, the scoreboard has the columns of the
     gametype in the order empty place, status, ready-up, name, mark (the arrow of the player color in its place), match problem,
     statistics, ping, and all 10 players (DM: in no
     team); the icon of a match problem only when the player has one (DM: all, a wrong team), then the column is drawn;
     TAB has only the score (not DM, TDM), the kills and the deaths of the statistics, the ESC menu all of them (RE: 6,
     CTF: + the flags taken and returned, DM: + the series)
  2. The human opens the context menu of a player in the scoreboard of the ESC menu: his name, his name in the match,
     the match info, no RCON items, then he logs in to RCON (rcon login) and the submenu RCON is there
  3. Team gametypes: he marks an enemy as sniper (a click on the enemy in the scoreboard, then the item)
  4. He kicks a bot (rcon/kick) and kicks another one with a temporary ban (rcon/ban); the kicked players have a red
     row of a player that left; the bots come back (with new names, a bot can not be told by its name)
  5. DM, TDM: the map of 1 minute ends, the scoreboard of the end of the map has the best player in the group "best"
     RE: round 1 is played, the scoreboard shows it in the row of the played rounds; the red rows of the first
     ready-up are gone (the match starts from zero)
  Strat (no test rules and no driver there): zPAM adds 4 bots (scr_bots_add), the human joins, all are in the table
  nomatch: SD without a match - the column of the match is not drawn (TAB 3 statistics, the ESC menu 8), the context
  menu has no match items, kick

Usage (64-bit Python, a debug build of CoD2x in D:/CoD2x or $COD2X):
  python tests/test_scoreboard.py [gametype ...]       (default: dm tdm ctf hq htf re strat nomatch; also sd)
Every gametype has the screenshot 01_esc_menu.png of the scoreboard in the ESC menu.
Exit code 0 = all checks passed, 1 = a check failed, 2 = the game crashed.
"""

import argparse
import sys
import time

sys.dont_write_bytecode = True
import zpamtest  # noqa: E402
from zpamtest import BOTS, wait_until  # noqa: E402

GAMETYPES = ["dm", "tdm", "ctf", "hq", "htf", "re", "strat", "nomatch"]
# All columns: the empty place, the status, the ready-up, the name, the match problem, the statistics, the ping, 5 hidden ones for the context
# menu (+ the mark in team gametypes)
COLUMNS = {"sd": 25, "re": 23, "dm": 17, "tdm": 18, "ctf": 22, "strat": 12}     # hq, htf: + score, kills, deaths, the mark, the color = 20 (with the copies of TAB, "tab_")
DRAWN = ["space", "mark", "color", "status", "readyup", "name"]   # the first columns (in the ready-up), then the match problem, the statistics, the ping
TAB_STATS = ["score", "kills", "deaths"]        # TAB is simple as the original, the menus and the end of the map have all statistics
NO_SCORE = ("dm", "tdm")                         # the score of the game is the kills: no score
SD_STATS = TAB_STATS + ["assists", "hits", "grenades", "plants", "defuses"]
MENU_STATS = {"sd": SD_STATS, "re": TAB_STATS + ["assists", "hits", "grenades"], "dm": ["kills", "deaths", "series"],
              "tdm": ["kills", "deaths"], "ctf": TAB_STATS + ["flags_taken", "flags_returned"]}     # the others: TAB_STATS
END_OF_MAP = ("dm", "tdm")     # played to the end of the map (1 minute)


def join(s):
    """9 bots and the human (clicks) join, DM: everyone plays, else 5 vs 5."""
    result = s.gsc("bots " + " ".join(BOTS), 60)
    s.check(result.get("added") == str(len(BOTS)), "%s bots added" % result.get("added"))
    s.human_join("allies")

    def playing():
        players = s.players()
        return players if sum(1 for p in players.values() if p["state"] == "playing") == 10 else None
    players = wait_until(playing, 30, 0.2) or s.players()
    s.check(sum(1 for p in players.values() if p["state"] == "playing") == 10,
            "10 players play: %s" % ", ".join("%s=%s" % (k, v["team"]) for k, v in sorted(players.items())))
    return players


def check_table(s, gametype):
    head = s.scoreboard()[0] or {}
    columns = COLUMNS.get(gametype, 20)
    s.check(head.get("active") == 1 and head.get("columns") == columns, "scoreboard: %s columns (expected %d)" % (head.get("columns"), columns))
    teams = ("none",) if gametype == "dm" else ("allies", "axis")
    rows = s.scoreboard_rows(lambda rows: sum(1 for r in rows.values() if r["team"] in teams) == 10)
    players = [r for r in rows.values() if r["team"] in teams]
    s.check(len(players) == 10, "scoreboard: 10 players in %s" % "/".join(teams))
    s.check(all(r["name"] and r["values"]["ping"] != "" for r in players), "scoreboard: the names and pings (CoD2x)")
    s.check(all(r["values"]["readyup"].startswith("party_") and not r["values"]["status"].startswith("party_") for r in players),
            "scoreboard: ready-up icons in their own column, not in the status (%s)" % sorted(set(r["values"]["readyup"] for r in players)))
    # DM: the match info says the players are in a wrong team (a match of two teams), else all are ok: no icon
    state = "zpam_icon_match_error" if gametype == "dm" else ""
    s.check(all(r["values"]["match_problem"] == state and r["values"]["match_name"] not in ("", "-") for r in players),
            "scoreboard: the match problem of every player is '%s' (%s)" % (state, sorted(set(r["values"]["match_problem"] for r in players))))
    tab = s.scoreboard_columns("tab")
    drawn = plain(tab)
    first = [c for c in DRAWN if c not in ("mark", "color")] if gametype == "dm" else DRAWN     # DM: no mark, no color
    s.check(drawn[:len(first)] == first and drawn[-1] == "ping" and ("match_problem" in drawn) == (gametype == "dm"),
            "scoreboard: the drawn columns (%s)" % drawn)
    tab_stats = TAB_STATS[1:] if gametype in NO_SCORE else TAB_STATS
    s.check(stats_of(drawn) == tab_stats and all(c.startswith("tab_") for c in tab[len(first):] if c != "match_problem"),
            "scoreboard: TAB has only its copies of the score, the kills, the deaths and the ping (%s)" % tab)
    menu = s.scoreboard_columns("menu")
    s.check(menu[:len(first)] == first and stats_of(menu) == MENU_STATS.get(gametype, TAB_STATS),
            "scoreboard: the ESC menu has all statistics (%s)" % stats_of(menu))
    if gametype != "dm":
        # The arrows are drawn in the place of the marks (column.cell): "column color x 12.0 width 13.0 cell mark"
        places = {l.split()[1]: l.split()[2:] for l in s.cmd("scoreboard") if l.startswith(("column mark ", "column color "))}
        mark, color = places.get("mark", []), places.get("color", [])
        s.check(color[-2:] == ["cell", "mark"] and color[:4] == mark[:4],
                "scoreboard: the arrows are in the place of the marks (mark %s, color %s)" % (mark, color))
    if gametype != "re":
        score = (lambda r: True) if gametype in NO_SCORE else (lambda r: r["values"]["score"] != "")
        s.check(all(score(r) and r["values"]["deaths"] != "" for r in players), "scoreboard: the score and deaths of the game")
    s.scoreboard_shot("01_tab", lambda rows: len(rows) >= 10)
    esc_shot(s, gametype)


def esc_shot(s, gametype):
    """The scoreboard of the ESC menu (all statistics of the gametype, the match info under the table)."""
    s.close_menus()
    s.cmd("key ESCAPE")
    s.check(wait_until(lambda: s.open_menu("ingame_scoreboard"), 3), "%s: the ESC menu has the scoreboard" % gametype)
    s.cmd("set cl_noprint 1")       # no console lines in the corner
    time.sleep(4)
    s.screenshot("01_esc_menu")
    s.cmd("set cl_noprint 0")
    s.close_menus()


def check_admin(s):
    """The RCON items of the context menu only after the RCON login."""
    items = s.scoreboard_open_context("tc-b1")
    order = [p for p in items if "/" not in p and p != "-"]
    s.check(order[:3] == ["name", "match_name", "match"] and "rcon" not in items,
            "context menu: the name, the match name, the match info, no RCON items before the RCON login (%s)" % list(items))
    s.check(items.get("match_name", {}).get("text") == "B1", "context menu: the match name of tc-b1 (%s)" % items.get("match_name", {}).get("text"))
    s.screenshot("02_context_menu")
    s.close_menus()
    s.rcon_login()
    items = s.scoreboard_open_context("tc-b1")
    s.check("rcon" in items, "context menu: the RCON items after the RCON login")
    s.contextmenu_click("rcon")
    s.screenshot("02_context_rcon")
    s.close_menus()


def check_actions(s, gametype):
    # Marks of an enemy (team gametypes)
    if gametype != "dm":
        row = s.scoreboard_menu_action("tc-b1", "sniper", lambda row: zpamtest.icon_name(row.get("values", {}).get("mark")) == "zpam_icon_sniper")
        s.check(zpamtest.icon_name(row.get("values", {}).get("mark")) == "zpam_icon_sniper", "scoreboard: tc-b1 marked as sniper (%s)" % zpamtest.icon_name(row.get("values", {}).get("mark")))
        s.screenshot("03_mark")
        s.close_menus()

    # Kick and ban of a teammate (DM: of anybody)
    kicked = []
    for login, path, log in (("tc-a5", "rcon/kick", "SB_KICK"), ("tc-a4", "rcon/ban", "SB_BAN")):
        mark = s.games.mark()
        kicked.append(s.scoreboard_rows(lambda rows: True).get(s.players()[login]["client"], {}).get("name"))
        s.scoreboard_menu_action(login, path, lambda row: not row)
        gone = wait_until(lambda: login not in s.players(), 5, 0.2)
        s.check(gone and s.games.find(r"%s;" % log, mark), "scoreboard: %s %s by the item %s" % (login, "kicked" if log == "SB_KICK" else "banned", path))
        s.close_menus()
    rows = s.scoreboard_rows(lambda rows: all("left %s" % n in rows for n in kicked))
    lefts = [rows.get("left %s" % n, {}).get("backgrounds", {}).get("left", "") for n in kicked]
    s.check(all(b.startswith("ff3333/") for b in lefts), "scoreboard: the kicked players have red rows (%s %s)" % (kicked, lefts))
    s.scoreboard_shot("04_after_kick")

    # They come back (with new names: their red rows stay), the match needs 5 vs 5
    s.gsc("bots tc-a5 tc-a4", 60)
    back = wait_until(lambda: all(s.players().get(l, {}).get("state") == "playing" for l in ("tc-a5", "tc-a4")), 20, 0.5)
    s.check(back, "the kicked bots are back")
    return kicked


def check_end(s, gametype, kicked):
    if gametype in END_OF_MAP:
        s.ready_all("map")
        s.wait_state(lambda st: st["state"] == "intermission", 120, "end of the map")
        rows = s.scoreboard_rows(lambda rows: any(r["team"] == "best" for r in rows.values()), 5)
        best = [r["name"] for r in rows.values() if r["team"] == "best"]
        s.check(len(best) == 1 and "best" in s.scoreboard_headings, "scoreboard at the end of the map: the best player in the group of the best players (%s)" % best)
        icons = ["%s=%s" % (r["name"], r["values"][c]) for r in rows.values()
                 for c in ("mark", "color", "status", "readyup", "match_problem") if r["values"].get(c)]
        s.check(not icons, "scoreboard at the end of the map: no icons of the players, also not on the red rows (%s)" % icons)
        s.screenshot("05_end_of_map")
    elif gametype == "re":
        s.ready_all("first half")
        s.win_round("team1", "round 1")              # team 2 (5 players) is killed
        head = wait_until(lambda: (lambda h: h if h and h["rounds"] >= 1 else None)(s.scoreboard()[0]), 10) or s.scoreboard()[0] or {}
        s.check(head.get("rounds", 0) >= 1, "scoreboard: the row of the played rounds (%s rounds of a half)" % head.get("rounds"))
        s.wait_state(lambda st: st["played"] == "1", 30, "round 2")
        # The kicks were in the first ready-up: the match starts from zero, without the players that left before it
        rows = s.scoreboard_rows(lambda rows: not any("left %s" % n in rows for n in kicked))
        s.check(not any("left %s" % n in rows for n in kicked), "scoreboard: the red rows of the first ready-up are removed when the match starts")
        s.scoreboard_shot("05_round_played")


def plain(drawn):
    """The drawn columns without the prefix of the copies of TAB ("tab_score" = "score")."""
    return [c[4:] if c.startswith("tab_") else c for c in drawn]


def stats_of(drawn):
    """The columns of the statistics of the drawn columns."""
    return [c for c in plain(drawn) if c not in DRAWN + ["match_problem", "ping"]]


def run_nomatch(keep):
    """SD without a match: the same scoreboard without the columns and the items of the match."""
    with zpamtest.Session("scoreboard_nomatch", keep=keep, gametype="sd", match=None) as s:     # the rules of the fast test
        s.start()
        join(s)
        head = s.scoreboard()[0] or {}
        s.check(head.get("columns") == 25, "no match: %s columns (expected 25, the one of the match is empty)" % head.get("columns"))
        rows = s.scoreboard_rows(lambda rows: len(rows) == 10)
        s.check(len(rows) == 10 and all(r["values"]["match_problem"] == "" and r["values"]["match_name"] == "" for r in rows.values()),
                "no match: no player has a value in the columns of the match")
        s.check(s.scoreboard_footer("match") == "" and "missing" not in s.scoreboard_headings,
                "no match: no match info under the table, no group of missing players (%s)" % s.scoreboard_headings)
        drawn = s.scoreboard_columns("tab")
        s.check(drawn == DRAWN + ["tab_" + c for c in TAB_STATS + ["ping"]], "no match: the columns of TAB (%s)" % drawn)
        drawn = s.scoreboard_columns("menu")
        s.check(drawn == DRAWN + SD_STATS + ["ping"], "no match: the columns of the ESC menu (%s)" % drawn)
        s.scoreboard_shot("01_tab")
        esc_shot(s, "nomatch")
        items = s.scoreboard_open_context("tc-b1")
        s.check("match" not in items and "match_name" not in items and "sniper" in items and "rcon" not in items,
                "no match: the context menu has no match items (%s)" % list(items))
        s.screenshot("02_context_menu")
        s.close_menus()
        s.rcon_login()
        name = s.scoreboard_rows(lambda rows: True).get(s.players()["tc-a5"]["client"], {}).get("name")
        mark = s.games.mark()
        s.scoreboard_menu_action("tc-a5", "rcon/kick", lambda row: not row)
        s.check(wait_until(lambda: "tc-a5" not in s.players(), 5, 0.2) and s.games.find(r"SB_KICK;", mark), "no match: tc-a5 kicked")
        rows = s.scoreboard_rows(lambda rows: "left %s" % name in rows)
        s.check(rows.get("left %s" % name, {}).get("background"), "no match: the red row of tc-a5 (%s)" % name)
        s.scoreboard_shot("03_after_kick")
    return s.exit_code()


def run_strat(keep):
    """Strat: no statistics, the players are in the table by their status."""
    with zpamtest.Session("scoreboard", keep=keep, gametype="strat") as s:
        s.start()
        s.human_join("allies")
        rows = {}
        for _ in range(8):      # addtestclient fails for a while after the start of the map
            s.cmd("set scr_bots_add %d" % (5 - max(len(rows), 1)))
            rows = s.scoreboard_rows(lambda rows: len(rows) == 5, 4)
            if len(rows) >= 5:
                break
        head = s.scoreboard()[0] or {}
        s.check(head.get("columns") == COLUMNS["strat"], "strat: %s columns (expected %d)" % (head.get("columns"), COLUMNS["strat"]))
        s.check(len(rows) == 5 and all(r["name"] for r in rows.values()), "strat: the human and 4 bots are in the table (%d rows)" % len(rows))
        s.scoreboard_shot("01_tab")
        esc_shot(s, "strat")
    return s.exit_code()


def run(gametype, keep):
    with zpamtest.Session("scoreboard", keep=keep, gametype=gametype, match=zpamtest.MATCH_ID) as s:
        s.start()
        join(s)
        check_table(s, gametype)
        check_admin(s)
        kicked = check_actions(s, gametype)
        check_end(s, gametype, kicked)
    return s.exit_code()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("gametypes", nargs="*", default=GAMETYPES, help="the gametypes to test")
    parser.add_argument("--keep", action="store_true", help="do not quit the game at the end")
    args = parser.parse_args()

    codes = {}
    for gametype in args.gametypes:
        print("===== %s" % gametype, flush=True)
        if gametype == "strat":
            codes[gametype] = run_strat(args.keep)
        elif gametype == "nomatch":
            codes[gametype] = run_nomatch(args.keep)
        else:
            codes[gametype] = run(gametype, args.keep)
    print("results: %s" % ", ".join("%s=%s" % (g, "PASS" if c == 0 else "FAIL") for g, c in codes.items()))
    return max(codes.values()) if codes else 1


if __name__ == "__main__":
    sys.exit(main())
