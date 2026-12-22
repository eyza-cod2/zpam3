#include maps\mp\gametypes\global\_global;

init()
{
	addEventListener("onSpawned",  		::onSpawned);
	addEventListener("onCvarChanged", 	::onCvarChanged);



	if (!isDefined(level.warnings_visible))	// may be already defined if update() is called from another file
		level.warnings_visible = false;
	if (!isDefined(level.warnings_text))
		level.warnings_text = "";

	thread sv_cheats_update();

	// Make sure warnigs get hided every restart
	wait level.frame; // wait to check if update was called
	if (!level.warnings_visible)
		hide();
}

onSpawned()
{
	self setWarningsCvar();
}

sv_cheats_update()
{
	// If this is after fresh map restart, update the warning if showed becuase sv_cheats is set too late
	if (game["firstInit"])
	{
		wait level.fps_multiplier * 0.2;

		if (level.warnings_visible)
			update();
	}
}


// This function is called when cvar changes value.
// Is also called when cvar is registered
// Return true if cvar was handled here, otherwise false
onCvarChanged(cvar, value, isRegisterTime)
{
	// Server info update
	if (!isRegisterTime && !game["firstInit"] && !isDefined(game["cvars"][cvar]["inQuiet"]) && level.warnings_visible)
	{
		//iprintln("update_changedCvar " + cvar + " " + value);
		thread update();
	}
}




// Called from PAM_Header
update()
{
	//iprintln("update");

	if (game["is_public_mode"] || level.gametype == "strat" || (!level.in_readyup && level.gametype != "sd"))
	{
		hide();
		return;
	}

	level.warnings_visible = true;

	// The text is a list of the warnings (ZPAM_LIST), each a translated message with its
	// data (map name, cvars)
	params = [];
	signature = "";	// plain text of the warnings, to send the cvar only if changed

	// ZPAM_RENAME
	/*errors += "^3This is testing version of PAM, server may crash!^7\n";
	errors += "^3Report feedback to eyza#7930^7\n";*/

	if (getcvarint("sv_cheats"))
	{
		params[params.size] = &"ZPAM_WARNINGS_CHEATS";
		signature += "cheats;";
	}
	if (getcvar("g_password") == "")
	{
		params[params.size] = &"ZPAM_WARNINGS_NO_PASSWORD";
		signature += "password;";
	}
	map = level.mapname;
	if (map == "mp_toujane" || map == "mp_burgundy" || map == "mp_dawnville" || map == "mp_matmata" || map == "mp_carentan" || map == "mp_trainstation")
	{
		params[params.size] = localizedMessage(&"ZPAM_WARNINGS_OLD_MAP", map);
		signature += "map " + map + ";";
	}

	// Changed cvars
	changedCvars = maps\mp\gametypes\global\cvar_system::getChangedCvarsString();
	if (changedCvars.size > 0)
	{
		if (params.size > 0)
			params[params.size] = "\n";

		list = "";
		for(i = 0; i < changedCvars.size; i++)
		{
			cvar = game["cvars"][changedCvars[i]]; // array

			list += cvar["name"] + " = " + cvar["value"] + "   (" + cvar["defaultValue"]  + ")" + "\n";
		}
		// Limit the size (a localized message can have 1023 bytes, the warnings before the list included)
		if (list.size > 600)
		{
			list = getsubstr(list, 0, 600);
			for (i = list.size - 1; i > 0 && list[i] != "\n"; i--) {}
			list = getsubstr(list, 0, i + 1) + "...\n";
		}

		params[params.size] = localizedMessage(&"ZPAM_WARNINGS_CHANGED_CVARS", list);
		signature += "cvars " + list;
	}

	level.warnings_params = params;
	level.warnings_text = signature;

	players = getentarray("player", "classname");
	for(i = 0; i < players.size; i++)
	{
		players[i] setWarningsCvar();
	}
}

setWarningsCvar()
{
	// If player is streamer, hide warnings
	if (self.pers["team"] == "streamer" || level.warnings_text == "")
	{
		self setClientCvarIfChanged("ui_serverinfo_hud", "");
		return;
	}

	self setClientCvarLocalizedIfChanged("ui_serverinfo_hud", level.warnings_text, &"ZPAM_LIST", level.warnings_params);
}

hide()
{
	//iprintln("hide");

	level.warnings_visible = false;
	level.warnings_text = "";

	players = getentarray("player", "classname");
	for(i = 0; i < players.size; i++)
	{
		players[i] setClientCvarIfChanged("ui_serverinfo_hud", "");
	}
}
