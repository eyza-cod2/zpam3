#include maps\mp\gametypes\global\_global;

init()
{
	addEventListener("onStartGameType", ::onStartGameType);
	addEventListener("onCvarChanged",   ::onCvarChanged);

	registerCvarEx("I", "scr_motd", "STRING", "Welcome. This server is running zPAM4.14");	// ZPAM_RENAME

	level.motd = "";
	level.serverversion = "";
	level.serverinfo_left1 = "";
	level.serverinfo_left2 = "";
	level.serverinfo_right1 = "";
	level.serverinfo_right2 = "";
}

// Called after the <gametype>.gsc::main() and <map>.gsc::main() scripts are called
// At this point game specific variables are defined (like game["allies"], game["axis"], game["american_soldiertype"], ...)
// Called again for every round in round-based gameplay
onStartGameType()
{
	waittillframeend; // wait till game variables are set
	generateGlobalServerInfo();
}


// This function is called when cvar changes value.
// Is also called when cvar is registered
// Return true if cvar was handled here, otherwise false
onCvarChanged(cvar, value, isRegisterTime)
{
	// Server info update
	if (!isRegisterTime && !game["firstInit"] && !isDefined(game["cvars"][cvar]["inQuiet"]) && cvar != "pam_mode_custom")
	{
		generateGlobalServerInfo(); // regenerate server info

		updateCvarsForAllPlayers();
	}

	switch(cvar)
	{
		case "scr_motd": level.scr_motd = value; return true;
	}
	return false;
}


// Called from menu wen serverinfo menu is opened
updateServerInfo()
{
	self updateCvarsForPlayer();
}

updateCvarsForPlayer()
{
	motd = level.motd;

	self setClientCvarIfChanged("ui_motd", motd);
	self setServerInfoCvar("ui_serverversion", level.serverversion, level.serverversion_params, level.serverversion_signature);

	// These are set from gametype
	self setServerInfoCvar("ui_serverinfo_left1", level.serverinfo_left1, level.serverinfo_left1_params, level.serverinfo_left1_signature);
	self setServerInfoCvar("ui_serverinfo_left2", level.serverinfo_left2, level.serverinfo_left2_params, level.serverinfo_left2_signature);

	// These are global
	self setServerInfoCvar("ui_serverinfo_right1", level.serverinfo_right1, level.serverinfo_right1_params, level.serverinfo_right1_signature);
	self setServerInfoCvar("ui_serverinfo_right2", level.serverinfo_right2, level.serverinfo_right2_params, level.serverinfo_right2_signature);
}

// value: plain string (may be "@ZPAM_KEY"), or a localized string (&"ZPAM_KEY") with parameters
// params: undefined for a plain string, otherwise array of the parameters of the localized string
// signature: plain string that changes when the text changes (the cvar is sent only if it changed)
setServerInfoCvar(cvar, value, params, signature)
{
	if (!isDefined(params))
	{
		self setClientCvarIfChanged(cvar, value);
		return;
	}

	self setClientCvarLocalizedIfChanged(cvar, signature, value, params);
}

// Called from gametype serverInfo() - settings of the gametype (left columns)
// labels, values: localized strings, labelParams, valueParams: arrays of their parameters
// signature: plain string that changes when the settings change
setGametypeServerInfo(labels, labelParams, values, valueParams, signature)
{
	level.serverinfo_left1 = labels;
	level.serverinfo_left1_params = labelParams;
	level.serverinfo_left1_signature = signature;

	level.serverinfo_left2 = values;
	level.serverinfo_left2_params = valueParams;
	level.serverinfo_left2_signature = signature;
}

updateCvarsForAllPlayers()
{
	players = getentarray("player", "classname");
	for(i = 0; i < players.size; i++) {
		players[i] updateCvarsForPlayer();
	}
}


generateGlobalServerInfo()
{
	// Generate motd
	motd = level.scr_motd;
	motd_final = "";
	skipNextChar = false;
	for (i=0; i < motd.size; i++)
	{
		if (skipNextChar)
		{
			skipNextChar = false;
			continue;
		}

		if (motd[i] == "\\" && i < motd.size-1 && motd[i+1] == "n")
		{
			skipNextChar = true;
			motd_final += "\n";
		}
		else
			motd_final += "" + motd[i];
	}
	motd = motd_final;

	// Replace zPAMx.xx pattern with zPAM4.00
	motd_final = "";
	i = 0;
	while (i < motd.size)
	{
		// Look for "zPAM" followed by a digit, dot, digit, digit
		if (
			i + 6 < motd.size &&
			motd[i] == "z" &&
			motd[i+1] == "P" &&
			motd[i+2] == "A" &&
			motd[i+3] == "M" &&
			isDigit(motd[i+4]) &&
			motd[i+5] == "." &&
			isDigit(motd[i+6]) &&
			isDigit(motd[i+7])
		)
		{
			motd_final += "zPAM4.14"; // ZPAM_RENAME
			i += 8;
			continue;
		}
		motd_final += motd[i];
		i++;
	}
	level.motd = motd_final;



	level.serverversion = getCvar("version") + "    "; // "CoD2 MP 1.3 build pc_1.3_1_1 Mon May 01 2006 05:05:43PM win-x86"

	sys_cpuGHz = getCvarFloat("sys_cpuGHz"); // "2.59199"
	if (sys_cpuGHz != 0)
		level.serverversion += " (CPU " + format_fractional(sys_cpuGHz, 1, 2) + " GHz)";

	sys_gpu = getcvar("sys_gpu"); // "Intel(R) UHD Graphics"
	if (sys_gpu != "")
		level.serverversion += " (GPU " + sys_gpu + ")";

	// ZPAM_SERVERINFO_GLOBAL_SERVER_VERSION = "&&1 (&&2 slots)&&3&&4"
	params = [];
	params[0] = level.serverversion;
	params[1] = getcvarint("sv_maxclients"); // (14 slots)
	params[2] = "";
	params[3] = "";

	if (contains(level.serverversion, "win"))
		params[2] = &"ZPAM_SERVERINFO_GLOBAL_WINDOWS_SERVER";
	else if (contains(level.serverversion, "linux"))
		params[2] = &"ZPAM_SERVERINFO_GLOBAL_LINUX_SERVER";

	if (getCvarInt("sv_cracked"))
		params[3] = &"ZPAM_SERVERINFO_GLOBAL_CRACKED";

	level.serverversion_signature = level.serverversion + ";" + params[1] + ";" + getCvarInt("sv_cracked");
	level.serverversion_params = params;
	level.serverversion = &"ZPAM_SERVERINFO_GLOBAL_SERVER_VERSION";


	// Titles: localized text, values: ZPAM_SERVERINFO_GLOBAL_VALUES = "&&1\n&&2\n...&&8\n\n&&9"
	// (pam mode, 7x enabled / disabled, changed cvars)
	cvars = [];		values = [];
	cvars[0] = "scr_shotgun_consistent";	values[0] = level.scr_shotgun_consistent;
	cvars[1] = "scr_hitbox_hand_fix";	values[1] = level.scr_hitbox_hand_fix;
	cvars[2] = "scr_hitbox_torso_fix";	values[2] = level.scr_hitbox_torso_fix;
	cvars[3] = "scr_hitbox_neck_kill";	values[3] = level.scr_hitbox_neck_kill;
	cvars[4] = "scr_prone_peek_fix";	values[4] = level.scr_prone_peek_fix;
	cvars[5] = "scr_mg_peek_fix";		values[5] = level.scr_mg_peek_fix;
	cvars[6] = "g_antilag";			values[6] = level.antilag;

	params = [];
	params[0] = level.pam_mode;
	signature = level.pam_mode; // plain text of the values, to send the cvar only if changed
	for (i = 0; i < cvars.size; i++)
	{
		changed = maps\mp\gametypes\global\cvar_system::isCvarChangedFromRuleValue(cvars[i]) && !game["is_public_mode"];
		params[i+1] = enabledDisabled(values[i], changed);
		signature += ";" + values[i] + changed;
	}
	params[8] = "";

	title = "@ZPAM_SERVERINFO_GLOBAL_TITLES";


	if (game["is_public_mode"] == false)
	{
		str = "";
		changedCvars = maps\mp\gametypes\global\cvar_system::getChangedCvarsString();
		if (changedCvars.size > 0)
		{
			for(i = 0; i < changedCvars.size; i++)
			{
				switch(changedCvars[i])
				{
					case "scr_shotgun_consistent":
					case "scr_hitbox_hand_fix":
					case "scr_hitbox_torso_fix":
					case "scr_prone_peek_fix":
					case "scr_mg_peek_fix":
					case "g_antilag":
						continue;
				}

				str += changedCvars[i]+"\n";
			}
		}
		if (str != "")
		{
			// Limit the size: the whole message (with the other parameters, about 350 bytes) can have 1023 bytes
			if (str.size > 500)
			{
				str = getsubstr(str, 0, 500);
				for (i = str.size - 1; i > 0 && str[i] != "\n"; i--) {}
				str = getsubstr(str, 0, i + 1) + "...\n";
			}

			title = "@ZPAM_SERVERINFO_GLOBAL_TITLES_CHANGED";
			params[8] = str;
		}
	}
	signature += ";" + params[8];

	level.serverinfo_right1 = title;
	level.serverinfo_right2 = &"ZPAM_SERVERINFO_GLOBAL_VALUES";
	level.serverinfo_right2_params = params;
	level.serverinfo_right2_signature = signature;
}

// Value of a round or score limit in the server info of S&D and RE: "12 rounds" (a line of the values)
roundsValue(count)
{
	if (count == 1)
		return localizedMessage(&"ZPAM_SERVERINFO_VALUE_ROUND", count);
	return localizedMessage(&"ZPAM_SERVERINFO_VALUE_ROUNDS", count);
}

// Text "Enabled Disabled" with the active value highlighted (yellow if the value is changed from the rule value)
enabledDisabled(enabled, changed)
{
	if (enabled)
	{
		if (changed)	return &"ZPAM_SERVERINFO_GLOBAL_ENABLED_CHANGED";
		else		return &"ZPAM_SERVERINFO_GLOBAL_ENABLED";
	}
	else
	{
		if (changed)	return &"ZPAM_SERVERINFO_GLOBAL_DISABLED_CHANGED";
		else		return &"ZPAM_SERVERINFO_GLOBAL_DISABLED";
	}
}

