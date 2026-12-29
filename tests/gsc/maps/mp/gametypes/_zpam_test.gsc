/*
	Test driver - test build only (tests/gsc, packed over the zPAM source by tests/zpamtest.py).
	Started by the test _custom_rules.gsc on every map start / map_restart. Needs a debug build of CoD2x
	(test_playerSetUserinfo gives the bots their match login).

	Bots cannot press keys, so the driver plays them through the same zPAM code a player reaches: menu responses
	(team, weapon, bash, timeout), the ready state of the ready-up, the damage callback (kills, grenade damage).
	The test client (the human, logged in as tc-a1) is played with real input by the runner (tools/game_pipe.py).

	Players are named by their match login (tc-a1, tc-b3, ...); "human" is the test client.
	Groups: all, bots, allies, axis, team1, team2.

	Commands: the runner sets the cvar zpam_test_cmd "<seq> <command> <args>", the driver answers in games_mp.log
	with "TEST RESULT <seq> <key>=<value>" lines and "TEST DONE <seq>" ("TEST RESULT <seq> error=..." on a failure).
		bots <login>[:<name>]...	add a bot per login, it joins the side of its match team and picks a weapon; the
									name of the bot ("~" = a space), else the name of the game (bot0, ...)
		join <who> [weapon]			join the side of the match team (also the human), weapon "random" by default for bots,
									a bolt action rifle for the human
		ready <who> / unready <who>	ready state in the ready-up (the human readies up with the use key)
		killer <who> <0|1>			killing in the ready-up on / off
		kill <attacker> <victim>	a lethal head shot through the damage callback (melee with the pistol in bash)
		damage <attacker> <victim> <damage> <MOD> [weapon]	returns the health before and after
		nades <who> [count]			frag grenades of the first player, sets them to count (a throw of a bot)
		suicide <who>
		wipe <allies|axis>			waits for the live round, then kills the side, one player after another
		menu <who> <response>		a response of the ingame menu (bash, timeout)
		disconnect <login>			kicks the bot
		rename <login> <name>		the name of the bot from the next map_restart (CoD2x reads the userinfo then)
		place <login>				the bot stands in front of the human, facing him; returns its client number
		hide <login> <side>			the bot stands behind the wall in front of the human, on the ground (XRAY)
		flag <who> <own|enemy>		CTF: the player stands on the flag of his side / of the enemy, the game takes, captures
									or returns it; returns the status of the flag before
		players						team, state, ready, health, client number of every player

	State: the cvar zpam_test_state (also logged as "TEST STATE ..." on a change):
		readyup timeout bash strat live ended halftime overtime round played score (allies:axis) team1 (side) state
*/

#include maps\mp\gametypes\global\_global;

init(test)
{
	if (isDefined(level.zpamTest))
		return;
	level.zpamTest = test;
	level.zpamTest_pendingLogin = undefined;

	addEventListener("onConnecting", ::onConnecting);
	addEventListener("onConnected", ::onConnected);

	level thread commands();
	level thread publishState();
}

testLog(text)
{
	logPrint("TEST " + text + "\n");
}

result(seq, key, value)
{
	testLog("RESULT " + seq + " " + key + "=" + value);
}


/****************************************************************************************************************
* State
****************************************************************************************************************/

publishState()
{
	wait 0;	// zPAM's modules set their level variables in their init threads

	last = "";
	for (;;)
	{
		state = getState();
		if (state != last)
		{
			setCvar("zpam_test_state", state);
			testLog("STATE " + state);
			last = state;
		}
		wait level.frame;
	}
}

getState()
{
	team1 = "";
	if (isDefined(game["match_team1_side"]))
		team1 = game["match_team1_side"];

	return "readyup=" + flag(level.in_readyup) +
		" timeout=" + flag(level.in_timeout) +
		" bash=" + flag(level.in_bash) +
		" strat=" + flag(level.in_strattime) +
		" live=" + flag(level.roundstarted) +
		" ended=" + flag(level.roundended) +
		" halftime=" + flag(game["is_halftime"]) +
		" overtime=" + flag(game["overtime_active"]) +
		" round=" + number(game["round"]) +
		" played=" + number(game["roundsplayed"]) +
		" score=" + number(game["allies_score"]) + ":" + number(game["axis_score"]) +
		" team1=" + team1 +
		" state=" + game["state"];
}

flag(value)
{
	if (isDefined(value) && value)
		return 1;
	return 0;
}

number(value)
{
	if (isDefined(value))
		return value;
	return 0;
}


/****************************************************************************************************************
* Players
****************************************************************************************************************/

// A bot gets its login (and its name) before zPAM's match info looks at it (this listener is added before zPAM's modules)
onConnecting(firstTime)
{
	if (isDefined(level.zpamTest_pendingLogin) && !isDefined(self.pers["zpamTestLogin"]))
	{
		self.pers["zpamTestLogin"] = level.zpamTest_pendingLogin;
		self test_playerSetUserinfo("match_login", self.pers["zpamTestLogin"]);
		if (isDefined(level.zpamTest_pendingName))
			self test_playerSetUserinfo("name", level.zpamTest_pendingName);
	}
}

onConnected()
{
	self thread watchAlive();

	if (isDefined(self.pers["zpamTestLogin"]))
		self thread botThink();
}

loginOf(player)
{
	if (isDefined(player.pers["zpamTestLogin"]))
		return player.pers["zpamTestLogin"];
	if (matchIsActivated())
	{
		uuid = player matchPlayerGetData("uuid");
		if (uuid != "")
			return uuid;
	}
	return "client" + player getEntityNumber();
}

// "allies", "axis", "spectator", "streamer", "none" before the first team
teamOf(player)
{
	if (isDefined(player.pers["team"]))
		return player.pers["team"];
	return "none";
}

isTestBot(player)
{
	return isDefined(player.pers["zpamTestLogin"]);
}

// "team1" / "team2" by the login of the match
matchTeamOf(player)
{
	if (matchIsActivated())
	{
		team = player matchPlayerGetData("team");
		if (team == "team1" || team == "team2")
			return team;
	}
	if (startsWith(loginOf(player), "tc-b"))
		return "team2";
	return "team1";
}

// The side of the match team: where its players are, else team1 = allies at the start
sideOf(player)
{
	team = matchTeamOf(player);
	players = getentarray("player", "classname");
	for (i = 0; i < players.size; i++)
	{
		other = players[i];
		if (other != player && matchTeamOf(other) == team && (teamOf(other) == "allies" || teamOf(other) == "axis"))
			return teamOf(other);
	}
	if (team == "team1")
		return "allies";
	return "axis";
}

// Logs every death and spawn of the player
watchAlive()
{
	self endon("disconnect");

	alive = isAlive(self);
	for (;;)
	{
		wait level.frame;
		if (isAlive(self) != alive)
		{
			alive = isAlive(self);
			if (alive)
				testLog("ALIVE " + loginOf(self) + " " + teamOf(self));
			else
				testLog("DEAD " + loginOf(self) + " " + teamOf(self));
		}
	}
}

// A bot joins its side, picks a weapon and stays where it is (test clients move and shoot randomly).
// zPAM makes bots ready and killable in each ready-up (_readyup.gsc), here they start like players: not ready,
// killing off - the test readies them up.
botThink()
{
	self endon("disconnect");

	inReadyup = false;
	reset = false;
	for (;;)
	{
		if (isAlive(self))
			self freezeControls(true);

		if (level.in_readyup != inReadyup)
		{
			inReadyup = level.in_readyup;
			reset = false;
		}
		if (inReadyup && !reset && isDefined(self.isReady) && self.isReady)
		{
			self maps\mp\gametypes\_readyup::unsetReady();
			self maps\mp\gametypes\_readyup::disableKilling();
			reset = true;
		}

		if (teamOf(self) != "allies" && teamOf(self) != "axis")
		{
			if (game["state"] != "intermission" && !(isDefined(self.zpamTestStaysSpectator) && self.zpamTestStaysSpectator))
			{
				self joinSide("random");
				wait 1;
				continue;
			}
		}
		else if (!isDefined(self.pers["weapon"]))
		{
			self notify("menuresponse", game["menu_weapon_" + self.pers["team"]], "random");
			wait 1;
			continue;
		}
		wait level.frame;
	}
}

joinSide(weapon)
{
	side = sideOf(self);
	if (teamOf(self) != side)
	{
		self notify("menuresponse", game["menu_team"], side);
		wait level.frame;
	}
	if (teamOf(self) != side)
		return;	// not joined (yet), the bot tries again
	if (weapon == "")
	{
		weapon = "random";
		if (!isTestBot(self))
			weapon = boltAction(self.pers["team"]);
	}
	self notify("menuresponse", game["menu_weapon_" + self.pers["team"]], weapon);
}

boltAction(team)
{
	for (i = 0; i < level.weaponnames.size; i++)
	{
		weapon = level.weapons[level.weaponnames[i]];
		if (weapon.classname == "boltaction" && weapon.team == team && weapon.allow)
			return level.weaponnames[i];
	}
	return "random";
}

// who: a login, human, all, bots, allies, axis, team1, team2
findPlayers(who)
{
	found = [];
	players = getentarray("player", "classname");
	for (i = 0; i < players.size; i++)
	{
		player = players[i];
		ok = false;
		switch (who)
		{
			case "all":		ok = true; break;
			case "bots":	ok = isTestBot(player); break;
			case "human":	ok = !isTestBot(player); break;
			case "allies":
			case "axis":	ok = teamOf(player) == who; break;
			case "team1":
			case "team2":	ok = matchTeamOf(player) == who; break;
			default:		ok = loginOf(player) == who; break;
		}
		if (ok)
			found[found.size] = player;
	}
	return found;
}

currentWeapon(player)
{
	weapon = player getCurrentWeapon();
	if (weapon == "none" || weapon == "")
		weapon = player getWeaponSlotWeapon("primary");
	if (weapon == "none" || weapon == "")
		weapon = player getWeaponSlotWeapon("primaryb");
	return weapon;
}

// Through zPAM's damage callback, as a hit of the engine
hit(attacker, damage, mod, weapon, hitLoc)
{
	dir = vectorNormalize(self.origin - attacker.origin);
	point = self.origin + (0, 0, 60);
	self maps\mp\gametypes\_callbacksetup::CodeCallback_PlayerDamage(attacker, attacker, damage, 0, mod, weapon, point, dir, hitLoc, 0);
}

// A lethal hit: a head shot, in bash a pistol bash
killBy(attacker)
{
	if (level.in_bash)
	{
		weapon = attacker getWeaponSlotWeapon("primaryb");
		if (!maps\mp\gametypes\_weapons::isPistol(weapon))
			weapon = currentWeapon(attacker);
		self hit(attacker, 200, "MOD_MELEE", weapon, "torso_upper");
	}
	else
		self hit(attacker, 200, "MOD_RIFLE_BULLET", currentWeapon(attacker), "head");
}


/****************************************************************************************************************
* Commands
****************************************************************************************************************/

commands()
{
	wait 0;

	for (;;)
	{
		line = getCvar("zpam_test_cmd");
		if (line != "")
		{
			setCvar("zpam_test_cmd", "");
			args = splitString(line, " ");
			seq = args[0];
			command(seq, args);
			testLog("DONE " + seq);
		}
		wait level.frame;
	}
}

command(seq, args)
{
	switch (args[1])
	{
		case "bots":		cmdBots(seq, args); return;
		case "join":		cmdJoin(seq, args); return;
		case "ready":		cmdReady(seq, args, true); return;
		case "unready":		cmdReady(seq, args, false); return;
		case "killer":		cmdKiller(seq, args); return;
		case "kill":		cmdKill(seq, args); return;
		case "damage":		cmdDamage(seq, args); return;
		case "nades":		cmdNades(seq, args); return;
		case "suicide":		cmdSuicide(seq, args); return;
		case "wipe":		cmdWipe(seq, args); return;
		case "menu":		cmdMenu(seq, args); return;
		case "disconnect":	cmdDisconnect(seq, args); return;
		case "rename":		cmdRename(seq, args); return;
		case "place":		cmdPlace(seq, args); return;
		case "hide":		cmdHide(seq, args); return;
		case "flag":		cmdFlag(seq, args); return;
		case "placesmoke":	cmdPlaceSmoke(seq, args); return;
		case "give":		cmdGive(seq, args); return;
		case "team":		cmdTeam(seq, args); return;
		case "response":	cmdResponse(seq, args); return;
		case "peek":		cmdPeek(seq, args); return;
		case "players":		cmdPlayers(seq); return;
		case "clientcvar":	cmdClientCvar(seq, args); return;
	}
	result(seq, "error", "unknown command " + args[1]);
}

// The first player of who, an error result if there is none
onePlayer(seq, who)
{
	players = findPlayers(who);
	if (players.size == 0)
	{
		result(seq, "error", "no player " + who);
		return undefined;
	}
	return players[0];
}

cmdBots(seq, args)
{
	added = 0;
	for (i = 2; i < args.size; i++)
	{
		// <login> or <login>:<name> ("~" is a space of the name)
		login = args[i];
		name = undefined;
		parts = strTok(args[i], ":");
		if (parts.size == 2)
		{
			login = parts[0];
			name = "";
			for (c = 0; c < parts[1].size; c++)
			{
				if (parts[1][c] == "~")	name += " ";
				else					name += parts[1][c];
			}
		}

		// addtestclient fails for a while after the map start
		bot = undefined;
		for (tries = 0; tries < 20 && !isDefined(bot); tries++)
		{
			level.zpamTest_pendingLogin = login;
			level.zpamTest_pendingName = name;
			bot = maps\mp\gametypes\_bots::addBot(true);	// true = no zPAM bot logic
			level.zpamTest_pendingLogin = undefined;
			level.zpamTest_pendingName = undefined;
			if (!isDefined(bot))
				wait 0.5;
		}
		if (!isDefined(bot))
		{
			result(seq, "error", "no free slot for " + login);
			return;
		}
		if (!isDefined(bot.pers["zpamTestLogin"]))	// connected without onConnecting (should not happen)
		{
			bot.pers["zpamTestLogin"] = login;
			bot test_playerSetUserinfo("match_login", login);
			if (isDefined(name))
				bot test_playerSetUserinfo("name", name);
			bot thread botThink();
		}
		added++;
		wait 0.25;
	}
	result(seq, "added", added);
}

cmdJoin(seq, args)
{
	weapon = "";
	if (args.size > 3)
		weapon = args[3];
	players = findPlayers(args[2]);
	for (i = 0; i < players.size; i++)
		players[i] joinSide(weapon);
	result(seq, "joined", players.size);
}

cmdReady(seq, args, ready)
{
	players = findPlayers(args[2]);
	for (i = 0; i < players.size; i++)
	{
		if (ready)
			players[i] maps\mp\gametypes\_readyup::setReady();
		else
			players[i] maps\mp\gametypes\_readyup::unsetReady();
	}
	level thread maps\mp\gametypes\_readyup::Check_All_Ready();
	result(seq, "players", players.size);
}

cmdKiller(seq, args)
{
	players = findPlayers(args[2]);
	for (i = 0; i < players.size; i++)
	{
		if (args[3] == "1")
			players[i] maps\mp\gametypes\_readyup::enableKilling();
		else
			players[i] maps\mp\gametypes\_readyup::disableKilling();
	}
	result(seq, "players", players.size);
}

cmdKill(seq, args)
{
	attacker = onePlayer(seq, args[2]);
	victim = onePlayer(seq, args[3]);
	if (!isDefined(attacker) || !isDefined(victim))
		return;
	victim killBy(attacker);
	result(seq, "alive", flag(isAlive(victim)));
}

cmdDamage(seq, args)
{
	attacker = onePlayer(seq, args[2]);
	victim = onePlayer(seq, args[3]);
	if (!isDefined(attacker) || !isDefined(victim))
		return;
	weapon = currentWeapon(attacker);
	if (args.size > 6)
		weapon = args[6];
	result(seq, "before", victim.health);
	victim hit(attacker, int(args[4]), args[5], weapon, "torso_upper");
	result(seq, "after", victim.health);
}

cmdNades(seq, args)
{
	player = onePlayer(seq, args[2]);
	if (!isDefined(player))
		return;
	if (args.size > 3)
	{
		grenades = [];
		grenades[0] = "frag_grenade_american_mp";
		grenades[1] = "frag_grenade_british_mp";
		grenades[2] = "frag_grenade_russian_mp";
		grenades[3] = "frag_grenade_german_mp";
		for (i = 0; i < grenades.size; i++)
		{
			if (player hasWeapon(grenades[i]))
				player setWeaponClipAmmo(grenades[i], int(args[3]));
		}
	}
	result(seq, "count", player maps\mp\gametypes\_weapons::getFragGrenadeCount());
}

cmdSuicide(seq, args)
{
	player = onePlayer(seq, args[2]);
	if (!isDefined(player))
		return;
	player suicide();
	result(seq, "alive", flag(isAlive(player)));
}

cmdWipe(seq, args)
{
	side = args[2];
	enemy = "axis";
	if (side == "axis")
		enemy = "allies";

	for (i = 0; i < 200 && !(isDefined(level.roundstarted) && level.roundstarted) && !level.in_bash; i++)
		wait 0.1;
	wait 0.5;

	// Only real kills count: a hit may be blocked (in bash before the pistols are given)
	killed = 0;
	for (tries = 0; tries < 40; tries++)
	{
		if (level.roundended)
			break;
		victims = aliveOf(side);
		attackers = aliveOf(enemy);
		if (victims.size == 0 || attackers.size == 0)
			break;
		victim = victims[0];
		victim killBy(attackers[tries % attackers.size]);
		wait 0.3;
		if (!isDefined(victim) || !isAlive(victim))
			killed++;
	}
	result(seq, "tries", tries);
	result(seq, "killed", killed);
}

aliveOf(side)
{
	alive = [];
	players = getentarray("player", "classname");
	for (i = 0; i < players.size; i++)
	{
		if (teamOf(players[i]) == side && isAlive(players[i]))
			alive[alive.size] = players[i];
	}
	return alive;
}

cmdMenu(seq, args)
{
	player = onePlayer(seq, args[2]);
	if (!isDefined(player))
		return;
	player notify("menuresponse", game["menu_ingame"], args[3]);
	result(seq, "ok", 1);
}

cmdDisconnect(seq, args)
{
	player = onePlayer(seq, args[2]);
	if (!isDefined(player))
		return;
	if (!isTestBot(player))
	{
		result(seq, "error", args[2] + " is not a bot");
		return;
	}
	kick(player getEntityNumber());
	result(seq, "ok", 1);
}

cmdRename(seq, args)
{
	player = onePlayer(seq, args[2]);
	if (!isDefined(player))
		return;
	if (!isTestBot(player))
	{
		result(seq, "error", args[2] + " is not a bot");
		return;
	}
	player test_playerSetUserinfo("name", args[3]);
	result(seq, "ok", 1);
}

// place <who> [distance] [wall] - the player in front of the human (250 units, or less if a wall is closer, "wall" = also behind a wall), facing him
cmdPlace(seq, args)
{
	bot = onePlayer(seq, args[2]);
	human = onePlayer(seq, "human");
	if (!isDefined(bot) || !isDefined(human))
		return;

	wanted = 250;
	if (args.size > 3)
		wanted = int(args[3]);

	angles = human getPlayerAngles();
	forward = anglesToForward((0, angles[1], 0));
	eye = human.origin + (0, 0, 60);
	trace = bulletTrace(eye, eye + (forward[0] * wanted, forward[1] * wanted, 0), false, human);
	distance = wanted * trace["fraction"] - 40;
	if (distance < 80)
		distance = 80;
	if (args.size > 4 && args[4] == "wall")	// also behind a wall
		distance = wanted;
	pos = eye + (forward[0] * distance, forward[1] * distance, 0);
	trace = bulletTrace(pos, pos - (0, 0, 1024), false, undefined);
	spot = trace["position"];

	bot setOrigin(spot);
	bot setPlayerAngles((0, angles[1] + 180, 0));
	result(seq, "client", bot getEntityNumber());
	result(seq, "distance", int(distance));
}

// flag <who> <own|enemy> - CTF: the player stands on the flag (its trigger, also a dropped one), as if he ran to it
cmdFlag(seq, args)
{
	player = onePlayer(seq, args[2]);
	if (!isDefined(player))
		return;

	team = player.pers["team"];
	if (args.size > 3 && args[3] == "enemy")
	{
		if (team == "allies")
			team = "axis";
		else
			team = "allies";
	}
	name = "axis_flag";
	if (team == "allies")
		name = "allied_flag";
	flag = getent(name, "targetname");
	if (!isDefined(flag))
	{
		result(seq, "error", "no " + name);
		return;
	}

	result(seq, "status", flag.status);
	player setOrigin(flag.origin);
}

// hide <who> <side> - the player behind the first wall in front of the human, on the ground of the human (not on a roof),
// hidden from him, side = units to the right of his view; facing him. An error result if there is no such place.
cmdHide(seq, args)
{
	bot = onePlayer(seq, args[2]);
	human = onePlayer(seq, "human");
	if (!isDefined(bot) || !isDefined(human))
		return;

	angles = human getPlayerAngles();
	forward = anglesToForward((0, angles[1], 0));
	right = anglesToRight((0, angles[1], 0));
	side = int(args[3]);
	eye = human.origin + (0, 0, 60);
	start = eye + (right[0] * side, right[1] * side, 0);

	trace = bulletTrace(start, start + (forward[0] * 2000, forward[1] * 2000, 0), false, human);
	wall = 2000 * trace["fraction"];
	for (distance = wall + 60; distance < wall + 800; distance += 30)
	{
		pos = start + (forward[0] * distance, forward[1] * distance, 0);
		down = bulletTrace(pos, pos - (0, 0, 1024), false, undefined);
		spot = down["position"];
		if (down["fraction"] == 0 || spot[2] > human.origin[2] + 40 || spot[2] < human.origin[2] - 80)
			continue;	// in a wall, on a roof or in a hole
		room = bulletTrace(spot + (0, 0, 10), spot + (0, 0, 72), false, undefined);
		if (room["fraction"] < 1)
			continue;	// no room to stand
		view = bulletTrace(eye, spot + (0, 0, 50), false, human);
		if (view["fraction"] == 1)
			continue;	// the human sees him
		bot setOrigin(spot);
		bot setPlayerAngles((0, angles[1] + 180, 0));
		result(seq, "client", bot getEntityNumber());
		result(seq, "distance", int(distance));
		return;
	}
	result(seq, "error", "no place behind a wall");
}

// placesmoke <who> - the player 200 units behind the newest smoke grenade (as seen from the human), facing the human
cmdPlaceSmoke(seq, args)
{
	bot = onePlayer(seq, args[2]);
	human = onePlayer(seq, "human");
	if (!isDefined(bot) || !isDefined(human))
		return;

	grenades = getentarray("grenade", "classname");
	if (grenades.size == 0)
	{
		result(seq, "error", "no grenade");
		return;
	}
	smoke = grenades[grenades.size - 1];

	dir = vectorNormalize((smoke.origin[0] - human.origin[0], smoke.origin[1] - human.origin[1], 0));
	pos = smoke.origin + (dir[0] * 200, dir[1] * 200, 60);
	trace = bulletTrace(pos, pos - (0, 0, 1024), false, undefined);

	bot setOrigin(trace["position"]);
	angles = vectorToAngles((0 - dir[0], 0 - dir[1], 0));
	bot setPlayerAngles((0, angles[1], 0));
	result(seq, "client", bot getEntityNumber());
	result(seq, "distance", int(distance(human.origin, trace["position"])));
}

// team <who> <allies|axis|spectator> - the response of the team menu; a bot moved to the spectators stays there
cmdTeam(seq, args)
{
	players = findPlayers(args[2]);
	for (i = 0; i < players.size; i++)
	{
		players[i].zpamTestStaysSpectator = args[3] == "spectator";
		players[i] notify("menuresponse", game["menu_team"], args[3]);
	}
	result(seq, "players", players.size);
}

// peek <who> <target> [back] [skip] - the free spectating <who> (streamer / spectator) behind the closest wall from the
// <target> player, <back> units behind the wall (150), looking at the target through the wall; <skip> = use the next
// wall instead of the closest one (other directions)
cmdPeek(seq, args)
{
	viewer = onePlayer(seq, args[2]);
	target = onePlayer(seq, args[3]);
	if (!isDefined(viewer) || !isDefined(target))
		return;
	back = 150;
	if (args.size > 4)
		back = int(args[4]);
	skip = 0;
	if (args.size > 5)
		skip = int(args[5]);

	eye = target.origin + (0, 0, 50);
	found = [];
	for (i = 0; i < 24; i++)
	{
		yaw = i * 15;
		dir = anglesToForward((0, yaw, 0));
		trace = bulletTrace(eye, eye + (dir[0] * 700, dir[1] * 700, 0), false, target);
		wall = 700 * trace["fraction"];
		if (trace["fraction"] >= 1 || wall < 100)
			continue;
		pos = eye + (dir[0] * (wall + back), dir[1] * (wall + back), 30);
		// open space behind the wall: the way back to the wall is free
		trace2 = bulletTrace(pos, eye + (dir[0] * (wall + 4), dir[1] * (wall + 4), 30), false, undefined);
		if (trace2["fraction"] < 0.97)
			continue;
		found[found.size] = pos;
	}
	if (found.size == 0)
	{
		result(seq, "error", "no wall");
		return;
	}
	pos = found[skip % found.size];
	angles = vectorToAngles(eye - pos);
	viewer setOrigin(pos);
	viewer setPlayerAngles(angles);
	result(seq, "walls", found.size);
	result(seq, "distance", int(distance(pos, eye)));
}

// response <who> <menu> <response> - a menu response, the menu is a name of game["menu_<menu>"] (e.g. streamersystem)
cmdResponse(seq, args)
{
	players = findPlayers(args[2]);
	for (i = 0; i < players.size; i++)
		players[i] notify("menuresponse", game["menu_" + args[3]], args[4]);
	result(seq, "players", players.size);
}

// clientcvar <who> <cvar> <value...> - sets a cvar of the client, the words of the value joined by spaces, "|" is a new line, "~" a space
cmdClientCvar(seq, args)
{
	value = "";
	for (i = 4; i < args.size; i++)
	{
		if (i > 4)
			value += " ";
		value += args[i];
	}
	text = "";
	for (i = 0; i < value.size; i++)
	{
		if (value[i] == "|")
			text += "\n";
		else if (value[i] == "~")
			text += " ";
		else
			text += value[i];
	}
	players = findPlayers(args[2]);
	for (i = 0; i < players.size; i++)
		players[i] setClientCvar(args[3], text);
	result(seq, "players", players.size);
}

// give <who> <weapon> [ammo] - a weapon (also a grenade) with its clip ammo
cmdGive(seq, args)
{
	player = onePlayer(seq, args[2]);
	if (!isDefined(player))
		return;
	player giveWeapon(args[3]);
	if (args.size > 4)
		player setWeaponClipAmmo(args[3], int(args[4]));
	result(seq, "ok", 1);
}

cmdPlayers(seq)
{
	players = getentarray("player", "classname");
	for (i = 0; i < players.size; i++)
	{
		player = players[i];
		team = teamOf(player);
		ready = 0;
		if (isDefined(player.isReady) && player.isReady)
			ready = 1;
		allowed = 0;
		if (matchIsActivated() && player matchPlayerIsAllowed())
			allowed = 1;
		result(seq, loginOf(player), team + "," + player.sessionstate + ",ready" + ready + ",hp" + player.health +
			",client" + player getEntityNumber() + ",allowed" + allowed + "," + matchTeamOf(player));
	}
	result(seq, "count", players.size);
}
