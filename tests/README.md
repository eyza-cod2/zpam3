# zPAM match tests

Automated tests that play a whole match in the real game: the current `source` folder runs in a CoD2x listen
server with the test client and 9 bots, in a match of a local match server. They catch what a compile check
cannot: script runtime errors, a stuck ready-up, a wrong side switch, a wrong score or a broken upload.

| Test | What it plays | Time |
|---|---|---|
| `test_match_fast.py` | the match info in the scoreboard (the group of the missing players, the sections under the table), join 5 vs 5, ready-up, 1 round per side, halftime, the scoreboard in the streamer menu (the group of the streamers, all values), end of the match, upload | ~50 s |
| `test_match_long.py` | ready-up actions (respawn, kills, killing off, grenade damage, a real grenade throw and a real head shot of the test client), bash, a timeout in the strat time, a disconnect and reconnect, 3 rounds per side, halftime, overtime at 3:3, a timeout in a live overtime round, overtime halftime, exit frags (kills as the last alive in a lost round), the finish at 6:3, upload; the scoreboard of CoD2x (hidden enemy columns, marks set and removed by clicks in the ESC menu, a mark kept over rounds and the halftime, the context menu with the match info and the RCON items, the red row of a player that left (after a round restart, after the halftime on the new side, removed when he is back), the progress in the overtime, everything visible at the end of the map) with screenshots `sb_*` | ~4 min |
| `test_scoreboard.py` | the scoreboard of DM, TDM, CTF, HQ, HTF, RE, strat and SD without a match, one game each: the columns and their order (status, ready-up, name, mark, match problem, statistics, ping), the rows, the context menu (name, match name, match info, marks, RCON only after `rcon login`), a mark (team gametypes), kick and ban of a bot by a click, the red rows of the kicked players, the top player at the end of the map (DM, TDM), a played round (RE) | ~7 min |
| `test_match_maps.py` | a BO3 of 2 maps, 1 round per side: the player colors of the match (the arrow in the place of the marks only for the mates), the scoreboard of map 1 behind its button on map 2 (also after the halftime and a reconnect), no button after the match | ~3 min |
| `test_context_menu.py` | SD without a match, 3 bots: the marks (sniper, shotgun) in the context menu only on an enemy, not on a mate, a second game client without a team, a spectator or a streamer; a forged mark response on the player without a team is refused | ~30 s |
| `test_screenshots.py` | the screenshots of the scoreboard for README.md, in an English game without the snowman event: SD with the comp rules (MR12, played to 13:5 with fast rounds), the players of the teams eSuba and TEK-9 with clan tags in CoD2x colors, the missing players and the match info (team menu), the ready-up (TAB), the context menu with RCON, a live round with marks and hidden enemy values, a second game client without a match id that joins as a streamer after the halftime (recording icon, its TAB), the progress with a player that left, the best players at the end of the map; `--images` writes them into `images/zpam414_scoreboard_*.png` (1280x720) | ~3 min |

```
python tests/test_match_fast.py [--keep]
python tests/test_match_long.py [--keep]
python tests/test_scoreboard.py [dm tdm ctf hq htf re strat nomatch]
python tests/test_context_menu.py [--keep]
python tests/test_screenshots.py [--images]
```

Exit code 0 = all checks passed, 1 = a check failed, 2 = the game crashed. `--keep` leaves the game running.
Results go to `tests/results/<fast|long|scoreboard_<gametype>>/`: `checks.txt`, `games_mp.log`, `console_mp.log`, screenshots, the
match server log and the uploads, and `hang.txt` (the threads of the game) when the game stopped answering.
Every `script runtime error` in the console is a failed check.

## Requirements

- A **debug build** of CoD2x in `D:/CoD2x` (`make build_win`), or set `COD2X` to the repository. The tests use
  its control pipe (`tools/game_pipe.py`), its match server (`tools/match_server`) and the GSC method
  `test_playerSetUserinfo`; all of them exist only in a debug build.
- `COD2X_GAME` runs `CoD2MP_s.exe` and `mss32.dll` from another folder (another CoD2x build); the game IWDs still
  come from `D:/CoD2x/bin/windows/main`.
- 64-bit Python 3; Pillow for PNG screenshots (BMP without it).

The game starts without the focus (its window is shown inactive) and its window is moved out of the desktop (it is
only in the taskbar): it still draws its frames for the screenshots. It is not minimized: a minimized game draws no
frames, its listen server runs slower and showing it again releases the keys. `ZPAM_TEST_WINDOW=normal` keeps the
window on the desktop (still without the focus). Do not type into it while a test runs.

## How it works

- `zpamtest.py` builds `tests/game` (hard links to the game IWDs, a copy of the profiles and
  `zpamNNN.iwd` = `source` + `tests/gsc`), starts the match server with `tests/matches/zpam-5v5.json` (BO1,
  mp_toujane, 5 players per team, logins `tc-a1`..`tc-a5`, `tc-b1`..`tc-b5`), starts the game with
  `pam_mode comp_custom` and `match login tc-a1` / `match create`, and drives the game through the pipe; the game
  has `in_mouse 0`, the mouse stays free.
- `tests/gsc/.../_custom_rules.gsc` replaces zPAM's empty file meant for that: the short timers and the round
  limits of the test (cvar `zpam_test` = `fast` / `long`), and it starts the driver. zPAM itself is not changed.
- `tests/gsc/.../_zpam_test.gsc` is the driver. Bots cannot press keys, so it plays them through the zPAM code
  a player reaches: menu responses (team, weapon, bash, timeout), the ready state, the damage callback. Its
  commands and the state it publishes are described at the top of the file. zPAM makes bots ready and killable
  in each ready-up; the driver undoes that, so the bots start like players.
- The test client (tc-a1) is played with real input: clicks in the menus (team, weapon, streamer, the timeout
  of the ESC menu, the marks in the scoreboard), the quick message menu (V, 7) for bash, TAB in the streamer menu,
  the use key to ready up, a grenade throw, aiming and firing at a bot. Menu items are clicked by their name or the
  key of their localized text (the command `click` of the pipe), so the tests work in every language.
- The tests wait for states, not for fixed times. The match server port (28998) must be free: a match server
  of an earlier test that still runs stops the test.
