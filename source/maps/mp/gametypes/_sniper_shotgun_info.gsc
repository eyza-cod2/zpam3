#include maps\mp\gametypes\global\_global;

init()
{
	addEventListener("onConnected",             ::onConnected);
}

onConnected()
{
	if ((level.gametype != "sd" && level.gametype != "re") || level.in_readyup)
	{
		self setClientCvarIfChanged("ui_sniper_info", "");
		self setClientCvarIfChanged("ui_shotgun_info", "");
	}
}


// Called only in SD at start and end of the game
updateSniperShotgunHUD()
{
	wait level.frame; // wait untill all players are connected

	for(;;)
	{
		exit = !level.scr_sd_sniper_shotgun_info || (!level.in_strattime && !level.roundended);
		//exit = false;


		// Info texts (undefined = empty), see getInfo()
		allies_sniper = undefined;
		axis_sniper = undefined;
		allies_shotgun = undefined;
		axis_shotgun = undefined;

		players = getentarray("player", "classname");

		// Get allies sniper
		for(i = 0; i < players.size; i++)
		{
			player = players[i];

			if(isDefined(player.pers["weapon"]))
			{
				weapon1 = player getweaponslotweapon("primary");
			    	weapon2 = player getweaponslotweapon("primaryb");

				text = getInfo(player, weapon1, weapon2);


				if (maps\mp\gametypes\_weapons::isSniper(player.pers["weapon"]))
				{
					if (player.pers["team"] == "allies")
						allies_sniper = text;
					else if (player.pers["team"] == "axis")
						axis_sniper = text;
				}
				else if (maps\mp\gametypes\_weapons::isShotgun(player.pers["weapon"]))
				{
					if (player.pers["team"] == "allies")
						allies_shotgun = text;
					else if (player.pers["team"] == "axis")
						axis_shotgun = text;
				}
			}
		}



		for(i = 0; i < players.size; i++)
		{
			player = players[i];

			if (exit)
			{
				player setClientCvarIfChanged("ui_sniper_info", "");
				player setClientCvarIfChanged("ui_shotgun_info", "");
			}
			else
			{
				if (player.pers["team"] == "allies")
				{
					player setInfoCvar("ui_sniper_info", allies_sniper);
					player setInfoCvar("ui_shotgun_info", allies_shotgun);
				}
				else if (player.pers["team"] == "axis")
				{
					player setInfoCvar("ui_sniper_info", axis_sniper);
					player setInfoCvar("ui_shotgun_info", axis_shotgun);
				}
				else // leaved team
				{
					player setClientCvarIfChanged("ui_sniper_info", "");
					player setClientCvarIfChanged("ui_shotgun_info", "");
				}
			}
		}

		if (exit)
			return;

		wait level.fps_multiplier * 0.5;
	}
}


// Info text of a player: array with "text" (plain string or localized string), "params" (parameters of a localized string),
// "signature" (plain string that changes when the text changes)
getInfo(player, weapon1, weapon2)
{
	info = [];

	// Has the player two primary weapons (not a pistol in the second slot)
	twoPrimary = weapon2 != "none" && !maps\mp\gametypes\_weapons::isPistol(weapon2);

	if (player.sessionstate != "playing")
	{
		color = "@7";
		if (twoPrimary)
			color = "^2";
		info["text"] = removeColorsFromString(player.name) + "\n" + color + "-";
		return info;
	}

	weapon1Name = maps\mp\gametypes\_weapons::getWeaponName2(weapon1);
	if (twoPrimary)
		weapon2Name = maps\mp\gametypes\_weapons::getWeaponName2(weapon2);
	else
		weapon2Name = "-";

	// ZPAM_SNIPER_SHOTGUN_INFO = "&&1\n@7&&2 / &&3"
	if (twoPrimary)
		info["text"] = &"ZPAM_SNIPER_SHOTGUN_INFO_TWO_PRIMARY";
	else
		info["text"] = &"ZPAM_SNIPER_SHOTGUN_INFO";
	info["params"] = [];
	info["params"][0] = player;
	info["params"][1] = weapon1Name;
	info["params"][2] = weapon2Name;
	info["signature"] = player.name + ";" + twoPrimary + ";" + weapon1 + ";" + weapon2;

	return info;
}

setInfoCvar(cvar, info)
{
	if (!isDefined(info))
		self setClientCvarIfChanged(cvar, "");
	else if (!isDefined(info["params"]))
		self setClientCvarIfChanged(cvar, info["text"]);
	else
		self setClientCvarLocalizedIfChanged(cvar, info["signature"], info["text"], info["params"][0], info["params"][1], info["params"][2]);
}