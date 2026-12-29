"""
Shared parts of the zPAM match tests (tests/test_*.py): the current zPAM source runs in a real CoD2x game, a listen
server with the test client (the human, match login tc-a1) and 9 bots, in a match of the local match server.

    with zpamtest.Session("fast") as s:
        s.start()                       # builds the game folder, starts the match server and the game
        s.add_players()                 # 9 bots + the human join their sides, 5 vs 5
        s.ready_all()
        s.wait_state(lambda st: st["live"] == "1", 60, "round 1 live")
        s.check(ok, "what was checked")
    sys.exit(s.exit_code())

The game folder tests/game has hard links to the game IWDs of CoD2x (bin/windows/main), a copy of its profiles
and zpamNNN.iwd: the zPAM source with the files of tests/gsc over it:
  - _custom_rules.gsc  the timers and round limits of the test (pam_mode comp_custom, cvar zpam_test)
  - _zpam_test.gsc     the test driver: plays the bots through zPAM's code, answers commands (see its comment)
The CoD2x repository (D:/CoD2x, or the environment variable COD2X) gives the debug game (bin/windows/CoD2MP_s.exe
with a debug mss32.dll: the control pipe and the GSC method test_playerSetUserinfo exist only there), its control
pipe (tools/game_pipe.py) and the local match server (tools/match_server), here with the matches of tests/matches.
The environment variable COD2X_GAME runs CoD2MP_s.exe and mss32.dll of another folder (another build of CoD2x).

Results: tests/results/<test>/ - the checks, games_mp.log, console_mp.log, the match server log and the uploads.
"""

import json
import os
import re
import shutil
import socket
import subprocess
import sys
import time
import zipfile

TESTS = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(TESTS)
SOURCE = os.path.join(REPO, "source")
GSC = os.path.join(TESTS, "gsc")
MATCHES = os.path.join(TESTS, "matches")
GAME = os.path.join(TESTS, "game")
MAIN = os.path.join(GAME, "main")
RESULTS = os.path.join(TESTS, "results")

COD2X = os.environ.get("COD2X", "D:/CoD2x")
COD2X_GAME = os.path.join(COD2X, "bin", "windows")       # the game IWDs and the profiles
BIN = os.environ.get("COD2X_GAME", COD2X_GAME)              # CoD2MP_s.exe + the debug mss32.dll (another build)
EXE = os.path.join(BIN, "CoD2MP_s.exe")
MATCH_SERVER = os.path.join(COD2X, "tools", "match_server", "match_server.py")

sys.path.insert(0, os.path.join(COD2X, "tools"))
sys.dont_write_bytecode = True
import game_pipe  # noqa: E402

# The texts of the game are in the language of the test client (Czech): print them on a console with any code page
sys.stdout.reconfigure(encoding="utf-8", errors="replace")

HIDDEN = os.environ.get("ZPAM_TEST_WINDOW", "hidden") != "normal"    # ZPAM_TEST_WINDOW=normal: the window on the desktop


def game_windows(pid):
    """The visible top level windows of the process."""
    import ctypes
    from ctypes import wintypes
    user32 = ctypes.windll.user32
    found = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def each(hwnd, _):
        owner = wintypes.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value == pid and user32.IsWindowVisible(hwnd) and not user32.GetWindow(hwnd, 4):    # GW_OWNER: no dialogs
            found.append(hwnd)
        return True
    user32.EnumWindows(each, 0)
    return found


def startup_info():
    """The game starts without the focus (its window is shown inactive, SW_SHOWNOACTIVATE)."""
    if sys.platform != "win32":
        return None
    info = subprocess.STARTUPINFO()
    info.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    info.wShowWindow = 4
    return info


def lock_foreground(locked):
    """While the game starts, no process can take the focus (LockSetForegroundWindow): the game would take it when it
    creates its window again for the map. The user can still switch the windows. True if the lock is set."""
    if sys.platform != "win32":
        return False
    import ctypes
    return bool(ctypes.windll.user32.LockSetForegroundWindow(1 if locked else 2))     # LSFW_LOCK, LSFW_UNLOCK


def hide_window(pid):
    """The window of the game out of the desktop, without the focus. Not minimized: a minimized game draws no frames
    (no screenshots), its listen server runs slower and showing it again releases the keys (+scores)."""
    if not HIDDEN or sys.platform != "win32":
        return
    import ctypes
    from ctypes import wintypes

    class WINDOWPLACEMENT(ctypes.Structure):
        _fields_ = [("length", wintypes.UINT), ("flags", wintypes.UINT), ("showCmd", wintypes.UINT),
                    ("ptMinPosition", wintypes.POINT), ("ptMaxPosition", wintypes.POINT), ("rcNormalPosition", wintypes.RECT)]
    user32 = ctypes.windll.user32
    for hwnd in game_windows(pid):
        place = WINDOWPLACEMENT()
        place.length = ctypes.sizeof(WINDOWPLACEMENT)
        user32.GetWindowPlacement(hwnd, ctypes.byref(place))
        rect = place.rcNormalPosition
        width, height = rect.right - rect.left, rect.bottom - rect.top
        rect.left, rect.top = -20000, -20000
        rect.right, rect.bottom = rect.left + width, rect.top + height
        place.showCmd = 4               # SW_SHOWNOACTIVATE
        user32.SetWindowPlacement(hwnd, ctypes.byref(place))


MATCH_PORT = 28998          # not the 28999 of the CoD2x tests
NET_PORT = 28973
MATCH_ID = "zpam-5v5"
HUMAN = "tc-a1"
RCON_PASSWORD = "zpamtest"
BOTS = ["tc-a2", "tc-a3", "tc-a4", "tc-a5", "tc-b1", "tc-b2", "tc-b3", "tc-b4", "tc-b5"]
GAME_IWDS = re.compile(r"^(iw_|localized_|zpam_maps_v7)", re.IGNORECASE)

# Output of the console command "scoreboard" (debug CoD2x, src/mss32/scoreboard.cpp)
SB_HEAD = re.compile(r"^active (\d) columns (\d+) rounds (\d+) progress (\S+) (\S+)")     # the teams 1 and 2 of the progress
SB_HEADING = re.compile(r"^heading (\S+) score (\S+)")                    # the headings of the teams from the top
SB_ROW = re.compile(r"^row (-?\d+) team (\S+) relation (\S) color (\S+) backgrounds (\S*) values(.*)$")     # color: the player color the human got, rrggbb, - = none; backgrounds: |name=rrggbb/alpha|name= (none)
SB_FOOTER = re.compile(r"^footer (\S+) ([tmi]*) (.*)$")                     # a section under the table: where (TAB, menu, intermission)
SB_SNAPSHOTS = re.compile(r"^snapshots (\d+) drawn (-?\d+)")              # "scoreboard tabs": the saved scoreboards
SB_TAB = re.compile(r"^tab (-?\d+) selected (\d) x (-?[\d.]+) y (-?[\d.]+) text (.*)$")   # a button of a map under the scoreboard
SB_DRAWN = re.compile(r"^drawn (-?\d+) (\S+) width")             # a text drawn in the last draw: client, column
# Output of the console command "contextmenu" (debug CoD2x, src/mss32/context_menu.cpp): the open menu and its items
CM_MENU = re.compile(r"^menu (\S+) target (-?\d+)$")
CM_ITEM = re.compile(r"^item (\S+) state (\w) x (-?[\d.]+) y (-?[\d.]+) width ([\d.]+) lines (\d+) icon (\S+) text (.*)$")

# Items of the menus the human clicks (the text of a localized item is its key, in every language)
TEAM_BUTTON = {"allies": "MPUI_2_", "axis": "MPUI_3_"}                  # team menus: MPUI_2_BRITISH, MPUI_3_GERMAN, ...
BOLT_ACTION = ("button_enfield", "button_kar98k", "button_nagant", "button_m1garand")     # weapon menus: the bolt-action rifle of the nation (American: the M1 Garand, the Springfield has a scope)
MENU_ITEM = re.compile(r"^\s+(-?\d+)\s+(-?\d+)\s+(\S+)\s+(.*?)\s*$")     # an item of the command "menus": x y name text


def icon_name(value):
    """The name of the material of an icon value of the scoreboard, without its own color and size ("name@r,g,b*size")."""
    return (value or "").split("@")[0].split("*")[0]


def zpam_iwd_name():
    """zpamNNN.iwd by the version in default_mp.cfg, as zPAM's install check wants
    (sets _zpam "4.13" -> zpam413.iwd, a test version "4.13 TEST 1" -> zpam413_test1.iwd)."""
    with open(os.path.join(SOURCE, "default_mp.cfg"), encoding="utf-8", errors="replace") as f:
        m = re.search(r'sets\s+_zpam\s+"([^"]+)"', f.read())
    if not m:
        raise RuntimeError("no _zpam version in source/default_mp.cfg")
    number, _, test = m.group(1).lower().partition(" test ")
    return "zpam" + re.sub(r"[^0-9]", "", number) + ("_test" + test.strip() if test else "") + ".iwd"


def build_game():
    """tests/game: the game IWDs (hard links), the profiles, and zPAM with the test files."""
    os.makedirs(MAIN, exist_ok=True)
    for name in os.listdir(os.path.join(COD2X_GAME, "main")):
        src = os.path.join(COD2X_GAME, "main", name)
        dst = os.path.join(MAIN, name)
        # The old CoD2x iwd without version is not loaded by the game
        if not name.lower().endswith(".iwd") or not GAME_IWDS.match(name) or name == "iw_CoD2x_01.iwd" or os.path.exists(dst):
            continue
        try:
            os.link(src, dst)
        except OSError:
            shutil.copy2(src, dst)
    players = os.path.join(MAIN, "players")
    if not os.path.exists(players):
        shutil.copytree(os.path.join(COD2X_GAME, "main", "players"), players)

    for name in os.listdir(MAIN):
        if name.lower().startswith("zpam") and name.lower().endswith(".iwd") and not name.lower().startswith("zpam_maps"):
            os.remove(os.path.join(MAIN, name))
    iwd = os.path.join(MAIN, zpam_iwd_name())
    with zipfile.ZipFile(iwd, "w", zipfile.ZIP_DEFLATED) as z:
        files = {}
        for root in (SOURCE, GSC):              # the test files replace the ones of the source
            for folder, _, names in os.walk(root):
                for name in names:
                    path = os.path.join(folder, name)
                    files[os.path.relpath(path, root).replace("\\", "/")] = path
        for arc in sorted(files):
            if arc != "readme.txt":
                z.write(files[arc], arc)
    return iwd


class Log:
    """A log file of the game, read from a mark (its size before an action) on."""

    def __init__(self, path):
        self.path = path

    def mark(self):
        return os.path.getsize(self.path) if os.path.exists(self.path) else 0

    def since(self, mark=0):
        if not os.path.exists(self.path):
            return ""
        with open(self.path, "rb") as f:
            f.seek(mark)
            return f.read().decode("utf-8", "replace")

    def find(self, pattern, mark=0):
        return re.search(pattern, self.since(mark), re.MULTILINE)

    def wait(self, pattern, mark=0, timeout=30):
        """The first match of the regex after the mark; RuntimeError on timeout."""
        found = wait_until(lambda: self.find(pattern, mark), timeout)
        if not found:
            raise RuntimeError("timeout (%d s) waiting for /%s/ in %s" % (timeout, pattern, os.path.basename(self.path)))
        return found


def missing_players(rows):
    """The names of the missing players of the group "missing": a row of a match team "Team A - ^1A2, A3" (the team only
    with team names), sorted; and the rows themselves."""
    rows = [r for r in rows.values() if r["team"] == "missing"]
    names = []
    for r in rows:
        text = r["name"]
        if not text.startswith("^1"):
            text = text.split(" - ", 1)[-1]
        names += [n.strip() for n in re.sub(r"\^.", "", text).split(",") if n.strip()]
    return sorted(names), rows


def wait_until(func, timeout, interval=0.05):
    deadline = time.monotonic() + timeout
    while True:
        value = func()
        if value or time.monotonic() > deadline:
            return value
        time.sleep(interval)


class Session:
    """One test run: the game folder, the match server, the game, the checks. See the module comment."""

    def __init__(self, test, keep=False, gametype="sd", match=MATCH_ID):
        self.test = test                # zpam_test: the rules of _custom_rules.gsc
        self.gametype = gametype        # g_gametype
        self.match = match              # the match of tests/matches, its map is played; None = no match
        self.game_args = []             # more arguments of the game (e.g. "+set", "loc_textLanguage", "german")
        self.keep = keep
        self.out = os.path.join(RESULTS, test if gametype == "sd" else test + "_" + gametype)
        self.games = Log(os.path.join(MAIN, "games_mp.log"))
        self.console = Log(os.path.join(MAIN, "console_mp.log"))
        self.results = []
        self.game = None
        self.pipe = None
        self.server = None
        self.server_log = None
        self.crashed = False
        self.seq = 0
        self.started = time.monotonic()
        self.clients = []               # more game clients (Client), quit with the session
        self.restore_name = None        # the name of the profile, set again before the game quits (a test with "+set name")

    # ------------------------------------------------------------------------------------------------- start / stop

    def __enter__(self):
        shutil.rmtree(self.out, ignore_errors=True)
        os.makedirs(self.out)
        return self

    def start(self):
        build_game()
        for log in (self.games, self.console):
            if os.path.exists(log.path):
                os.remove(log.path)
        if self.match:
            self._start_match_server()
        with open(os.path.join(MAIN, "zpam_test.cfg"), "w", encoding="ascii") as f:
            f.write("\n".join([
                "// Written by tests/zpamtest.py",
                "set developer 1",
                "set logfile 2",
                "set g_log games_mp.log",
                "set g_logSync 1",
                "set com_introplayed 1",
                "set con_notifytime 0",           # no console lines over the screenshots
                "set sv_maxclients 16",
                "set sv_reconnectlimit 0",        # the bots have the same address
                "set g_gametype " + self.gametype,
                "set rcon_password " + RCON_PASSWORD,   # the human logs in to RCON by rcon_login()
                "set pam_mode comp_custom",       # the test rules of tests/gsc/.../_custom_rules.gsc
                "set zpam_test " + self.test,
                ] + (["match login " + HUMAN, 'match create "http://127.0.0.1:%d/match/%s"' % (MATCH_PORT, self.match)]
                     if self.match else ["map mp_toujane"]) + [
                ""]))
        args = [EXE, "+set", "fs_basepath", GAME, "+set", "fs_homepath", GAME, "+set", "r_fullscreen", "0", "+set", "in_mouse", "0",
                "+set", "net_port", str(NET_PORT)] + self.game_args + ["+exec", "zpam_test.cfg"]
        locked = lock_foreground(True)
        try:
            self.game = subprocess.Popen(args, cwd=BIN, startupinfo=startup_info())
            self.say("game pid %d%s" % (self.game.pid, "" if locked else " (the focus is not locked)"))
            self.pipe = game_pipe.GamePipe(self.game.pid, connect_timeout=60, reply_timeout=30)
            self.cmd("!ping")
            wait_until(lambda: game_windows(self.game.pid), 10, 0.2)
            hide_window(self.game.pid)
            if self.gametype != "strat":        # strat has no test rules, so no driver
                self.games.wait(r"TEST STATE readyup=1", 0, 90)
            if not wait_until(lambda: "cl_ingame=1" in " ".join(self.cmd("!state")), 90, 0.5):
                raise RuntimeError("the human is not in the game")
            hide_window(self.game.pid)          # the window of the map
        finally:
            lock_foreground(False)
        wait_until(lambda: self.open_menu("serverinfo_"), 5)     # zPAM opens the server info in the ready-up
        self.check(True, "zPAM started" + ("" if self.gametype == "strat" else " in the ready-up") + (" of the match" if self.match else ", no match"))

    def _start_match_server(self):
        # On Windows a second server binds the same port without an error, and the game would talk to the old one
        try:
            socket.create_connection(("127.0.0.1", MATCH_PORT), 0.5).close()
            raise RuntimeError("port %d is in use (a match server of an earlier test still runs?)" % MATCH_PORT)
        except OSError:
            pass
        self.server_log = open(os.path.join(self.out, "match_server.log"), "w")
        command = [sys.executable, "-I", MATCH_SERVER, "--port", str(MATCH_PORT), "--matches", MATCHES,
                   "--out", os.path.join(self.out, "match_uploads")]
        self.server = subprocess.Popen(command, stdout=self.server_log, stderr=subprocess.STDOUT,
                                       creationflags=subprocess.CREATE_NO_WINDOW)
        if not wait_until(self._match_server_listens, 10, 0.2):
            raise RuntimeError("the match server does not listen on port %d (in use?), see match_server.log" % MATCH_PORT)

    def _match_server_listens(self):
        if self.server.poll() is not None:
            raise RuntimeError("the match server stopped, see match_server.log")
        try:
            socket.create_connection(("127.0.0.1", MATCH_PORT), 0.5).close()
            return True
        except OSError:
            return False

    def __exit__(self, exc_type, exc, tb):
        if isinstance(exc, game_pipe.GameCrashed):
            self.crashed = True
            self.check(False, "the game crashed: %s" % exc)
        elif exc is not None and not isinstance(exc, KeyboardInterrupt):
            self.check(False, "%s: %s" % (exc_type.__name__, exc))
            if isinstance(exc, TimeoutError):
                self.inspect_hang()
            else:
                self.screenshot("zz_failure")

        for client in self.clients:
            client.quit()
        if not self.crashed:
            # The profile keeps its name (saved when the game quits)
            self.quit(['seta name "%s"' % self.restore_name] if self.restore_name is not None else [])
        if self.server:
            self.server.kill()
            self.server.wait()
        if self.server_log:
            self.server_log.close()
        self.check_script_errors()
        for log in (self.games, self.console):
            if os.path.exists(log.path):
                shutil.copy2(log.path, self.out)
        with open(os.path.join(self.out, "checks.txt"), "w", encoding="utf-8") as f:
            for ok, text in self.results:
                f.write(("PASS " if ok else "FAIL ") + text + "\n")
        return not isinstance(exc, KeyboardInterrupt)

    def quit(self, commands=()):
        """Quits the game (not with keep): the commands first, then quit; killed if it does not end in 20 s."""
        if not self.game or self.game.poll() is not None or self.keep:
            return
        try:
            self.pipe.reply_timeout = 2
            for command in list(commands) + ["quit"]:
                self.pipe.request(command)
        except Exception:
            pass    # quit gets no reply
        try:
            self.game.wait(20)
        except subprocess.TimeoutExpired:
            self.game.kill()

    def inspect_hang(self):
        """The game does not answer: the threads and backtraces of the process (tools/game_inspect.py of CoD2x)."""
        out = os.path.join(self.out, "hang.txt")
        subprocess.run([sys.executable, os.path.join(COD2X, "tools", "game_inspect.py"), "--pid", str(self.game.pid), "--out", out],
                       cwd=COD2X, stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT, timeout=120)
        self.say("the game does not answer, its threads: " + out)

    def check_script_errors(self):
        """Every script runtime error of the console is a failed check (developer 1 shows them as an error popup)."""
        errors = re.findall(r"\*+ script runtime error \*+\r?\n(.*?)\r?\n", self.console.since(0))
        for error in sorted(set(errors)):
            self.check(False, "script runtime error: " + error.strip())
        if not errors:
            self.check(True, "no script runtime error")

        # CoD2x prints a wrong field or value of the scoreboard and the context menu once (the console has no color codes)
        warnings = re.findall(r"^(?:\^3)?((?:scoreboard|scoreboardSetSort|context menu): .*?)\r?$", self.console.since(0), re.M)
        for warning in sorted(set(warnings)):
            self.check(False, "CoD2x: " + warning.strip())
        if not warnings:
            self.check(True, "no warning of the scoreboard and the context menu")

    def exit_code(self):
        """0 = all checks passed, 1 = a check failed (or none ran), 2 = the game crashed."""
        failed = [t for ok, t in self.results if not ok]
        self.say("%d checks, %d failed, %d s - results in %s" % (len(self.results), len(failed), time.monotonic() - self.started, self.out))
        for text in failed:
            print("  FAIL " + text)
        if self.crashed:
            print("The game crashed and shows the crash dialog (pid %d)" % self.game.pid)
            return 2
        return 1 if failed or not self.results else 0

    # ------------------------------------------------------------------------------------------------- basics

    def say(self, text):
        print("[%5.1f] %s" % (time.monotonic() - self.started, text), flush=True)

    def check(self, ok, text):
        self.results.append((bool(ok), text))
        self.say(("PASS " if ok else "FAIL ") + text)
        return ok

    def cmd(self, line, reply_timeout=None):
        """A request of the control pipe (console command or !request), its output lines."""
        saved = self.pipe.reply_timeout
        if reply_timeout:
            self.pipe.reply_timeout = reply_timeout
        try:
            ok, output, error = self.pipe.request(line)
        finally:
            self.pipe.reply_timeout = saved
        if not ok:
            raise RuntimeError("%r failed: %s" % (line, error))
        return output

    def dvar(self, name):
        for line in self.cmd("!dvar " + name):
            if line.startswith("value="):
                return line[len("value="):]
        return None

    def gsc(self, command, timeout=30):
        """A command of the test driver (_zpam_test.gsc), its results {key: value}; RuntimeError on an error result."""
        self.seq += 1
        mark = self.games.mark()
        self.cmd('set zpam_test_cmd "%d %s"' % (self.seq, command))
        self.games.wait(r"TEST DONE %d\s*$" % self.seq, mark, timeout)
        results = {}
        for m in re.finditer(r"TEST RESULT %d ([^=\r\n]+)=(.*?)\r?$" % self.seq, self.games.since(mark), re.MULTILINE):
            results[m.group(1)] = m.group(2)
        if "error" in results:
            raise RuntimeError("driver command %r: %s" % (command, results["error"]))
        return results

    def state(self):
        """The state of the driver: {readyup, timeout, bash, strat, live, ended, halftime, overtime, round, played,
        score, team1, state} as strings."""
        value = self.dvar("zpam_test_state") or ""
        return dict(part.split("=", 1) for part in value.split() if "=" in part)

    def wait_state(self, predicate, timeout, what):
        """Waits until predicate(state) is true; RuntimeError on timeout."""
        last = {}

        def test():
            nonlocal last
            last = self.state()
            return last and predicate(last)
        if not wait_until(test, timeout, 0.1):
            raise RuntimeError("timeout (%d s) waiting for %s, state: %s" % (timeout, what, last))
        self.say("state: %s" % what)
        return last

    def players(self):
        """{login: {team, state, ready, hp, client, allowed, matchteam}} of the driver command "players"."""
        players = {}
        for login, value in self.gsc("players").items():
            if login == "count":
                continue
            team, state, ready, hp, client, allowed, matchteam = value.split(",")
            players[login] = {"team": team, "state": state, "ready": ready == "ready1", "hp": int(hp[2:]),
                              "client": int(client[6:]), "allowed": allowed == "allowed1", "matchteam": matchteam}
        return players

    def screenshot(self, name):
        """debug_screenshot of the next frame into results/<test>/<name>.png (.bmp without Pillow)."""
        if not self.pipe or not self.game or self.game.poll() is not None:
            return
        bmp = "zpam_test_%s.bmp" % name
        try:
            mark = self.console.mark()
            self.cmd("debug_screenshot " + bmp)
            self.console.wait(r"debug_screenshot: (wrote|failed)", mark, 15)
        except Exception as e:
            self.say("screenshot %s failed: %s" % (name, e))
            return
        path = os.path.join(BIN, bmp)
        if not os.path.exists(path):
            return
        try:
            from PIL import Image
            Image.open(path).save(os.path.join(self.out, name + ".png"))
            os.remove(path)
        except ImportError:
            shutil.move(path, os.path.join(self.out, name + ".bmp"))

    # ------------------------------------------------------------------------------------------------- scoreboard

    def scoreboard(self, drawn=False):
        """The last table of the scoreboard the human got (console command "scoreboard" of a debug CoD2x), drawn=True:
        the one drawn last, it can be the scoreboard of a finished map (scoreboard_tabs):
        ({active, columns, rounds, allies, score}, [{client, team, relation, color, backgrounds, background, values, name}]).
        columns: all of them, also the name and the hidden ones. allies: the number of the match team that plays allies
        now (1 = the one that started as allies). score: (allies, axis). team: the team of CoD2x ("allies", "axis",
        "spectator", "none", zPAM: "best", "missing", "connecting", "nomod", "noteam", "streamer"), client -1 = a row of the script (a player that left,
        with the red background; a player of the match that is not connected). relation: t mate, e enemy, s himself, - none.
        color: the player color the human got (setPlayerColor), "rrggbb" or "-" = none.
        backgrounds: {background: "rrggbb/alpha"} the human got (scoreboardAddBackground), background: True = any of them.
        values: {column: text}, the icons are the names of the materials without the color code, an icon with its own
        color and size "name@r,g,b*size"; "-" = hidden from the human."""
        head, rows = None, []
        self.scoreboard_drawn = []      # client numbers of the rows of the last draw (TAB or menu), from the top
        self.scoreboard_headings = []   # the teams of the headings, from the top
        self.scoreboard_footers = {}    # sections under the table: {name: (where: letters t TAB, m menu, i end of the map, text translated)}
        self.scoreboard_heights = {}    # the heights of the last draw: {"headings", "team", "row", "footer": units}
        scores = {}
        footer = None
        for line in self.cmd("scoreboard drawn" if drawn else "scoreboard"):
            m = SB_FOOTER.match(line)
            if m:
                footer = m.group(1)
                self.scoreboard_footers[footer] = (m.group(2), m.group(3).strip())
                continue
            if line.startswith("heights "):        # the layout of the last draw after the footers
                words = line.split()
                self.scoreboard_heights = {words[i]: float(words[i + 1]) for i in range(1, len(words) - 1, 2)}
            if footer and re.match(r"^(heights|column|drawn|snapshots|button) ", line):
                footer = None
            if footer and not re.match(r"^(footer|objective) ", line):    # the next lines of a section
                where, text = self.scoreboard_footers[footer]
                self.scoreboard_footers[footer] = (where, (text + "\n" + line.strip()).strip())
                continue
            m = SB_DRAWN.match(line)
            if m and (not self.scoreboard_drawn or self.scoreboard_drawn[-1] != int(m.group(1))):
                self.scoreboard_drawn.append(int(m.group(1)))
            m = SB_HEADING.match(line)
            if m:
                self.scoreboard_headings.append(m.group(1))
                scores[m.group(1)] = int(m.group(2)) if m.group(2) != "-" else None
            m = SB_HEAD.match(line)
            if m:
                head = {"active": int(m.group(1)), "columns": int(m.group(2)), "rounds": int(m.group(3)),
                        "allies": 1 if m.group(4) == "allies" else 2}
            m = SB_ROW.match(line)
            if m:
                values = dict(part.split("=", 1) for part in m.group(6).split("|")[1:])
                backgrounds = {k: v for k, v in (part.split("=", 1) for part in m.group(5).split("|")[1:]) if v}
                rows.append({"client": int(m.group(1)), "team": m.group(2), "relation": m.group(3), "color": m.group(4),
                             "backgrounds": backgrounds, "background": bool(backgrounds), "values": values,
                             "name": values.get("name", "").strip()})
        if head:
            head["score"] = (scores.get("allies"), scores.get("axis"))
        return head, rows

    def scoreboard_tabs(self):
        """The buttons of the maps under the scoreboard drawn last (the scoreboards of the finished maps of a match):
        (saved, shown, [{snapshot, selected, x, y, text}]); saved = their number, shown = the snapshot drawn (0 = the
        current scoreboard), x y in the units of a menu."""
        saved, shown, tabs = 0, 0, []
        for line in self.cmd("scoreboard tabs"):
            m = SB_SNAPSHOTS.match(line)
            if m:
                saved, shown = int(m.group(1)), int(m.group(2))
            m = SB_TAB.match(line)
            if m:
                tabs.append({"snapshot": int(m.group(1)), "selected": m.group(2) == "1", "x": float(m.group(3)),
                             "y": float(m.group(4)), "text": m.group(5).strip()})
        return saved, shown, tabs

    def scoreboard_footer(self, name):
        """The translated text of the section of the footer of the last table ("" = none)."""
        return self.scoreboard_footers.get(name, ("", ""))[1]

    def scoreboard_rows(self, until=None, timeout=3):
        """{client number: row} of the last table; the players that left have the key "left <name>". The server sends
        the table once per second: until(rows) waits for the table it expects (else the last one after the timeout),
        without until the next table is waited for."""
        def rows():
            found = {}
            for r in self.scoreboard()[1]:
                found[r["client"] if r["client"] >= 0 else "left " + r["name"]] = r
            return found
        if until is None:
            time.sleep(1.2)
            return rows()
        last = {}

        def test():
            nonlocal last
            last = rows()
            return until(last)
        wait_until(test, timeout, 0.1)
        return last

    def contextmenu(self):
        """(menu, clicked client, {item path: {state, x, y, text, icon}}) of the open context menu of the scoreboard; the
        items of a submenu only when it is open. ("-", -1, {}) = closed. state: e enabled, d disabled, i info."""
        menu, target, items = "-", -1, {}
        for line in self.cmd("contextmenu"):
            m = CM_MENU.match(line)
            if m:
                menu, target = m.group(1), int(m.group(2))
            m = CM_ITEM.match(line)
            if m:
                items[m.group(1)] = {"state": m.group(2), "x": float(m.group(3)), "y": float(m.group(4)),
                                     "icon": m.group(7), "text": m.group(8)}
        return menu, target, items

    def scoreboard_open_context(self, login):
        """In the ESC menu the human clicks the player in the scoreboard: the items of his context menu."""
        client = self.players()[login]["client"]
        self.close_menus()
        self.cmd("key ESCAPE")
        wait_until(lambda: self.open_menu("ingame_scoreboard"), 3)
        menu = None
        for _ in range(3):      # a click in the frame the menu opens is lost
            self.scoreboard_click(client)
            wait_until(lambda: self.contextmenu()[1] == client, 1)
            menu = self.contextmenu()
            if menu[1] == client:
                break
            if menu[1] >= 0:    # another one: closed by a click beside the menus
                self.cmd("click %g %g" % (self.click_x(632), 470))
                time.sleep(0.2)
        if menu[1] != client:
            raise RuntimeError("the context menu of %s (client %d) did not open: %s" % (login, client, menu[:2]))
        return menu[2]

    def contextmenu_click(self, path):
        """Clicks an item of the open context menu, an item of a submenu ("rcon/kick") after its submenu."""
        if "/" in path:
            self.contextmenu_click(path.split("/")[0])
            time.sleep(0.2)
        items = self.contextmenu()[2]
        if path not in items:
            raise RuntimeError("the context menu does not have %s: %s" % (path, list(items)))
        self.cmd("click %g %g" % (self.click_x(items[path]["x"]), items[path]["y"]))     # x in the units of a menu
        time.sleep(0.2)

    def scoreboard_menu_action(self, login, path, until=None):
        """The human clicks the player in the scoreboard of the ESC menu and the item of his context menu ("sniper",
        "rcon/kick", ...); the row of the player after it, when until(row) is true (the table the server sends after
        the click)."""
        client = self.players()[login]["client"]
        self.scoreboard_open_context(login)
        self.contextmenu_click(path)
        rows = self.scoreboard_rows(lambda rows: until is None or until(rows.get(client, {})))
        return rows.get(client, {})

    def scoreboard_shot(self, name, until=None):
        """Screenshot with the scoreboard shown by TAB (+scores), with the table until(rows) waits for (see
        scoreboard_rows)."""
        self.close_menus()
        self.scoreboard_rows(until)
        self.cmd("+scores")
        time.sleep(0.2)
        self.screenshot(name)
        self.cmd("-scores")

    def scoreboard_columns(self, where):
        """The names of the columns drawn in the scoreboard, from the left: where "tab" = shown by TAB, "menu" = in the ESC
        menu, "last" = the last draw as it is (the end of the map). The columns differ (showTab, showMenu, ...)."""
        if where != "last":
            self.close_menus()
            if where == "tab":
                self.cmd("+scores")
            else:
                self.cmd("key ESCAPE")
                wait_until(lambda: self.open_menu("ingame_scoreboard"), 3)
            time.sleep(0.5)
        names = [line.split()[1] for line in self.cmd("scoreboard") if line.startswith("column ")]
        if where == "tab":
            self.cmd("-scores")
        elif where == "menu":
            self.close_menus()
        return names

    def rcon_login(self):
        """The human logs in to RCON (CoD2x: rcon login <password>), zPAM finds it out when he opens the ESC menu: it sends
        an RCON command with his id (_menu_rcon.gsc)."""
        self.cmd("rcon login " + RCON_PASSWORD)
        time.sleep(0.3)
        self.close_menus()
        self.cmd("key ESCAPE")
        ok = wait_until(lambda: self.dvar("ui_rcon_logged_in") == "1", 5)
        self.check(ok, "the human logged in to RCON (ui_rcon_logged_in %s)" % self.dvar("ui_rcon_logged_in"))
        self.close_menus()

    # The scoreboard in the ESC menu (ingame.menu): the menu ingame_scoreboard at 220 84, the item at 9 8
    SB_MENU_X, SB_MENU_Y = 220 + 9, 84 + 8

    def scoreboard_click(self, client):
        """In the open menu with the scoreboard of zPAM a click on the row of the player <client>. The place of the row
        is counted from the heights of the last draw (CoD2x: the headings of the columns, the team, the row), the order of
        the teams from the headings of the last draw."""
        wait_until(lambda: self.scoreboard() and self.scoreboard_drawn, 2)     # the menu has drawn the table
        head, rows = self.scoreboard()
        heights = self.scoreboard_heights

        y = self.SB_MENU_Y + heights["headings"]
        for team in self.scoreboard_headings:
            y += heights["team"]                                        # the heading of the team
            for r in rows:
                if r["team"] != team:
                    continue
                if r["client"] == client:
                    self.cmd("click %g %g" % (self.click_x(self.SB_MENU_X + 100), y + heights["row"] / 2))
                    time.sleep(0.2)                                     # the context menu opens
                    return
                y += heights["row"]
        raise RuntimeError("player %d is not in the scoreboard menu (%s)" % (client, self.scoreboard_drawn))

    def click_x(self, x):
        """x of a menu (640x480 units of a 4:3 screen, centered) for the command "click", whose units are the whole
        screen stretched to 640x480."""
        m = re.match(r"(\d+)x(\d+)", self.dvar("r_mode") or "")
        width, height = (int(m.group(1)), int(m.group(2))) if m else (640, 480)
        scale = height / 480.0
        return (width / 2.0 - 320 * scale + x * scale) * 640.0 / width

    # ------------------------------------------------------------------------------------------------- match steps

    def add_players(self):
        """9 bots with their logins, the human joins team 1 (allies); waits until 5 vs 5 play."""
        result = self.gsc("bots " + " ".join(BOTS), 60)
        self.check(result.get("added") == str(len(BOTS)), "%s bots added" % result.get("added"))
        self.human_join("allies")

        def sides():
            players = self.players()
            allies = [p for p in players.values() if p["team"] == "allies" and p["state"] == "playing"]
            axis = [p for p in players.values() if p["team"] == "axis" and p["state"] == "playing"]
            return players if len(allies) == 5 and len(axis) == 5 else None
        players = wait_until(sides, 30, 0.2) or self.players()
        self.check(sum(1 for p in players.values() if p["team"] == "allies") == 5 and
                   sum(1 for p in players.values() if p["team"] == "axis") == 5,
                   "5 vs 5 in the game: %s" % ", ".join("%s=%s" % (k, v["team"]) for k, v in sorted(players.items())))
        self.check(all(p["allowed"] for p in players.values()), "every player is allowed in the match (match login)")
        self.check(all((p["matchteam"] == "team1") == (p["team"] == "allies") for p in players.values()),
                   "team 1 plays allies, team 2 axis")
        return players

    def menus(self):
        """The open menus of the human, from the top: [(name, [(x, y, item name, text)])], and if they take the keys."""
        lines = self.cmd("menus")
        menus = []
        for line in lines:
            if line.startswith("menu ") and len(line.split()) > 1:
                menus.append((line.split()[1], []))
            elif menus:
                m = MENU_ITEM.match(line)
                if m:
                    menus[-1][1].append((float(m.group(1)), float(m.group(2)), m.group(3), m.group(4)))
        return menus, any("menu input yes" in line for line in lines)

    def open_menu(self, *prefixes):
        """The name of the first open menu (from the top) that starts with one of the prefixes, else None."""
        for name, _ in self.menus()[0]:
            if name.startswith(prefixes):
                return name
        return None

    def click(self, items, timeout=5):
        """The human clicks the item (its name or text, see the command "menus"; one of a tuple) as soon as an open
        menu shows it; RuntimeError on timeout."""
        items = (items,) if isinstance(items, str) else items
        error = None

        def attempt():
            nonlocal error
            for item in items:
                try:
                    self.cmd("click " + item)
                    return True
                except RuntimeError as e:
                    error = e
            return False
        if not wait_until(attempt, timeout, 0.1):
            raise RuntimeError("the human cannot click %s: %s, open menus: %s" % ("/".join(items), error,
                               ", ".join("%s (%s)" % (name, " ".join(i[3] or i[2] for i in items)) for name, items in self.menus()[0])))

    def close_menus(self):
        """Closes the menus that take the keys of the human (zPAM opens the server info in the ready-up): ESC, as a
        player does (the console command closemenu leaves the keys with the menus)."""
        for i in range(8):
            menus, keys = self.menus()
            if not keys:
                return True
            if i < 5 or not menus:
                self.cmd("key ESCAPE")
            else:
                self.cmd("closemenu " + menus[-1][0])
            wait_until(lambda: self.menus() != (menus, keys), 1)
        self.say("menus still take the keys: %s" % " | ".join(l for l in self.cmd("menus") if l.startswith(("menu", "cursor"))))
        return False

    def team_menu(self, weapon=False):
        """The human opens the team menu with clicks: ESC (a spectator gets the team menu, a player the ESC menu, where
        he clicks change team). If zPAM asks for a weapon first (ESC opens the weapon menu), he picks the rifle and
        goes on, or with weapon=True stops there. The name of the open menu (team_* / weapon_*)."""
        for _ in range(4):
            # The answer of zPAM to a weapon or team click closes the menus a moment later (closeMenu): a menu opened
            # by ESC before it closes again, then the human starts over
            self.close_menus()
            self.cmd("key ESCAPE")
            menu = wait_until(lambda: self.open_menu("team_", "weapon_", "ingame_keys"), 1)
            time.sleep(0.3)
            if not menu or self.open_menu(menu) != menu:
                continue
            try:
                if menu.startswith("weapon_") and not weapon:
                    self.click(BOLT_ACTION, 1)
                    time.sleep(0.5)                     # zPAM closes the menus after the weapon
                    continue
                if menu == "ingame_keys":
                    self.click("ZPAM_INGAME_2_CHANGE_TEAM", 1)
                    menu = wait_until(lambda: self.open_menu("team_"), 2)
                if menu:
                    return menu
            except RuntimeError:
                pass
        raise RuntimeError("ESC opens no team menu: %s" % [name for name, _ in self.menus()[0]])

    def human_join(self, side):
        """The human joins the side (allies / axis) with a bolt-action rifle, by clicks in the team and weapon menus."""
        if self.team_menu(weapon=True).startswith("team_"):
            self.click(TEAM_BUTTON[side])
        self.click(BOLT_ACTION)
        self.close_menus()

    def human_streamer(self):
        """The human becomes a streamer: the button streamer of the team menu."""
        self.team_menu()
        self.click("ZPAM_TEAMMENU_5_STREAMER")

    def human_timeout(self):
        """The human calls a timeout: ESC, the button 4 of the ESC menu. Its text is a dvar (no name, no text for the
        command "menus"), the click goes between the buttons 3 and 5. He clicks when zPAM enables it (ui_allow_timeout 1,
        5 = cancel)."""
        if not wait_until(lambda: self.dvar("ui_allow_timeout") in ("1", "5"), 3):
            raise RuntimeError("the timeout button is disabled (ui_allow_timeout %s)" % self.dvar("ui_allow_timeout"))
        self.close_menus()
        self.cmd("key ESCAPE")
        wait_until(lambda: self.open_menu("ingame_keys"), 3)
        items = {text: (x, y) for name, items in self.menus()[0] if name == "ingame" for x, y, _, text in items}
        above, below = items["ZPAM_INGAME_3_CALL_VOTE"], items["ZPAM_INGAME_5_LEAVE_GAME"]
        self.cmd("click %g %g" % (above[0], (above[1] + below[1]) / 2))

    def human_bash(self):
        """The human calls bash: the quick message menu (V) and its key 7, as a player does (the menu has no mouse)."""
        self.close_menus()
        self.cmd("key v")
        if not wait_until(lambda: self.open_menu("quickmessage_default"), 3):
            raise RuntimeError("V opened no quick message menu")
        for _ in range(3):      # the key 7 closes the menu; a key in the frame the menu opens is lost (press again)
            time.sleep(0.2)
            self.cmd("key 7")
            if wait_until(lambda: not self.open_menu("quickmessage_default"), 1):
                return
        raise RuntimeError("the key 7 of the quick message menu did nothing")

    def human(self):
        """The human of the command "players": his login of the match, without a match the client 0 (the listen server)."""
        players = self.players()
        return players.get(HUMAN) or next((p for p in players.values() if p["client"] == 0), {})

    def human_spawn(self):
        """The human plays: after a side switch zPAM asks for a weapon (menu), he clicks it, else he joins his side."""
        human = self.human()
        if self.open_menu("weapon_"):       # also when he plays: the weapon of the new side
            self.click(BOLT_ACTION)
        elif human.get("state") != "playing":
            if wait_until(lambda: self.open_menu("weapon_"), 2):
                self.click(BOLT_ACTION)
            else:
                self.human_join(human["team"] if human.get("team") in ("allies", "axis") else self.team1_side())
        ok = wait_until(lambda: self.human().get("state") == "playing", 10, 0.2)
        self.close_menus()
        return self.check(ok, "the human plays (%s)" % self.human().get("team"))

    def human_ready(self):
        """The human readies up with the use key, as a player does (again if the ready-up did not take it yet)."""
        self.human_spawn()
        ok = False
        for _ in range(3):
            self.cmd("press +activate 300")
            ok = wait_until(lambda: self.human().get("ready"), 1.5, 0.1)
            if ok:
                break
        return self.check(ok, "the human is ready (use key)")

    def ready_all(self, what):
        """The human (key) and the bots ready up; waits for the end of the ready-up."""
        self.wait_state(lambda st: st["readyup"] == "1", 60, "ready-up (%s)" % what)
        self.human_ready()
        st = self.state()
        self.check(st["readyup"] == "1", "the ready-up waits for the bots (%s)" % what)
        for _ in range(6):      # again: a bot that joins a side later is not ready
            self.gsc("ready bots")
            if wait_until(lambda: self.state()["readyup"] == "0", 10, 0.2):
                break
        st = self.wait_state(lambda st: st["readyup"] == "0", 10, "end of the ready-up (%s)" % what)
        self.check(True, "ready-up over (%s)" % what)
        return st

    def team1_side(self, st=None):
        st = st or self.state()
        return st.get("team1", "allies") or "allies"

    def win_round(self, winner, what, killed=5):
        """Team "team1" / "team2" wins the round: the other side is killed when the round is live."""
        st = self.wait_state(lambda st: st["readyup"] == "0" and st["timeout"] == "0" and st["ended"] == "0" and st["state"] == "playing",
                             90, "round start (%s)" % what)
        side1 = self.team1_side(st)
        side2 = "axis" if side1 == "allies" else "allies"
        loser = side2 if winner == "team1" else side1
        played = int(st["played"])
        result = self.gsc("wipe " + loser, 60)
        st = self.wait_state(lambda st: st["ended"] == "1" or int(st["played"]) > played or st["readyup"] == "1", 30,
                             "end of the round (%s)" % what)
        self.check(int(result.get("killed", 0)) == killed, "%s: %s players of %s (%s) killed" % (what, result.get("killed"), loser,
                                                                                         "team2" if winner == "team1" else "team1"))
        return st

    def score(self, st=None):
        """(team1, team2) score from the state."""
        st = st or self.state()
        allies, axis = (int(x) for x in st["score"].split(":"))
        return (allies, axis) if self.team1_side(st) == "allies" else (axis, allies)

    def wait_match_finished(self, timeout=90):
        """The end of the map: the match is finished (CoD2x kicks everyone) and the result is uploaded."""
        self.console.wait(r"Match finished successfully\.", 0, timeout)
        self.check(True, "the match finished (CoD2x: Match finished successfully)")
        uploads = os.path.join(self.out, "match_uploads")
        data = wait_until(lambda: self._last_upload(uploads), 10, 0.5)
        return data

    def check_result(self, data, team1, team2):
        """The last upload of the match: finished, the score, the kills of the players add up to the won rounds."""
        if not self.check(data is not None, "the match data was uploaded"):
            return
        self.check(data.get("state") == "finished", "uploaded state: %s" % data.get("state"))
        self.check((data.get("team1_score"), data.get("team2_score")) == (str(team1), str(team2)),
                   "uploaded score team1:team2 = %s:%s (expected %d:%d)" % (data.get("team1_score"), data.get("team2_score"), team1, team2))
        winner = "team1" if team1 > team2 else "team2"
        self.check(data.get(winner + "_winnedMaps") == "1", "uploaded: %s won the map" % winner)
        players = data.get("players", [])
        logins = sorted(p.get("uuid") for p in players if p.get("uuid"))     # a streamer without a match login has none
        self.check(logins == sorted([HUMAN] + BOTS), "uploaded players: %s" % ", ".join(str(l) for l in logins))

    def _last_upload(self, uploads):
        for root, _, names in os.walk(uploads):
            if "last_data.json" in names:
                with open(os.path.join(root, "last_data.json"), encoding="utf-8") as f:
                    return json.load(f)
        return None


def profile_name():
    """The player name of the profile of the test client (tests/game), None if not found."""
    players = os.path.join(MAIN, "players")
    for profile in sorted(os.listdir(players)) if os.path.isdir(players) else []:
        path = os.path.join(players, profile, "config_mp.cfg")
        if os.path.isfile(path):
            with open(path, encoding="utf-8", errors="replace") as f:
                m = re.search(r'^seta name "(.*)"\s*$', f.read(), re.M)
            if m:
                return m.group(1)
    return None


class Client(Session):
    """One more game client of the session: another CoD2MP_s.exe (its own window, profile tests/game_<name> and
    control pipe) that connects to the listen server of the test, without a match login. The menu methods of
    Session work for it (the clicks of the human are its clicks); its checks are the checks of the session.

        streamer = zpamtest.Client(s, "streamer", "Streamer")
        streamer.start()
        streamer.human_streamer()
    """

    PORT = NET_PORT + 1

    def __init__(self, session, folder, name, args=()):
        self.session = session
        self.name = name
        self.args = list(args)
        self.home = os.path.join(TESTS, "game_" + folder)
        self.test = session.test
        self.gametype = session.gametype
        self.out = session.out
        self.results = session.results
        self.started = session.started
        self.keep = session.keep
        self.game = None
        self.pipe = None
        self.crashed = False
        session.clients.append(self)

    def start(self):
        """Starts the game, it connects to the listen server; waits until it is in the game."""
        players = os.path.join(self.home, "main", "players")
        if not os.path.exists(players):         # the settings of the test client (fonts, resolution), its own name
            shutil.copytree(os.path.join(MAIN, "players"), players)
        args = [EXE, "+set", "fs_basepath", GAME, "+set", "fs_homepath", self.home, "+set", "r_fullscreen", "0", "+set", "in_mouse", "0",
                "+set", "net_port", str(self.PORT), "+set", "logfile", "0", "+set", "com_introplayed", "1",
                "+set", "con_notifytime", "0", "+set", "name", self.name] + self.args + ["+connect", "127.0.0.1:%d" % NET_PORT]
        lock_foreground(True)
        try:
            self.game = subprocess.Popen(args, cwd=BIN, startupinfo=startup_info())
            self.say("client %s: game pid %d" % (self.name, self.game.pid))
            self.pipe = game_pipe.GamePipe(self.game.pid, connect_timeout=60, reply_timeout=30)
            self.cmd("!ping")
            wait_until(lambda: game_windows(self.game.pid), 10, 0.2)
            hide_window(self.game.pid)
            if not wait_until(lambda: "cl_ingame=1" in " ".join(self.cmd("!state")), 90, 0.5):
                raise RuntimeError("the client %s is not in the game" % self.name)
            hide_window(self.game.pid)
        finally:
            lock_foreground(False)
        wait_until(lambda: self.open_menu("serverinfo_"), 5)
        self.check(True, "client %s connected" % self.name)

    def screenshot(self, name):
        """debug_screenshot of the next frame into results/<test>/<name>.png (no console log: waits for the file)."""
        bmp = "zpam_test_%s.bmp" % name
        path = os.path.join(BIN, bmp)
        if os.path.exists(path):
            os.remove(path)
        self.cmd("debug_screenshot " + bmp)

        def written():      # the file has its final size (the game writes it in parts)
            try:
                size = os.path.getsize(path)
                time.sleep(0.3)
                return size > 0 and os.path.getsize(path) == size
            except OSError:
                return False
        ok = wait_until(written, 15, 0.1)
        if not ok:
            self.say("screenshot %s of %s failed" % (name, self.name))
            return
        from PIL import Image
        Image.open(path).save(os.path.join(self.out, name + ".png"))
        os.remove(path)

