# zPAM match tests

Automated tests that play a whole match in the real game: the current `source` folder runs in a CoD2x listen
server with the test client and 9 bots, in a match of a local match server. They catch what a compile check
cannot: script runtime errors, a stuck ready-up, a wrong side switch, a wrong score or a broken upload.

| Test | What it plays | Time |
|---|---|---|
| `test_match_fast.py` | join 5 vs 5, ready-up, 1 round per side, halftime, end of the match, upload | ~1 min |
| `test_match_long.py` | ready-up actions (respawn, kills, killing off, grenade damage, a real grenade throw and a real head shot of the test client), bash, a timeout in the strat time, a disconnect and reconnect, 3 rounds per side, halftime, overtime at 3:3, a timeout in a live overtime round, overtime halftime, the finish at 6:3, upload | ~3 min |

```
python tests/test_match_fast.py [--keep]
python tests/test_match_long.py [--keep]
```

Exit code 0 = all checks passed, 1 = a check failed, 2 = the game crashed. `--keep` leaves the game running.
Results go to `tests/results/<fast|long>/`: `checks.txt`, `games_mp.log`, `console_mp.log`, screenshots, the
match server log and the uploads, and `hang.txt` (the threads of the game) when the game stopped answering.
Every `script runtime error` in the console is a failed check.

## Requirements

- A **debug build** of CoD2x in `D:/CoD2x` (`make build_win`), or set `COD2X` to the repository. The tests use
  its control pipe (`tools/game_pipe.py`), its match server (`tools/match_server`) and the GSC method
  `test_playerSetUserinfo`; all of them exist only in a debug build.
- `COD2X_GAME` runs `CoD2MP_s.exe` and `mss32.dll` from another folder (another CoD2x build); the game IWDs still
  come from `D:/CoD2x/bin/windows/main`.
- 64-bit Python 3; Pillow for PNG screenshots (BMP without it).

The game window opens on the desktop. Do not type into it while a test runs.

## How it works

- `zpamtest.py` builds `tests/game` (hard links to the game IWDs, a copy of the profiles and
  `zpamNNN.iwd` = `source` + `tests/gsc`), starts the match server with `tests/matches/zpam-5v5.json` (BO1,
  mp_toujane, 5 players per team, logins `tc-a1`..`tc-a5`, `tc-b1`..`tc-b5`), starts the game with
  `pam_mode comp_custom` and `match login tc-a1` / `match create`, and drives the game through the pipe.
- `tests/gsc/.../_custom_rules.gsc` replaces zPAM's empty file meant for that: the short timers and the round
  limits of the test (cvar `zpam_test` = `fast` / `long`), and it starts the driver. zPAM itself is not changed.
- `tests/gsc/.../_zpam_test.gsc` is the driver. Bots cannot press keys, so it plays them through the zPAM code
  a player reaches: menu responses (team, weapon, bash, timeout), the ready state, the damage callback. Its
  commands and the state it publishes are described at the top of the file. zPAM makes bots ready and killable
  in each ready-up; the driver undoes that, so the bots start like players.
- The test client (tc-a1) is played with real input: the use key to ready up, a grenade throw, aiming and
  firing at a bot.
