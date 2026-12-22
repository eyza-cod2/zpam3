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

MATCH_PORT = 28998          # not the 28999 of the CoD2x tests
NET_PORT = 28973
MATCH_ID = "zpam-5v5"
HUMAN = "tc-a1"
BOTS = ["tc-a2", "tc-a3", "tc-a4", "tc-a5", "tc-b1", "tc-b2", "tc-b3", "tc-b4", "tc-b5"]
GAME_IWDS = re.compile(r"^(iw_|localized_|zpam_maps_v7)", re.IGNORECASE)


def zpam_iwd_name():
    """zpamNNN.iwd by the version in default_mp.cfg (sets _zpam "4.13" -> zpam413.iwd), as zPAM's install check wants."""
    with open(os.path.join(SOURCE, "default_mp.cfg"), encoding="utf-8", errors="replace") as f:
        m = re.search(r'sets\s+_zpam\s+"([^"]+)"', f.read())
    if not m:
        raise RuntimeError("no _zpam version in source/default_mp.cfg")
    return "zpam" + re.sub(r"[^0-9]", "", m.group(1)) + ".iwd"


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


def wait_until(func, timeout, interval=0.25):
    deadline = time.monotonic() + timeout
    while True:
        value = func()
        if value or time.monotonic() > deadline:
            return value
        time.sleep(interval)


class Session:
    """One test run: the game folder, the match server, the game, the checks. See the module comment."""

    def __init__(self, test, keep=False):
        self.test = test                # zpam_test: the rules of _custom_rules.gsc
        self.keep = keep
        self.out = os.path.join(RESULTS, test)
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
                "set g_gametype sd",
                "set pam_mode comp_custom",       # the test rules of tests/gsc/.../_custom_rules.gsc
                "set zpam_test " + self.test,
                "match login " + HUMAN,
                'match create "http://127.0.0.1:%d/match/%s"' % (MATCH_PORT, MATCH_ID),
                ""]))
        args = [EXE, "+set", "fs_basepath", GAME, "+set", "fs_homepath", GAME, "+set", "r_fullscreen", "0",
                "+set", "net_port", str(NET_PORT), "+exec", "zpam_test.cfg"]
        self.game = subprocess.Popen(args, cwd=BIN)
        self.say("game pid %d" % self.game.pid)
        self.pipe = game_pipe.GamePipe(self.game.pid, connect_timeout=60, reply_timeout=30)
        self.cmd("!ping")
        self.games.wait(r"TEST STATE readyup=1", 0, 90)
        if not wait_until(lambda: "cl_ingame=1" in " ".join(self.cmd("!state")), 60, 0.5):
            raise RuntimeError("the human is not in the game")
        time.sleep(2)
        self.check(True, "zPAM started in the ready-up of the match")

    def _start_match_server(self):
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

        if self.game and self.game.poll() is None and not self.keep and not self.crashed:
            try:
                self.pipe.reply_timeout = 2
                self.pipe.request("quit")
            except Exception:
                pass    # quit gets no reply
            try:
                self.game.wait(20)
            except subprocess.TimeoutExpired:
                self.game.kill()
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
        if not wait_until(test, timeout, 0.2):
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

    # ------------------------------------------------------------------------------------------------- match steps

    def add_players(self):
        """9 bots with their logins, the human joins team 1 (allies); waits until 5 vs 5 play."""
        result = self.gsc("bots " + " ".join(BOTS), 60)
        self.check(result.get("added") == str(len(BOTS)), "%s bots added" % result.get("added"))
        self.gsc("join human")
        self.close_menus()

        def sides():
            players = self.players()
            allies = [p for p in players.values() if p["team"] == "allies" and p["state"] == "playing"]
            axis = [p for p in players.values() if p["team"] == "axis" and p["state"] == "playing"]
            return players if len(allies) == 5 and len(axis) == 5 else None
        players = wait_until(sides, 30, 1) or self.players()
        self.check(sum(1 for p in players.values() if p["team"] == "allies") == 5 and
                   sum(1 for p in players.values() if p["team"] == "axis") == 5,
                   "5 vs 5 in the game: %s" % ", ".join("%s=%s" % (k, v["team"]) for k, v in sorted(players.items())))
        self.check(all(p["allowed"] for p in players.values()), "every player is allowed in the match (match login)")
        self.check(all((p["matchteam"] == "team1") == (p["team"] == "allies") for p in players.values()),
                   "team 1 plays allies, team 2 axis")
        return players

    def close_menus(self):
        """Closes the menus that take the keys of the human (zPAM opens the server info in the ready-up): ESC, as a
        player does (the console command closemenu leaves the keys with the menus)."""
        for i in range(8):
            lines = self.cmd("menus")
            if not any("menu input yes" in line for line in lines):
                return True
            names = [line.split()[1] for line in lines if line.startswith("menu ") and len(line.split()) > 1]
            if i < 5 or not names:
                self.cmd("key ESCAPE")
            else:
                self.cmd("closemenu " + names[-1])
            time.sleep(0.4)
        self.say("menus still take the keys: %s" % " | ".join(l for l in self.cmd("menus") if l.startswith(("menu", "cursor"))))
        return False

    def human_spawn(self):
        """The human plays: after a side switch zPAM asks for a weapon (menu), the driver answers it."""
        if self.players().get(HUMAN, {}).get("state") != "playing":
            self.gsc("join human")
        ok = wait_until(lambda: self.players().get(HUMAN, {}).get("state") == "playing", 10, 0.5)
        self.close_menus()
        return self.check(ok, "the human plays (%s)" % self.players().get(HUMAN, {}).get("team"))

    def human_ready(self):
        """The human readies up with the use key, as a player does."""
        self.human_spawn()
        self.cmd("press +activate 300")
        ok = wait_until(lambda: self.players().get(HUMAN, {}).get("ready"), 5, 0.5)
        return self.check(ok, "the human is ready (use key)")

    def ready_all(self, what):
        """The human (key) and the bots ready up; waits for the end of the ready-up."""
        self.wait_state(lambda st: st["readyup"] == "1", 60, "ready-up (%s)" % what)
        time.sleep(1)
        self.human_ready()
        time.sleep(1.5)
        st = self.state()
        self.check(st["readyup"] == "1", "the ready-up waits for the bots (%s)" % what)
        self.gsc("ready bots")
        st = self.wait_state(lambda st: st["readyup"] == "0", 60, "end of the ready-up (%s)" % what)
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
        logins = sorted(p.get("uuid") for p in players)
        self.check(logins == sorted([HUMAN] + BOTS), "uploaded players: %s" % ", ".join(str(l) for l in logins))

    def _last_upload(self, uploads):
        for root, _, names in os.walk(uploads):
            if "last_data.json" in names:
                with open(os.path.join(root, "last_data.json"), encoding="utf-8") as f:
                    return json.load(f)
        return None
