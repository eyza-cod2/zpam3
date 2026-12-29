#include maps\mp\gametypes\global\_global;

init()
{
	// HUD: Matchover
	if (game["firstInit"])
	{
		precacheString2("STRING_ALLIES_WIN", &"ZPAM_ALLIES_WIN");
		precacheString2("STRING_AXIS_WIN", &"ZPAM_AXIS_WIN");
		precacheString2("STRING_ITS_TIE", &"ZPAM_ITS_TIE");

		precacheString2("STRING_GOING_TO_SCOREBOARD", &"ZPAM_GOING_TO_SCOREBOARD");
	}
}


// Called at the end of the last round
Do_Map_End()
{
	HUD_Matchover();

	// Cancel timeout if called
	level maps\mp\gametypes\_timeout::Cancel();

	wait level.fps_multiplier * 2;

	// Wait for spectators in killcam
	level maps\mp\gametypes\_streamer::waitForSpectatorsInKillcam();

	maps\mp\gametypes\_mapvote::Initialize();


	game["state"] = "intermission";
	level notify("intermission");

	// Spawn each player into intermission
	players = getentarray("player", "classname");
	for(i = 0; i < players.size; i++)
	{
		player = players[i];

		player closeMenu();
		player closeInGameMenu();

		player [[level.spawnIntermission]]();
	}

	// Send final scoreboard
	if (matchIsActivated())  {
		maps\mp\gametypes\_matchinfo::finishMap();
	} 

	wait level.fps_multiplier * 6;

	// Overall stats of the map for stats applications
	maps\mp\gametypes\_log::logMapStats();

	logPrint("MatchEnd;\n");

    // Avoid map change if pam_mode is changing
	if (level.pam_mode_change)
		return;

	// Match-mode
	if (matchIsActivated())  {
		maps\mp\gametypes\_menu_scoreboard::saveSnapshot(); // the menus of the next maps show it by a button
		maps\mp\gametypes\_matchinfo::endMap();
	} 
	// Public mode
	else if (game["is_public_mode"])  {
		exitLevel(false); // load next map in map_rotation
	}
	// In match-mode just do fast_restart
	else {	
		map_restart(false); // fast_restart
	}
}

/*
     Allies win!
Going to ScoreBoard
*/
HUD_Matchover()
{
	x = -85;
	y = 240;

	// Its a TIE | Axis win! | Allies win!
	teamwin = addHUD(x, y, 1.2, (1,1,0), "center", "middle", "right");
	teamwin showHUDSmooth(.5);

	if (level.gametype != "dm")
	{
		if (game["allies_score"] == game["axis_score"])
			teamwin setText(game["STRING_ITS_TIE"]);
		else if (game["axis_score"] > game["allies_score"])
			teamwin setText(game["STRING_AXIS_WIN"]);
		else
			teamwin setText(game["STRING_ALLIES_WIN"]);
	}
	y += 20;

	// Going to scoreboard
	goingto = addHUD(x, y, 1.2, (1,1,0), "center", "middle", "right");
	goingto showHUDSmooth(.5);
	goingto setText(game["STRING_GOING_TO_SCOREBOARD"]);

}
