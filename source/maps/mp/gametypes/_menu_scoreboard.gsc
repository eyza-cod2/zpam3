#include maps\mp\gametypes\global\_global;

/*
Scoreboard of CoD2x, defined by the script (scoreboardAddColumnText, ...): TAB, the end of the map and the menus (the ESC
menu, the team menu and the streamer menu, menu item with ownerdraw 506) show the same players. TAB is simple as the
original (the score, the kills, the deaths, no texts under the players), the menus and the end of the map have all
statistics and the match info (the fields showTab, showMenu, showIntermission of the columns and the footers). CoD2x
shows only what the script gives it: zPAM sets all values except the names and pings, adds the rows of the players that
left and decides who may do what. CoD2x sends the table to the players when something has changed.

From the left: a narrow empty place, the mark of an enemy or the arrow in the player color of a teammate (team
gametypes, the column "color" is drawn in the place of "mark"), the status icon of the game (dead, ...), ready or not
ready (only in the ready-up), the name, the icon of a problem in the match system (only when some player has a
problem), the statistics and the ping.

A click on a player in a menu opens the context menu of CoD2x (contextMenuAddItem), a clicked item is the response
"contextmenu:scoreboard_player:<item>:<entity number>":
	name, match_name	the name in the game and in the match system (only when a match is active)
	match/...			texts of the match system about the player (only when a match is active)
	sniper, shotgun		marks of an enemy (team gametypes, not in public mode), also in the list of enemies (_players_left.gsc)
	rcon/kick			players logged in to RCON (_menu_rcon.gsc): kick, kick with a temporary ban
	rcon/ban

What the scripts set again after every map_restart (CoD2x forgets it, within 1 second the players keep the last table):
the definition (define), the values of the players (onConnected, updateStats, updateMatch, the thread updateTable),
the rows of the players that left (updateLeftRows, from game["playerstats"]) and the states of the context menu.
CoD2x keeps the progress of the match (round based gametypes) until the map ends or clearProgress() is called.

The scoreboards of the finished maps of a match (saveSnapshot): the menus show a button for every one of them and for
the map played now. CoD2x keeps them over the maps until removeSnapshotsOfOtherMatch() removes them.
*/

init()
{
	// Round based gametypes: the row with the played rounds
	level.scoreboard_progress = (level.gametype == "sd" || level.gametype == "re");

	// Team gametypes: the marks of the enemies
	level.scoreboard_teams = (level.gametype != "dm" && level.gametype != "strat");

	if (game["firstInit"])
	{
		precacheShader("zpam_icon_sniper");
		precacheShader("zpam_icon_shotgun");
		precacheShader("zpam_icon_match_error");
		precacheShader("zpam_icon_match_unknown");
		precacheShader("zpam_icon_match_noside");
		precacheShader("scoreboard_disconnected");	// a player that left (addLeftRow)
		if (level.scoreboard_progress)
			precacheShader("scoreboard_timeout");	// the progress of the match (addProgressTimeout)
		if (level.gametype == "sd")
		{
			precacheShader("scoreboard_bomb");
			precacheShader("scoreboard_defuse");
		}

		removeSnapshotsOfOtherMatch();
	}

	level.scoreboard_teamNames = [];				// the team names set in the headings (updateTeamNames)
	level.scoreboard_bestPlayersSet = false;		// the rows of the best players are added (end of the map)
	level.scoreboard_leftRows = [];					// rows of the players that left, by the index in game["playerstats"]
	level.scoreboard_leftRowsReady = false;			// all players are connected again after map_restart
	level.scoreboard_missingRows = [];				// rows of the players of the match that are not connected
	level.scoreboard_missingSignature = "";			// their names, the rows are made again when they change

	addEventListener("onConnecting",    ::onConnecting);
	addEventListener("onConnected",     ::onConnected);
	addEventListener("onConnectedAll",  ::onConnectedAll);
	addEventListener("onDisconnect",    ::onDisconnect);
	addEventListener("onJoinedTeam",    ::onJoinedTeam);
	addEventListener("onStartGameType", ::onStartGameType);
	addEventListener("onMenuResponse",  ::onMenuResponse);
}

onStartGameType()
{
	define();

	level thread updateTable();
}

// Columns and the context menu - must be set again in every round (the structures of the columns are new, keep them in level)
define()
{
	scoreboardReset();
	level.sb = [];			// columns by their names
	level.sbStats = [];		// names of the columns of the statistics
	level.sbHeadings = [];	// their headings and visibility by the names, for the copies of TAB (defineTab)
	level.sbVisibility = [];

	// A narrow empty place at the left edge (it never has a value): the middle of the marks and the arrows is under the
	// middle of the icon of the team in its heading (CoD2x: 4 + 13 / 2 = 10.5 from the left edge = 6 + 9 / 2)
	column = scoreboardAddColumnIcon("space");
	column.width = 6;
	level.sb["space"] = column;

	// The mark of the enemy (sniper, shotgun), shown to his enemies (updateMark). Narrower than the other icons, so its
	// icons are closer to the status icon.
	if (level.scoreboard_teams)
	{
		column = scoreboardAddColumnIcon("mark");
		column.width = 9;
		column.visibility = "enemy";
		level.sb["mark"] = column;
	}

	// The arrow of the compass in the player color, shown to his teammates, also when he is dead (updateValues). It is
	// drawn in the place of the marks: a viewer sees the mark on the enemies and the arrow on the teammates.
	if (level.scoreboard_teams)
	{
		column = scoreboardAddColumnIcon("color");
		column.cell = level.sb["mark"];
		level.sb["color"] = column;
	}

	// Status icon of the game (dead, flag, ...)
	level.sb["status"] = scoreboardAddColumnIcon("status");

	// Ready or not ready, only in the ready-up
	column = scoreboardAddColumnIcon("readyup");
	column.autohide = true;
	level.sb["readyup"] = column;

	// CoD2x keeps the names, the rest of the width. The name starts close to the icons before it, as the icons are close
	// to each other (the default margin of CoD2x is 4).
	column = scoreboardAddColumnNick();
	column.margin = 1;
	level.sb["name"] = column;

	// A problem of the player in the match system, the column is not there while all players are ok
	column = scoreboardAddColumnIcon("match_problem");
	column.autohide = true;
	level.sb["match_problem"] = column;

	switch(level.gametype)
	{
		case "sd":		defineSD(); break;
		case "re":		defineRE(); break;
		case "strat":	defineStrat(); break;
		case "dm":		defineDM(); break;
		case "tdm":		defineTDM(); break;
		case "ctf":		defineCTF(); break;
		default:		defineTimeBased(); break;	// hq, htf
	}

	// The background of the rows of the players that left (addLeftRow): full red, for everyone
	level.sbLeftBackground = scoreboardAddBackground("left");

	column = scoreboardAddColumnPing();				// CoD2x keeps the pings
	column.heading = &"CGAME_SB_PING";
	column.width = 28;
	column.align = "right";		// as in the original
	column.line = true;
	column.showTab = false;		// TAB has its own (defineTab)
	level.sb["ping"] = column;

	defineTab();

	// Only for the texts of the context menu
	addHiddenColumn("match_name");		// name of the player in the match system
	addHiddenColumn("match_team");		// name of the team in the match system
	addHiddenColumn("match_side");		// side of the player
	addHiddenColumn("match_color");		// color code of the state of the player, the status can not be joined with it (it is localized)
	addHiddenColumn("match_status");	// the state of the player as a text

	if (level.scoreboard_progress)
		defineProgress();

	defineContextMenu();

	defineTeams();
	updateTeamNames();

	defineFooter();
}

// Teams of CoD2x besides the ones of the game, under the playing teams (updateTeam): the best players (rows of texts at the
// end of the map, addBestPlayers), the players of the match that are not connected, the players that are connecting
// (loading the map, downloading the mod), the players without the mod, the players without a team (team gametypes), the
// spectators, the streamers (spectators in the game, they see all values like the spectators). A team without rows is not
// shown.
defineTeams()
{
	team = teamsAdd("best");
	team.heading = &"ZPAM_SCOREBOARD_BEST_PLAYERS";
	team.order = 2;

	team = teamsAdd("missing");
	team.heading = &"ZPAM_SCOREBOARD_MISSING_PLAYERS";
	team.order = 3;

	team = teamsAdd("connecting");
	team.heading = &"ZPAM_SCOREBOARD_CONNECTING";
	team.order = 4;

	team = teamsAdd("nomod");
	team.heading = &"ZPAM_SCOREBOARD_NO_MOD";
	team.order = 5;

	// Team gametypes: the players that have not joined a team yet (their sessionteam is "none", the team of CoD2x for
	// the players of DM - without a heading they would look like players of the team above them)
	team = teamsAdd("noteam");
	team.heading = &"ZPAM_SCOREBOARD_NO_TEAM";
	team.order = 6;

	teamsGet("spectator").order = 7;

	team = teamsAdd("streamer");
	team.heading = &"ZPAM_SCOREBOARD_STREAMERS";
	team.order = 8;
	team.seesAll = true;
}

// Sections under the players: the match info (the menus and the end of the map, updateMatchInfo), the rules of the
// statistics (only in the menus). TAB has none of them. The sections keep the order they were set first in.
defineFooter()
{
	scoreboardSetFontSize("footer", 0.15);	// smaller than the default 0.2, the players have more space

	scoreboardSetFooter("match", undefined);
	updateMatchInfo();

	rules = [];
	if (level.gametype == "sd")
		rules[rules.size] = &"ZPAM_SCOREBOARD_RULES_SCORE";
	if (level.gametype == "sd" || level.gametype == "re")
		rules[rules.size] = &"ZPAM_SCOREBOARD_RULES_HITS";
	if (rules.size > 0)
	{
		footer = scoreboardSetFooter("rules", localizedList(rules));
		footer.showTab = false;
		footer.showIntermission = false;
	}
}

// One column of the statistics in the menus and at the end of the map: the headings that do not fit beside each other
// are in the second line. TAB has its own columns (defineTab).
addStatColumn(name, heading, width, headingRow, visibility)
{
	column = scoreboardAddColumnText(name);
	column.heading = heading;
	column.width = width;
	column.headingRow = headingRow;
	column.line = true;
	column.visibility = visibility;		// "team" = the enemies see "-", it might tell where the player is
	column.showTab = false;
	level.sb[name] = column;
	level.sbStats[level.sbStats.size] = name;
	level.sbHeadings[name] = heading;			// for the copy of TAB
	level.sbVisibility[name] = visibility;
}

/*
TAB as the original scoreboard: the score, the kills, the deaths and the ping, aligned to the right under the end of
their headings, the headings in one line in the size of the team headings, no lines. The columns are copies of the ones
of the menus (the same values, setColumn), shown only with TAB. As in the original the deaths end 66 units and the ping
at the right edge of the table, the columns are 49 wide.
*/
defineTab()
{
	level.sbTab = [];		// the copies by the name of the column of the menus

	stats = [];
	stats[stats.size] = "score";
	stats[stats.size] = "kills";
	stats[stats.size] = "deaths";
	for (i = 0; i < stats.size; i++)
	{
		if (!isDefined(level.sb[stats[i]]))
			continue;	// strat has no statistics
		column = scoreboardAddColumnText("tab_" + stats[i]);
		column.heading = level.sbHeadings[stats[i]];
		column.visibility = level.sbVisibility[stats[i]];
		setTabColumn(column, 49);
		level.sbTab[stats[i]] = column;
	}

	column = scoreboardAddColumnPing("tab_ping");	// CoD2x keeps the pings
	column.heading = &"CGAME_SB_PING";
	setTabColumn(column, 66);
}

setTabColumn(column, width)
{
	column.width = width;
	column.align = "right";
	column.headingFontSize = 0.31;	// as the team headings, as in the original
	column.showMenu = false;
	column.showIntermission = false;
}

// A column that is nowhere in the scoreboard: its values are only for the texts of the context menu
addHiddenColumn(name)
{
	column = scoreboardAddColumnText(name);
	column.showTab = false;
	column.showMenu = false;
	column.showIntermission = false;
	level.sb[name] = column;
}

defineSD()
{
	// The columns beside the name may have at most 3/4 of the 382 (CoD2x). The menus and the end of the map: the empty
	// place 6, the mark 9 (the arrows in its place), 3 icons 39 (the status, the ready-up, the match problem), the
	// statistics 193, the ping 28 = 275. TAB has its own columns (defineTab): the icons, 3 x 49, the ping 66 = 267.
	addStatColumn("score",    &"ZPAM_MENU_SCOREBOARD_SCORE",    25, 1, "team");
	addStatColumn("kills",    &"ZPAM_MENU_SCOREBOARD_KILLS",    24, 2, "all");
	addStatColumn("deaths",   &"ZPAM_MENU_SCOREBOARD_DEATHS",   24, 1, "all");
	addStatColumn("assists",  &"ZPAM_MENU_SCOREBOARD_ASSISTS",  24, 2, "team");
	addStatColumn("hits",     &"ZPAM_MENU_SCOREBOARD_HITS",     24, 1, "team");
	addStatColumn("grenades", &"ZPAM_MENU_SCOREBOARD_GRENADES", 24, 2, "team");
	addStatColumn("plants",   &"ZPAM_MENU_SCOREBOARD_PLANTS",   24, 1, "team");
	addStatColumn("defuses",  &"ZPAM_MENU_SCOREBOARD_DEFUSES",  24, 2, "team");
	scoreboardSetSort("score desc, kills desc, deaths asc");
	scoreboardSetTeamOrder("score");
	scoreboardSetWidth(382);	// as the original
}

// Retrieval: the statistics of SD without the bomb, TAB as in SD
defineRE()
{
	addStatColumn("score",    &"ZPAM_MENU_SCOREBOARD_SCORE",    30, 1, "team");
	addStatColumn("kills",    &"ZPAM_MENU_SCOREBOARD_KILLS",    28, 2, "all");
	addStatColumn("deaths",   &"ZPAM_MENU_SCOREBOARD_DEATHS",   28, 1, "all");
	addStatColumn("assists",  &"ZPAM_MENU_SCOREBOARD_ASSISTS",  28, 2, "team");
	addStatColumn("hits",     &"ZPAM_MENU_SCOREBOARD_HITS",     30, 1, "team");
	addStatColumn("grenades", &"ZPAM_MENU_SCOREBOARD_GRENADES", 30, 2, "team");
	scoreboardSetSort("score desc, kills desc, deaths asc");
	scoreboardSetTeamOrder("score");
	scoreboardSetWidth(382);	// as the original
}

// Deathmatch: the score of the game is the kills, so no score; the longest series of kills without a death
defineDM()
{
	addStatColumn("kills",    &"ZPAM_MENU_SCOREBOARD_KILLS",    34, 1, "all");
	addStatColumn("deaths",   &"ZPAM_MENU_SCOREBOARD_DEATHS",   34, 1, "all");
	addStatColumn("series",   &"ZPAM_MENU_SCOREBOARD_SERIES",   34, 1, "all");
	scoreboardSetSort("kills desc, deaths asc, series desc");
	scoreboardSetTeamOrder("score");
	scoreboardSetWidth(382);	// as the original
}

// TDM: the score of the game is the kills (minus the team kills), so no score
defineTDM()
{
	addStatColumn("kills",    &"ZPAM_MENU_SCOREBOARD_KILLS",    34, 1, "all");
	addStatColumn("deaths",   &"ZPAM_MENU_SCOREBOARD_DEATHS",   34, 1, "all");
	scoreboardSetSort("kills desc, deaths asc");
	scoreboardSetTeamOrder("score");
	scoreboardSetWidth(382);	// as the original
}

// CTF: the score of the game (kills, captured and returned flags), the flags of the statistics
defineCTF()
{
	// The empty place and the icons 54, the statistics 182, the ping 28 = 264 (at most 286): the headings of the flags are long
	addStatColumn("score",          &"ZPAM_MENU_SCOREBOARD_SCORE",          30, 1, "all");
	addStatColumn("kills",          &"ZPAM_MENU_SCOREBOARD_KILLS",          28, 2, "all");
	addStatColumn("deaths",         &"ZPAM_MENU_SCOREBOARD_DEATHS",         28, 1, "all");
	addStatColumn("flags_taken",    &"ZPAM_MENU_SCOREBOARD_FLAGS_TAKEN",    44, 2, "all");
	addStatColumn("flags_returned", &"ZPAM_MENU_SCOREBOARD_FLAGS_RETURNED", 52, 1, "all");
	scoreboardSetSort("score desc, kills desc, deaths asc");
	scoreboardSetTeamOrder("score");
	scoreboardSetWidth(382);	// as the original
}

// HQ, HTF: the score of the game (kills and the objective), the kills of the statistics, everywhere
defineTimeBased()
{
	addStatColumn("score",    &"ZPAM_MENU_SCOREBOARD_SCORE",    34, 1, "all");
	addStatColumn("kills",    &"ZPAM_MENU_SCOREBOARD_KILLS",    34, 1, "all");
	addStatColumn("deaths",   &"ZPAM_MENU_SCOREBOARD_DEATHS",   34, 1, "all");
	scoreboardSetSort("score desc, kills desc, deaths asc");
	scoreboardSetTeamOrder("score");
	scoreboardSetWidth(382);	// as the original
}

// Strat: practice without statistics
defineStrat()
{
	scoreboardSetSort("ping asc");
	scoreboardSetWidth(382);	// as the original
}

// The row with the played rounds (SD, RE)
defineProgress()
{
	// Rounds of a regular half: in overtime the cvar has the rounds of the overtime half
	if (!game["overtime_active"] || !isDefined(game["scoreboard_halfRounds"]))
		game["scoreboard_halfRounds"] = level.halfround;
	scoreboardShowProgress(game["scoreboard_halfRounds"]);

	// The first round of an overtime: the rules of the overtime are loaded now (game["overtime_score"] is new in every overtime)
	if (game["overtime_active"] && (!isDefined(game["scoreboard_overtime"]) || game["scoreboard_overtime"] != game["overtime_score"]))
	{
		game["scoreboard_overtime"] = game["overtime_score"];
		scoreboardAddProgress("overtime", level.halfround);
	}
}

// Items of a player clicked in the scoreboard. {name} is the value of the column of the clicked player.
defineContextMenu()
{
	contextMenuReset();

	// The name in the game and in the match system (shown when a match is active, updateMatchMenu)
	addInfoItem("name", "{name}");
	level.scoreboard_matchNameItem = addInfoItem("match_name", "{match_name}");
	contextMenuAddItem("scoreboard_player", "-");

	level.scoreboard_matchItem = contextMenuAddItem("scoreboard_player", "match");
	level.scoreboard_matchItem.text = &"ZPAM_SCOREBOARD_MATCH_INFO";
	addInfoItem("match/name",   &"ZPAM_SCOREBOARD_MATCH_NAME");
	addInfoItem("match/team",   &"ZPAM_SCOREBOARD_MATCH_TEAM");
	addInfoItem("match/side",   &"ZPAM_SCOREBOARD_MATCH_SIDE");
	addInfoItem("match/status", "{match_color}{match_status}");
	updateMatchMenu();

	// Marks of the enemies: 1 = sniper, 2 = shotgun (also in the list of enemies, _players_left.gsc); hidden on the
	// players without a side (setTeam)
	level.scoreboard_markItems = level.scoreboard_teams && !game["is_public_mode"];
	if (level.scoreboard_markItems)
	{
		item = contextMenuAddItem("scoreboard_player", "sniper");
		item.text = &"ZPAM_SCOREBOARD_MARK_SNIPER";
		item.icon = "^1zpam_icon_sniper";
		item.who = "enemy";

		item = contextMenuAddItem("scoreboard_player", "shotgun");
		item.text = &"ZPAM_SCOREBOARD_MARK_SHOTGUN";
		item.icon = "^4zpam_icon_shotgun";
		item.who = "enemy";
	}

	// Players logged in to RCON (updateRconMenu)
	contextMenuAddItem("scoreboard_player", "-");
	item = contextMenuAddItem("scoreboard_player", "rcon");
	item.text = &"ZPAM_SCOREBOARD_RCON";
	item.state = "hidden";
	item = contextMenuAddItem("scoreboard_player", "rcon/kick");
	item.text = &"ZPAM_SCOREBOARD_KICK";
	item = contextMenuAddItem("scoreboard_player", "rcon/ban");
	item.text = &"ZPAM_SCOREBOARD_BAN";

	scoreboardSetContextMenu("scoreboard_player");
}

addInfoItem(path, text)
{
	item = contextMenuAddItem("scoreboard_player", path);
	item.text = text;
	item.state = "info";
	return item;
}

// The items of the match system only when a match is active (the state of an item can be changed at any time)
updateMatchMenu()
{
	if (!isDefined(level.scoreboard_matchItem))
		return;
	if (matchIsActivated())
	{
		level.scoreboard_matchItem.state = "enabled";
		level.scoreboard_matchNameItem.state = "info";
	}
	else
	{
		level.scoreboard_matchItem.state = "hidden";
		level.scoreboard_matchNameItem.state = "hidden";
	}
}


onConnected()
{
	// The scoreboard in the menus (ESC, team, streamer)
	self setClientCvar2("ui_scoreboard_show", "1");

	// Heading of the scoreboard in the streamer menu: the gametype and the map
	self setClientCvarIfChanged("ui_scoreboard_title", getGametypeTitle());
	self setClientCvarIfChanged("ui_scoreboard_map", maps\mp\gametypes\_matchinfo::GetMapName(level.mapname));

	// Scoreboard of streamers (TAB) - hidden on a new map
	if (!isDefined(self.pers["scoreboard_streamerVisible"]))
		self streamerScoreboardShow(false);

	// The values of the last round (the statistics are set by _player_stat.gsc)
	self updateValues();
	self updateMark();
	self updateMatch();
	self updateRconMenu();
	self updateTeam();

	// The marks on the players without a side that are already here (setTeam sets them only for the players then)
	players = getentarray("player", "classname");
	for (i = 0; i < players.size; i++)
		self setMarkItemsOn(players[i]);
}

onConnectedAll()
{
	// After map_restart every player that left has a row again, now it is known who is back
	level.scoreboard_leftRowsReady = true;
	updateLeftRows();
}


// The localized name of the gametype for a menu item with a dvar (as in its server info menu)
getGametypeTitle()
{
	switch(level.gametype)
	{
		case "sd":		return "@MPUI_SEARCH_AND_DESTROY";
		case "dm":		return "@MPUI_DEATHMATCH";
		case "tdm":		return "@MPUI_TEAM_DEATHMATCH";
		case "ctf":		return "@MPUI_CAPTURE_THE_FLAG";
		case "hq":		return "@MPUI_HEADQUARTERS";
		case "htf":		return "@ZPAM_GAMETYPE_HTF";
		case "re":		return "@ZPAM_GAMETYPE_RE";
		case "strat":	return "@ZPAM_GAMETYPE_STRAT";
	}
	return "";
}


/*
Values of the columns
*/
// The value of the column of the player, also in its copy for TAB (defineTab). color, visibility, size: of an icon, optional.
setColumn(name, value, color, visibility, size)
{
	if (isDefined(level.sb) && isDefined(level.sb[name]))
		self scoreboardSetColumnValue(level.sb[name], value, color, visibility, size);
	if (isDefined(level.sbTab) && isDefined(level.sbTab[name]))
		self scoreboardSetColumnValue(level.sbTab[name], value, color, visibility, size);
}

// The value of the column of a row of the script (a player that left), also in its copy for TAB
setRowColumn(row, name, value)
{
	scoreboardSetRowValue(row, level.sb[name], value);
	if (isDefined(level.sbTab[name]))
		scoreboardSetRowValue(row, level.sbTab[name], value);
}

// The values that are variables of the game: the status icon (written in many places), the score and deaths of the
// time based gametypes. Every player has a value of the status, so he is in the table (also in strat without statistics).
// CoD2x sends the table only when something has changed.
updateTable()
{
	level endon("intermission");

	for(;;)
	{
		players = getentarray("player", "classname");
		for(i = 0; i < players.size; i++)
			players[i] updateValues();

		updateLeftRows();

		wait level.fps_multiplier * 0.25;
	}
}

updateValues()
{
	// The ready-up has its own column
	statusicon = "";
	readyup = undefined;
	if (isDefined(self.statusicon))
		statusicon = self.statusicon;
	if (statusicon == "party_ready" || statusicon == "party_notready")
	{
		readyup = statusicon;
		statusicon = "";
		if (isDefined(self.pers["team"]) && self.pers["team"] == "streamer")
			statusicon = "compassping_enemyfiring";		// the recording icon of the streamer (the gametypes) stays
	}
	// End of the map (also the saved scoreboard, saveSnapshot): no icons of the players, the table is clear
	intermission = game["state"] == "intermission";
	if (intermission)
	{
		statusicon = "";
		readyup = undefined;
	}
	// The teammates see the arrow of the compass in the player color, smaller than the other icons, also beside the status
	// icon (dead, ...); the enemies, the spectators and the streamers see an empty cell (CoD2x does not send them the color);
	// a player without a side has no arrow
	if (level.scoreboard_teams)
	{
		color = self getPlayerColor();
		playing = isDefined(self.pers["team"]) && (self.pers["team"] == "allies" || self.pers["team"] == "axis");
		if (isDefined(color) && playing && !intermission)
			self setColumn("color", "compass_friendly_w", color, "team");	// the image of CoD2x, not precached; the 9 of the column
		else
			self setColumn("color", undefined);
	}
	self setColumn("status", statusicon);
	self setColumn("readyup", readyup);

	if (!level.scoreboard_progress && level.gametype != "strat")
	{
		if (self isStreamer())
		{
			self setColumn("score", undefined);
			self setColumn("deaths", undefined);
		}
		else
		{
			self setColumn("score", self.score);
			self setColumn("deaths", self.deaths);
		}
	}
}

/*
The statistics of the player, by the index in game["playerstats"] (_player_stat.gsc).
Called when the player connects (also after map_restart) and when a statistic changes.
*/
updateStats(dataId)
{
	// He is connected: when he leaves, his row will be there again (clearProgress)
	game["playerstats"][dataId]["scoreboard_noLeftRow"] = undefined;

	stats = game["playerstats"][dataId];
	if (level.gametype == "strat")
		return;

	streamer = self isStreamer();
	for (i = 0; i < level.sbStats.size; i++)
	{
		if (isGameValue(level.sbStats[i]))
			continue;	// updateValues
		value = undefined;
		if (!streamer)
			value = getStatsValue(stats, level.sbStats[i]);
		self setColumn(level.sbStats[i], value);
	}
}

// The time based gametypes have the score and the deaths of the game (self.score, self.deaths), the other columns are
// the statistics
isGameValue(name)
{
	return !level.scoreboard_progress && (name == "score" || name == "deaths");
}

// Value of a column of the statistics: the statistic of the same name, the hits are the damage
getStatsValue(stats, name)
{
	if (name != "hits")
		return stats[name];

	color = "";
	if (stats["damage"] >= 500) color = "^3";  // yellow
	if (stats["damage"] >= 1000) color = "^1"; // red
	return color + format_fractional(stats["damage"] / 100, 1, 1);
}


/*
The player in the match system: called by generateMatchDescription() (_matchinfo.gsc) for every player, and after
map_restart from pers. inMatch: true = a player of the match, false = he is not in it, undefined = the last state.
Without an active match the columns are empty, so they are not there.
*/
updateMatch(inMatch)
{
	if (isDefined(inMatch))
		self.pers["scoreboard_inMatch"] = inMatch;

	updateMatchMenu();
	self updatePlayerColor();

	if (!matchIsActivated() || !isDefined(self.pers["scoreboard_inMatch"]) || !isDefined(self.pers["matchinfo_status"]))
	{
		self setColumn("match_problem", undefined);
		self setColumn("match_name", undefined);
		self setColumn("match_team", undefined);
		self setColumn("match_side", undefined);
		self setColumn("match_color", undefined);
		self setColumn("match_status", undefined);
		return;
	}

	// An icon only when something is wrong (a streamer does not play, he is no problem of the match)
	color = self.pers["matchinfo_color"];
	icon = undefined;
	if (isDefined(self.pers["team"]) && self.pers["team"] == "streamer")
		color = "";
	switch (color)
	{
		case "^1": icon = "^1zpam_icon_match_error"; break;		// wrong side, team or nick
		case "^3": icon = "^3zpam_icon_match_unknown"; break;	// not in the match
		case "^5": icon = "^3zpam_icon_match_noside"; break;	// he has not joined a side yet (a warning triangle, unjoined)
	}
	if (game["state"] == "intermission")
		icon = undefined;		// the end of the map has no icons of the players (updateValues)
	self setColumn("match_problem", icon);

	if (self.pers["scoreboard_inMatch"])
	{
		self setColumn("match_name", self matchPlayerGetData("name"));
		self setColumn("match_team", self matchPlayerGetData("team_name"));
	}
	else
	{
		self setColumn("match_name", "-");
		self setColumn("match_team", "-");
	}
	self setColumn("match_side", maps\mp\gametypes\_matchinfo::teamText(self.pers["team"]));
	self setColumn("match_color", color);
	self setColumn("match_status", self.pers["matchinfo_status"]);	// &"KEY" or localizedMessage(): never join it with a string
}


/*
The player color (CoD2x: the name over the head and the arrow on the compass of the mates, the own arrow in the middle of
the compass; the column color, updateValues): a player of the match has the color of his position in his match team,
the others none (the color of the team). The mates have different colors: when the players of both match teams are on
one side (a wrong side), the ones on the side of their match team keep their colors, the others get a free color of the
palette (updatePlayerColors). CoD2x forgets it on a new map.
*/
updatePlayerColor()
{
	index = -1;
	uuid = "";
	team = "";
	if (matchIsActivated())
	{
		uuid = self matchPlayerGetData("uuid");
		team = self matchPlayerGetData("team");		// team1 / team2 / ""
	}
	if (uuid != "" && (team == "team1" || team == "team2"))
	{
		uuids = matchGetData(team + "_player_uuids");
		for (i = 0; i < uuids.size; i++)
		{
			if (uuids[i] == uuid)
			{
				index = i;
				break;
			}
		}
	}

	self.scoreboard_matchColorIndex = index;

	updatePlayerColors();
}

// The colors of all players: the color of the position in the match team, unless a mate on the same side has it
updatePlayerColors()
{
	players = getentarray("player", "classname");
	used = [];		// used[side][index] = true
	used["allies"] = [];
	used["axis"] = [];

	// First the players on the side of their match team (no error of the match), then the others
	for (pass = 0; pass < 2; pass++)
	{
		for (i = 0; i < players.size; i++)
		{
			player = players[i];
			if (!isDefined(player.scoreboard_matchColorIndex))
				continue;	// updatePlayerColor has not been called for him yet
			wrongSide = isDefined(player.pers["matchinfo_color"]) && player.pers["matchinfo_color"] == "^1";
			if (wrongSide != (pass == 1))
				continue;

			index = player.scoreboard_matchColorIndex;
			side = player.pers["team"];
			if (index >= 0 && isDefined(side) && isDefined(used[side]))
			{
				if (isDefined(used[side][index]))
				{
					// A mate has the color: the first free color of the palette, none when all are used
					index = -1;
					for (j = 0; isDefined(getPaletteColor(j)); j++)
					{
						if (!isDefined(used[side][j]))
						{
							index = j;
							break;
						}
					}
				}
				if (index >= 0)
					used[side][index] = true;
			}
			player setColorIndex(index);
		}
	}
}

setColorIndex(index)
{
	if (isDefined(self.scoreboard_colorIndex) && self.scoreboard_colorIndex == index)
		return;
	self.scoreboard_colorIndex = index;

	self setPlayerColor(getPaletteColor(index));
	self updateValues();
}

// Colors of the positions in a match team, the most distinct first (a team has usually 5 players), then for the
// substitutes; undefined = none
getPaletteColor(index)
{
	switch (index)
	{
		case 0: return (1.00, 0.10, 0.20);	// red
		case 1: return (0.20, 0.90, 0.20);	// green
		case 2: return (0.20, 0.50, 1.00);	// blue
		case 3: return (1.00, 1.00, 0.30);	// yellow
		case 4: return (0.90, 0.45, 0.00);	// orange
		case 5: return (0.75, 0.35, 1.00);	// purple
		case 6: return (1.00, 0.55, 0.80);	// pink
		case 7: return (0.20, 0.95, 0.95);	// cyan
		case 8: return (1.00, 1.00, 1.00);	// white
		case 9: return (0.60, 0.40, 0.20);	// brown
	}
	return undefined;
}


/*
Team names of the match info, undefined = the name of the game.
Called at the round start and by the match info when the names may change (global, not per player).
*/
updateTeamNames()
{
	if (!level.scoreboard_teams)
		return;

	teams[0] = "allies";
	teams[1] = "axis";
	for (i = 0; i < teams.size; i++)
	{
		team = teams[i];

		name = "";
		if (game["scr_matchinfo"] == 1 || game["scr_matchinfo"] == 2)
			name = maps\mp\gametypes\_matchinfo::getMatchTeamName(team);

		// Set only when changed (the definition is new in every round, the cache too)
		if (isDefined(level.scoreboard_teamNames[team]) && level.scoreboard_teamNames[team] == name)
			continue;
		level.scoreboard_teamNames[team] = name;

		// Matchinfo without team names, game["match_teamX_name"] is in English. undefined = the heading of the game.
		heading = undefined;
		if (name != "")
		{
			heading = name;
			if (game["scr_matchinfo"] == 1 && name == game["match_team1_name"])
				heading = &"ZPAM_MATCHINFO_TEAM_1";
			else if (game["scr_matchinfo"] == 1 && name == game["match_team2_name"])
				heading = &"ZPAM_MATCHINFO_TEAM_2";
		}
		teamsGet(team).heading = heading;
	}
}


/*
The team of the player in the scoreboard (defineTeams): the streamers (spectators in the game), the players without the
mod (spectators outside the map, _force_download.gsc), the players without a team (team gametypes), else the team of the
game. The players that are connecting are
in the team "connecting" until they are in the game (onConnected). The team of CoD2x is forgotten in map_restart, so it
is set again on connect.
*/
onConnecting(firstTime)
{
	// Only the first time on the map: after map_restart the players are back within a moment
	if (firstTime)
		self setTeam("connecting");
}

onJoinedTeam(teamName)
{
	self updateTeam();
}

// Called also by _force_download.gsc when the mod is not downloaded
updateTeam()
{
	team = undefined;	// the team of the game
	if (isDefined(self.pers["team"]) && self.pers["team"] == "streamer")
		team = "streamer";
	else if (isDefined(self.pers["downloadDisableResponse"]) && self maps\mp\gametypes\_force_download::modIsNotDownloadedForSure())
		team = "nomod";
	else if (level.scoreboard_teams && (!isDefined(self.pers["team"]) || self.pers["team"] == "none"))
		team = "noteam";
	self setTeam(team);

	// A streamer has no values of the statistics, the values are there again when he plays
	dataId = maps\mp\gametypes\_player_stat::findData(self.name, self getEntityNumber(), self getHWID());
	if (dataId >= 0 && game["playerstats"][dataId]["isConnected"])
		self updateStats(dataId);
	self updateValues();
}

// A streamer does not play: only his ping is in the table
isStreamer()
{
	return isDefined(self.pers["team"]) && self.pers["team"] == "streamer";
}

// The teams connecting, nomod and noteam do not see all (seesAll would show them the hidden values), so for CoD2x their
// players are enemies of the players of both sides: the marks of an enemy are hidden on them for every player
setTeam(team)
{
	self teamsSetTeam(team);

	hidden = isDefined(team) && (team == "connecting" || team == "nomod" || team == "noteam");
	if (isDefined(self.scoreboard_marksHidden) && self.scoreboard_marksHidden == hidden)
		return;		// the states of the players are set (new players set them in onConnected)
	self.scoreboard_marksHidden = hidden;

	players = getentarray("player", "classname");
	for (i = 0; i < players.size; i++)
		players[i] setMarkItemsOn(self);
}

// The marks in the context menu of the player when he clicks the target (also on himself, there CoD2x shows no enemy item)
setMarkItemsOn(target)
{
	if (!level.scoreboard_markItems)
		return;
	state = undefined;	// as the item: on the enemies
	if (isDefined(target.scoreboard_marksHidden) && target.scoreboard_marksHidden)
		state = "hidden";
	self contextMenuSetState("scoreboard_player", "sniper", state, target);
	self contextMenuSetState("scoreboard_player", "shotgun", state, target);
}


/*
The match info under the players and the rows of the players of the match that are not connected. Called by
generateMatchDescription() (_matchinfo.gsc) and at the round start (CoD2x forgets the footer and the rows then).
*/
updateMatchInfo()
{
	if (!isDefined(level.sb) || !isDefined(level.match_description))
		return;		// before the definition, define() calls it

	lines = [];
	if (level.match_description != "")
	{
		// Match: BO1, 5v5, Toujane, Burgundy
		details = maps\mp\gametypes\_matchinfo::joinText(level.match_description_format, level.match_description_maps);
		if (level.match_description_noPlayerLimit)
			lines[lines.size] = localizedMessage(&"ZPAM_SCOREBOARD_MATCH_NO_LIMIT", details);
		else
			lines[lines.size] = localizedMessage(&"ZPAM_SCOREBOARD_MATCH", details);

		// The id of the match: the match of a demo can be found by it
		matchId = maps\mp\gametypes\_log::getMatchId();
		if (matchId != "")
			lines[lines.size] = localizedMessage(&"ZPAM_SCOREBOARD_MATCH_ID", matchId);

		// Only the info of the match: the problems of the players are their icons (column match_problem), the missing
		// players are the group "missing" (updateMissingRows), what stops the ready-up is in its HUD (_readyup.gsc)
	}

	// In the menus and at the end of the map, TAB stays simple as the original
	if (lines.size > 0)
	{
		footer = scoreboardSetFooter("match", localizedList(lines));
		footer.showTab = false;
	}
	else
		scoreboardSetFooter("match", undefined);

	updateMissingRows();
}

// The players of the match that are not connected: a row of the group "missing" for each match team, with the name of the
// team and the names of the players in the match system (none at the end of the map, the players leave then)
updateMissingRows()
{
	missing = level.match_notConnectedPlayers;
	if (game["state"] == "intermission")
		missing = [];

	// The names of the missing players by the match team (1, 2)
	names = [];
	for (i = 0; i < missing.size; i++)
	{
		team = missing[i]["team"];
		if (!isDefined(names[team]))
			names[team] = "";
		else
			names[team] += ", ";
		names[team] += removeColorsFromString(missing[i]["name"]);
	}

	// A row of a team: "Team A - ^1eyza, Player 2" (the names in red, they stop the ready-up)
	texts = [];
	signature = "";
	for (team = 1; team <= 2; team++)
	{
		if (!isDefined(names[team]))
			continue;
		text = "^1" + names[team];
		if (game["scr_matchinfo"] == 2)
			text = removeColorsFromString(game["match_team" + team + "_name"]) + " - " + text;
		texts[texts.size] = text;
		signature += text + "\n";
	}

	// The rows are made again only when something has changed
	if (signature == level.scoreboard_missingSignature)
		return;
	level.scoreboard_missingSignature = signature;

	for (i = 0; i < level.scoreboard_missingRows.size; i++)
		scoreboardRemoveRow(level.scoreboard_missingRows[i]);
	level.scoreboard_missingRows = [];

	for (i = 0; i < texts.size; i++)
	{
		row = scoreboardAddRow("missing");
		scoreboardSetRowValue(row, level.sb["name"], texts[i]);	// CoD2x fills in nothing in these rows
		level.scoreboard_missingRows[i] = row;
	}
}


/*
Rows of the players that left (not in public mode, there the statistics are deleted after a few seconds):
every entry of game["playerstats"] that is not deleted and not connected has a red row with its last values.
CoD2x removes the row of a player when he leaves and forgets the rows of the script in map_restart.
*/
onDisconnect()
{
	// The last values of the game that are not in the statistics (time based gametypes)
	dataId = self maps\mp\gametypes\_player_stat::getStatId();
	if (dataId >= 0 && self maps\mp\gametypes\_player_stat::isOwnStats(dataId))
	{
		game["playerstats"][dataId]["game_score"] = self.score;
		game["playerstats"][dataId]["game_deaths"] = self.deaths;
	}

	// _player_stat.gsc marks him as unconnected now - or not, when the old 999 connection of a reconnected player timed out
	level thread updateLeftRowsSoon();
}

updateLeftRowsSoon()
{
	waittillframeend;
	updateLeftRows();
}

// Adds and removes the rows by the entries of the statistics
updateLeftRows()
{
	// After map_restart every entry is unconnected until its player connects. At the end of the map the rows stay as
	// they are: the players of the match leave then, they would all become red rows.
	if (!level.scoreboard_leftRowsReady || !isDefined(level.sb) || game["state"] == "intermission")
		return;

	for (i = 0; i < game["playerstats"].size; i++)
	{
		stats = game["playerstats"][i];
		team = getLeftRowTeam(stats);
		hasRow = isDefined(team) && !game["is_public_mode"] && !stats["deleted"] && !stats["isConnected"] && !isDefined(stats["scoreboard_noLeftRow"]);

		row = level.scoreboard_leftRows[i];
		if (isDefined(row) && !hasRow)
		{
			scoreboardRemoveRow(row);
			level.scoreboard_leftRows[i] = undefined;
		}
		else if (!isDefined(row) && hasRow)
			level.scoreboard_leftRows[i] = addLeftRow(stats, team);
		else if (isDefined(row) && row.team != team)
			row.team = team;		// halftime
	}
}

// End of the map: the rows of the players that left are only red, without the icon
clearLeftRowIcons()
{
	if (!isDefined(level.sb))
		return;
	for (i = 0; i < game["playerstats"].size; i++)
	{
		row = level.scoreboard_leftRows[i];
		if (isDefined(row))
			scoreboardSetRowValue(row, level.sb["status"], undefined);
	}
}

// Team of the row, undefined = no row (spectators, streamers)
getLeftRowTeam(stats)
{
	if (stats["team"] != "allies" && stats["team"] != "axis" && stats["team"] != "none")
		return undefined;
	if (!level.scoreboard_teams)
		return "none";		// DM, strat: the players are in no team
	if (stats["team"] == "none")
		return undefined;
	return stats["team"];
}

addLeftRow(stats, team)
{
	row = scoreboardAddRow(team);
	row.team = team;
	scoreboardSetRowBackground(row, level.sbLeftBackground, (1, 0.2, 0.2));

	// CoD2x fills in nothing in these rows, also not the name
	scoreboardSetRowValue(row, level.sb["name"], stats["name"]);
	scoreboardSetRowValue(row, level.sb["status"], "scoreboard_disconnected");
	for (i = 0; i < level.sbStats.size; i++)
	{
		name = level.sbStats[i];
		value = undefined;
		if (!isGameValue(name))
			value = getStatsValue(stats, name);
		else if (name == "score")
			value = stats["game_score"];	// the score and deaths of the game, onDisconnect
		else if (name == "deaths")
			value = stats["game_deaths"];
		setRowColumn(row, name, value);
	}
	return row;
}


/*
Progress of the match, the row with the played rounds (SD, RE)
*/
addProgressWinner(roundwinner, reason)
{
	if (!level.scoreboard_progress)
		return;

	icon = undefined;
	if (reason == "bomb_exploded")
		icon = "scoreboard_bomb";
	else if (reason == "bomb_defused")
		icon = "scoreboard_defuse";

	if (roundwinner == "allies" || roundwinner == "axis")
		scoreboardAddProgress("win", roundwinner, icon);
	else
		scoreboardAddProgress("win", "draw", icon);
}

addProgressHalftime()
{
	if (!level.scoreboard_progress)
		return;
	scoreboardAddProgress("halftime");
}

addProgressTimeout(team)
{
	if (!level.scoreboard_progress)
		return;
	if (team == "allies" || team == "axis")
		scoreboardAddProgress("timeout", team, "scoreboard_timeout");
}

// The match starts from zero, game[] is kept (end of the first ready-up, after bash). Removes also the rows of the
// players that left (until they come back and leave again).
clearProgress()
{
	scoreboardClearProgress();

	for (i = 0; i < game["playerstats"].size; i++)
	{
		if (!game["playerstats"][i]["deleted"] && !game["playerstats"][i]["isConnected"])
			game["playerstats"][i]["scoreboard_noLeftRow"] = true;
	}
	updateLeftRows();
}


/*
Marks of the enemies - the icon in the column "mark", shown to the enemies of the player
*/
updateMark()
{
	icon = undefined;
	color = undefined;
	if (game["state"] != "intermission" && isDefined(self.pers["scoreboard_mark"]))
	{
		if (self.pers["scoreboard_mark"] == 1)
		{
			icon = "zpam_icon_sniper";
			color = (1, 0, 0);		// red
		}
		else if (self.pers["scoreboard_mark"] == 2)
		{
			icon = "zpam_icon_shotgun";
			color = (0.2, 0.2, 1);	// blue, a bit lighter than ^4
		}
	}
	// Only for his enemies: the streamers and the spectators following nobody do not see the marks.
	// The icons have the 9 of the column, as the arrows.
	if (isDefined(icon))
		self setColumn("mark", icon, color, "enemy");
	else
		self setColumn("mark", undefined);
}

// The items of an admin: the states of the context menu do not survive map_restart, they are set again on connect
updateRconMenu()
{
	if (isDefined(self.pers["rcon_logged_in"]) && self.pers["rcon_logged_in"])
		self contextMenuSetState("scoreboard_player", "rcon", "enabled");
}

/*
Called when command scriptmenuresponse is executed on client side
self is player that called scriptmenuresponse
Return true to indicate that menu response was handled in this function
*/
onMenuResponse(menu, response)
{
	// An item of the context menu of a player clicked in a menu with the scoreboard: "contextmenu:scoreboard_player:<item>:<entity number>"
	// The menu is -1 when the scoreboard is in a submenu (ESC menu), the response is recognized by itself
	if (!startsWith(response, "contextmenu:"))
		return;

	// The client can send any response: the states only decide what is shown
	parts = strTok(response, ":");
	if (parts.size != 4 || parts[1] != "scoreboard_player" || !isDigitalNumber(parts[3]))
		return true;

	clickedPlayer = undefined;
	number = int(parts[3]);
	players = getentarray("player", "classname");
	for (i = 0; i < players.size; i++)
	{
		if (players[i] getEntityNumber() == number)
		{
			clickedPlayer = players[i];
			break;
		}
	}

	switch (parts[2])
	{
		case "sniper":		self markPlayer(clickedPlayer, 1); break;
		case "shotgun":		self markPlayer(clickedPlayer, 2); break;
		case "rcon/kick":	self kickPlayer(clickedPlayer, false); break;
		case "rcon/ban":	self kickPlayer(clickedPlayer, true); break;
	}

	return true;
}

// The same mark again removes it; a team has only one sniper and one shotgun, the mark is moved from his teammate
markPlayer(clickedPlayer, mark)
{
	if (!self canMark(clickedPlayer))
		return;

	if (isDefined(clickedPlayer.pers["scoreboard_mark"]) && clickedPlayer.pers["scoreboard_mark"] == mark)
		clickedPlayer.pers["scoreboard_mark"] = undefined;
	else
	{
		players = getentarray("player", "classname");
		for (i = 0; i < players.size; i++)
		{
			player = players[i];
			if (player != clickedPlayer && isDefined(player.pers["team"]) && player.pers["team"] == clickedPlayer.pers["team"] &&
				isDefined(player.pers["scoreboard_mark"]) && player.pers["scoreboard_mark"] == mark)
			{
				player.pers["scoreboard_mark"] = undefined;
				player updateMark();
			}
		}
		clickedPlayer.pers["scoreboard_mark"] = mark;
	}

	clickedPlayer updateMark();

	self thread updateEnemyListsOfTeam();
}

// Kick by a player logged in to RCON: with the reason (no ban), or without it with the temporary ban of the game (sv_kickBanTime)
kickPlayer(clickedPlayer, ban)
{
	if (!isDefined(self.pers["rcon_logged_in"]) || !self.pers["rcon_logged_in"] || !isDefined(clickedPlayer) || !isPlayer(clickedPlayer) || clickedPlayer == self)
		return;

	number = clickedPlayer getEntityNumber();
	if (ban)
	{
		logPrint("SB_BAN;" + clickedPlayer.name + ";" + self.name + "\n");
		kick(number);
	}
	else
	{
		logPrint("SB_KICK;" + clickedPlayer.name + ";" + self.name + "\n");
		kick(number, &"ZPAM_SCOREBOARD_KICKED", self.name);
	}
}

// The list of enemies (with the marks) of me and my teammates
updateEnemyListsOfTeam()
{
	self endon("disconnect");

	frames = 1;
	players = getentarray("player", "classname");
	for(i = 0; i < players.size; i++)
	{
		player = players[i];
		if (!isDefined(player) || player.pers["team"] != self.pers["team"])
			continue;

		wait level.frame * frames; // the cvars of the players are set in different frames
		frames++;

		if (isDefined(player)) // he may disconnect during the wait
			player thread maps\mp\gametypes\_players_left::updateEnemyList();
	}
}

// Only a player of a team marks a player of the other team, not at the end of the map
canMark(player)
{
	return level.scoreboard_teams && !game["is_public_mode"] && game["state"] != "intermission" &&
		isDefined(player) && isPlayer(player) &&
		self.pers["team"] != player.pers["team"] &&
		(self.pers["team"] == "allies" || self.pers["team"] == "axis") &&
		(player.pers["team"] == "allies" || player.pers["team"] == "axis");
}


/*
End of the map: the game shows the scoreboard itself. self is the player spawned into the intermission.
*/
onIntermission()
{
	// No icons of the players at the end of the map: the mark, the status, the ready-up, the match problem
	self updateMark();
	self updateValues();
	self updateMatch();
	clearLeftRowIcons();

	if (!level.scoreboard_bestPlayersSet)
	{
		level.scoreboard_bestPlayersSet = true;
		addBestPlayers();
		updateMatchInfo();		// without the missing players
	}
}

// The best players, rows of the team "best": top player, bomb expert (SD: 4 plants + defuses), grenade expert (SD, RE: 4 grenades)
addBestPlayers()
{
	leading = "allies";
	if (getTeamScore("axis") > getTeamScore("allies"))
		leading = "axis";

	best = undefined;
	bomb = undefined;
	grenade = undefined;
	played = 0;
	teamSize["allies"] = 0;
	teamSize["axis"] = 0;

	for(i = 0; i < game["playerstats"].size; i++)
	{
		stats = game["playerstats"][i];
		if (stats["deleted"])
			continue;
		if (stats["team"] != "allies" && stats["team"] != "axis" && (level.scoreboard_teams || stats["team"] != "none"))
			continue;	// spectators, streamers (DM: the players are in no team or have the team of their model)
		played++;
		if (level.scoreboard_teams)
			teamSize[stats["team"]]++;

		// The order of the scoreboard, on a tie the player of the leading team
		if (!isDefined(best) || isBetterPlayer(stats, best, leading))
			best = stats;
		if (level.gametype == "sd" && stats["plants"] + stats["defuses"] >= 4 && (!isDefined(bomb) || stats["plants"] + stats["defuses"] > bomb["plants"] + bomb["defuses"]))
			bomb = stats;
		if (level.scoreboard_progress && stats["grenades"] >= 4 && (!isDefined(grenade) || stats["grenades"] > grenade["grenades"]))
			grenade = stats;
	}

	// Top player only if both teams played (DM: at least 2 players)
	if (level.scoreboard_teams && (teamSize["allies"] == 0 || teamSize["axis"] == 0))
		best = undefined;
	if (!level.scoreboard_teams && played < 2)
		best = undefined;

	if (isDefined(best))	addBestPlayerRow(&"ZPAM_SCOREBOARD_TOP_PLAYER", best);
	if (isDefined(bomb))	addBestPlayerRow(&"ZPAM_SCOREBOARD_BOMB_EXPERT", bomb);
	if (isDefined(grenade))	addBestPlayerRow(&"ZPAM_SCOREBOARD_GRENADE_EXPERT", grenade);
}

// A row with only the text in the column of the name (CoD2x forgets the rows of the script in map_restart)
addBestPlayerRow(text, stats)
{
	row = scoreboardAddRow("best");
	scoreboardSetRowValue(row, level.sb["name"], localizedMessage(text, getStatsName(stats)));
}

isBetterPlayer(a, b, leading)
{
	if (getStatsScore(a) != getStatsScore(b)) return getStatsScore(a) > getStatsScore(b);
	if (a["kills"] != b["kills"]) return a["kills"] > b["kills"];
	if (a["deaths"] != b["deaths"]) return a["deaths"] < b["deaths"];
	return a["team"] == leading && b["team"] != leading;
}

// The score of the scoreboard: of the statistics (SD, RE), the kills (DM, TDM: no score), else the score of the game
// (kills and the objective)
getStatsScore(stats)
{
	if (level.scoreboard_progress)
		return stats["score"];
	if (!isDefined(level.sb["score"]))
		return stats["kills"];
	if (isPlayer(stats["player"]))
		return stats["player"].score;
	if (isDefined(stats["game_score"]))
		return stats["game_score"];
	return stats["kills"];
}

// Actual name with colors of a connected player
getStatsName(stats)
{
	if (isPlayer(stats["player"]))
		return stats["player"].name;
	return stats["name"];
}


/*
Scoreboards of the finished maps of a match, a button for each in the menus of the next maps (CoD2x)
*/
// The end of a map of a match (_end_of_map.gsc), after finishMap(): the scores, the statistics, the best players and the
// match info are final. The button: the map and the score, the first match team first (the teams swap the sides).
saveSnapshot()
{
	matchId = maps\mp\gametypes\_log::getMatchId();
	if (matchId == "")
		return;		// without the id a new match is not known (removeSnapshotsOfOtherMatch)

	// The last values (updateTable stops at the end of the map), without the icons of the players (onIntermission)
	players = getentarray("player", "classname");
	for (i = 0; i < players.size; i++)
	{
		players[i] updateMark();
		players[i] updateValues();
		players[i] updateMatch();
	}
	clearLeftRowIcons();

	label = maps\mp\gametypes\_matchinfo::GetMapName(level.mapname);
	if (isDigitalNumber(game["match_team1_score"]) && isDigitalNumber(game["match_team2_score"]))
		label += " " + game["match_team1_score"] + ":" + game["match_team2_score"];

	scoreboardSaveSnapshot("map" + matchGetData("finishedMapsCount"), label);	// finishMap() has counted this map
	setCvar("_scoreboard_match_id", matchId);
}

// The first start of a map: the scoreboards of another match are removed (the match ended, was canceled, a new one, no
// match). The id is in a cvar, game[] is new on every map. After a restart of the server both are empty.
removeSnapshotsOfOtherMatch()
{
	matchId = maps\mp\gametypes\_log::getMatchId();
	if (matchId == getCvar("_scoreboard_match_id"))
		return;
	scoreboardRemoveSnapshots();
	setCvar("_scoreboard_match_id", matchId);
}


/*
Scoreboard of streamers in their menu (TAB toggles it)
*/
streamerScoreboardShow(visible)
{
	self.pers["scoreboard_streamerVisible"] = visible;
	if (visible)
		self setClientCvarIfChanged("ui_scoreboard_visible", "1");
	else
		self setClientCvarIfChanged("ui_scoreboard_visible", "0");
}

streamerScoreboardToggle()
{
	self streamerScoreboardShow(!self.pers["scoreboard_streamerVisible"]);
}
