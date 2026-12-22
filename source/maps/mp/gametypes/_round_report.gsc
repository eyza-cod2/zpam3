#include maps\mp\gametypes\global\_global;

init()
{
	if (level.gametype != "sd")
		return;

	addEventListener("onCvarChanged", ::onCvarChanged);

	registerCvar("scr_sd_round_report", "BOOL", 0);

	if (!level.scr_sd_round_report)
		return;

	// Register notifications catchup
	addEventListener("onConnected",     ::onConnected);
	addEventListener("onPlayerDamaged",     ::onPlayerDamaged);
	addEventListener("onPlayerKilled",  ::onPlayerKilled);
}

// This function is called when cvar changes value.
// Is also called when cvar is registered
// Return true if cvar was handled here, otherwise false
onCvarChanged(cvar, value, isRegisterTime)
{
	switch(cvar)
	{
		case "scr_sd_round_report": 		level.scr_sd_round_report = value; return true;
	}
	return false;
}

onConnected()
{
	self endon("disconnect");

	self.round_report_array = [];
	self.round_report_myKill = undefined;

	self.round_report_debug = [];

	// Set default value
	if (!isDefined(self.pers["round_report_debug_init"]))
	{
		wait level.fps_multiplier * 5;
		self setClientCvarIfChanged("pam_damage_debug", "");
		self setClientCvarIfChanged("pam_damage_debug2", "");
		self setClientCvarIfChanged("pam_damage_debug3", "");
		self setClientCvarIfChanged("pam_damage_debug4", "");
		self.pers["round_report_debug_init"] = true;
	}
}

/*
Called when player has taken damage.
self is the player that took damage.
*/
onPlayerDamaged(eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset)
{
	if (isDefined(eAttacker) && isPlayer(eAttacker) && eAttacker != self && level.roundstarted && !level.roundended)
	{
		updateIndex = -1;
		for (i = eAttacker.round_report_array.size-1; i >= 0; i--)
		{
			lastRecord = eAttacker.round_report_array[i];

			timeAgo = gettime() - lastRecord.time;

			if (timeAgo > 5000) break; // look only for hits in last 5 sec

			// Find record with the same guy
			if (isDefined(lastRecord.enemy) && lastRecord.enemy == self)
			{
				// Shotgun hits (with different time) save as separated records
				if (lastRecord.sWeapon == "shotgun_mp" && lastRecord.firstTime != gettime())
					continue;

				// Grenade hits save as separated records
				if (lastRecord.sMeansOfDeath == "MOD_GRENADE_SPLASH")
					continue;

				updateIndex = i;
				break;
			}
		}


		// Debug information
		if (sMeansOfDeath == "MOD_RIFLE_BULLET" || sWeapon == "shotgun_mp" || sMeansOfDeath == "MOD_GRENADE_SPLASH")
		{
			xyz_hit = "?";
			if (isDefined(vPoint)) xyz_hit = vPoint;

			damageDebug = getTimeString(gettime(), level.bombplanted) +
				"|" + gettime() +
				"|dmg:" + (int(iDamage*10)/10) +
				"|health:" + self.health +
				"|xyz_my:" + eAttacker.origin +
				"|xyz_enemy:" + self.origin +
				//"|dist:" + distance(eAttacker.origin, self.origin) +
				"|" + sWeapon +
				"|" + sHitLoc +
				"|xyz_hit:" + xyz_hit +
				"|head:" + self.headTag getOrigin() +
				"|pelvis:" + self.pelvisTag getOrigin();

			eAttacker.round_report_debug[eAttacker.round_report_debug.size] = damageDebug;
		}



		// Update previus record
		if (updateIndex != -1)
		{
			//eAttacker iprintln("update damage " + updateIndex);
			eAttacker.round_report_array[updateIndex].hitLoc = sHitLoc;
			eAttacker.round_report_array[updateIndex].sMeansOfDeath = sMeansOfDeath;
			eAttacker.round_report_array[updateIndex].sWeapon = sWeapon;
			eAttacker.round_report_array[updateIndex].bombPlanted = level.bombplanted;
			eAttacker.round_report_array[updateIndex].time = gettime();

			// Hits that came in same time (shotgun) count together
			if (eAttacker.round_report_array[updateIndex].firstTime == gettime())
			{
				eAttacker.round_report_array[updateIndex].firstDamageValue += iDamage;
				eAttacker.round_report_array[updateIndex].pellets++;
			}
			else
				eAttacker.round_report_array[updateIndex].multipleDamage = true; // different time, it means its second shot

		}

		// Add new record
		else
		{
			//eAttacker iprintln("add new damage to " + eAttacker.round_report_array.size);
			lastDamage = spawnstruct();
			lastDamage.enemy = self;
			lastDamage.hitLoc = sHitLoc;
			lastDamage.sMeansOfDeath = sMeansOfDeath;
			lastDamage.sWeapon = sWeapon;
			lastDamage.firstHitLoc = sHitLoc;
			lastDamage.sFirstMeansOfDeath = sMeansOfDeath;
			lastDamage.sFirstWeapon = sWeapon;
			lastDamage.firstDamageValue = iDamage;
			lastDamage.multipleDamage = false;
			lastDamage.pellets = 1;
			lastDamage.wasKilled = false;
			lastDamage.teamkill = (self != eAttacker) && (self.pers["team"] == eAttacker.pers["team"]);
			lastDamage.bombPlanted = level.bombplanted;
			lastDamage.adjustedBy = eAttacker.hitData[self getEntityNumber()].adjustedBy;
			lastDamage.shotgun_distance = eAttacker.hitData[self getEntityNumber()].shotgun_distance;
			lastDamage.time = gettime();
			lastDamage.firstTime = gettime();

			eAttacker.round_report_array[eAttacker.round_report_array.size] = lastDamage;
		}

		//eAttacker printDebug();
	}
}


onPlayerKilled(eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration)
{
	if (isDefined(eAttacker) && isPlayer(eAttacker) && eAttacker != self && level.roundstarted && !level.roundended)
	{
		// Remove this player if was hited 5 sec before
		for (i = eAttacker.round_report_array.size-1; i >= 0; i--)
		{
			if (isDefined(eAttacker.round_report_array[i].enemy) && eAttacker.round_report_array[i].enemy == self && (eAttacker.round_report_array[i].time + 5000) > gettime())
			{
				// Set as kill
				eAttacker.round_report_array[i].wasKilled = true;
				eAttacker.round_report_array[i].sWeapon = sWeapon; // update also weapon, because its different when using MG
				break;
			}
		}

		//eAttacker printDebug();
	}

	// If there was some hits/kills in this round, add also my death info
	if (self.round_report_array.size > 0)
	{
		myKill = spawnstruct();

		myKill.hitLoc = sHitLoc;
		myKill.sMeansOfDeath = sMeansOfDeath;
		myKill.sWeapon = sWeapon;
		myKill.time = gettime();
		myKill.bombPlanted = level.bombplanted;


		self.round_report_myKill = myKill;
	}
}

printToAll()
{
	if (!level.scr_sd_round_report)
		return;

	players = getentarray("player", "classname");
	for(i = 0; i < players.size; i++)
		players[i] thread print();
}

sendDebugInfo()
{
	self endon("disconnect");

	// offset thread a litle bit
	wait level.frame * (self getEntityNumber());

	buffer = "Hits from round " + game["roundsplayed"] + " (only rifle, scope, shotgun and grenade hits are saved)\n";
	debugIndex = 1;
	for(i = 0; i < self.round_report_debug.size; i++)
	{
		buffer += self.round_report_debug[i] + "\n";

		if (buffer.size > 400)
		{
			self sendDebugInfoCvar(debugIndex, buffer);
			buffer = "";
			debugIndex++;
			wait level.frame;
		}
	}
	if (buffer != "")
		self sendDebugInfoCvar(debugIndex, buffer);

	// Empty other cvars
	for(i = debugIndex + 1; i <= 4; i++)
	{
		self sendDebugInfoCvar(i, "");
	}

}
sendDebugInfoCvar(debugIndex, buffer)
{
	if (debugIndex == 1)
		self setClientCvarIfChanged("pam_damage_debug", buffer);
	else
		self setClientCvarIfChanged("pam_damage_debug"+debugIndex, buffer);
}


print()
{
	self endon("disconnect");

	// Translated names of the hit locations
	hitLocTexts["head"] = &"ZPAM_ROUND_REPORT_HITLOC_HEAD";
	hitLocTexts["neck"] = &"ZPAM_ROUND_REPORT_HITLOC_NECK";

	hitLocTexts["torso_upper"] = &"ZPAM_ROUND_REPORT_HITLOC_TORSO_UPPER";
	hitLocTexts["torso_lower"] = &"ZPAM_ROUND_REPORT_HITLOC_TORSO_LOWER";

	hitLocTexts["left_arm_upper"] = &"ZPAM_ROUND_REPORT_HITLOC_SHOULDER";
	hitLocTexts["left_arm_lower"] = &"ZPAM_ROUND_REPORT_HITLOC_ARM";
	hitLocTexts["left_hand"] = &"ZPAM_ROUND_REPORT_HITLOC_HAND";

	hitLocTexts["right_arm_upper"] = &"ZPAM_ROUND_REPORT_HITLOC_SHOULDER";
	hitLocTexts["right_arm_lower"] = &"ZPAM_ROUND_REPORT_HITLOC_ARM";
	hitLocTexts["right_hand"] = &"ZPAM_ROUND_REPORT_HITLOC_HAND";

	hitLocTexts["left_leg_upper"] = &"ZPAM_ROUND_REPORT_HITLOC_LEG";
	hitLocTexts["left_leg_lower"] = &"ZPAM_ROUND_REPORT_HITLOC_LEG";
	hitLocTexts["left_foot"] = &"ZPAM_ROUND_REPORT_HITLOC_FOOT";

	hitLocTexts["right_leg_upper"] = &"ZPAM_ROUND_REPORT_HITLOC_LEG";
	hitLocTexts["right_leg_lower"] = &"ZPAM_ROUND_REPORT_HITLOC_LEG";
	hitLocTexts["right_foot"] = &"ZPAM_ROUND_REPORT_HITLOC_FOOT";
	self.round_report_hitLocTexts = hitLocTexts;


	wait level.fps_multiplier * 1;

	self thread sendDebugInfo();


	if (self.round_report_array.size > 0)
	{
		self iprintln(" ");
		self iprintln(" ");
		self iprintln(" ");
		self iprintln(" ");
		self iprintln(" ");
		self iprintln(" ");
		self iprintln(" ");
		self iprintln(" ");
		self iprintln(&"ZPAM_ROUND_REPORT");
	}


	// Each line is a translated message made of translated parts (ZPAM_ROUND_REPORT_LINE = "&&1 @7&&2&&3&&4"):
	// time, kill, hit, mark of a hit adjusted by a fix
	killNum = 1;
	for (i = 0; i < self.round_report_array.size; i++)
	{
		log = self.round_report_array[i];

		killPart = "";
		if (log.wasKilled)
		{
			// Damage of a single hit
			damage = "";
			if (log.multipleDamage == false)
				damage = " " + damageValue(log.firstDamageValue) + "hp";

			// Pellets of the shotgun or the hit location
			target = "";
			if (log.sWeapon == "shotgun_mp" && log.sMeansOfDeath == "MOD_PISTOL_BULLET")
				target = localizedMessage(&"ZPAM_ROUND_REPORT_WITH_PELLETS", pelletsText(log.pellets));
			else
				target = self hitLocPart(log.hitLoc);

			// Separate hit part in case of multiple damage
			first = "";
			if (log.multipleDamage)
				first = &"ZPAM_ROUND_REPORT_FIRST";

			text = &"ZPAM_ROUND_REPORT_KILL";
			if (log.teamkill)
				text = &"ZPAM_ROUND_REPORT_TEAMKILL";
			killPart = localizedMessage(text, killNum, damage, target, weaponPart(log.sMeansOfDeath, log.sWeapon), first);
			killNum++;
		}

		// Mutiple hit (damage+damage; damage+kill) | single damage without kill
		hitPart = "";
		if (log.multipleDamage || (!log.multipleDamage && !log.wasKilled))
		{
			damage = " " + damageValue(log.firstDamageValue) + "hp";

			shotgun = "";
			if (log.sFirstWeapon == "shotgun_mp" && log.sFirstMeansOfDeath == "MOD_PISTOL_BULLET")
			{
				// Distance and range of the consistent shotgun (technical, not translated)
				detail = "";
				if (log.shotgun_distance > 0)
					detail += " " + (int(int(log.shotgun_distance) / 10) / 10) + "m";

				if (log.adjustedBy == "consistent_shotgun_1_kill" || log.adjustedBy == "consistent_shotgun_1_hit")
					detail += " range-1";
				else if (log.adjustedBy == "consistent_shotgun_2")
					detail += " range-2";
				else if (log.adjustedBy == "consistent_shotgun_3")
					detail += " range-3";
				else if (log.adjustedBy == "consistent_shotgun_4")
					detail += " range-4";

				shotgun = localizedMessage(&"ZPAM_ROUND_REPORT_PELLETS", pelletsText(log.pellets), detail);
			}

			target = "";
			if (log.sFirstWeapon != "shotgun_mp")
				target = self hitLocPart(log.firstHitLoc);

			// Show weapon if only hit is showed or weapons are different
			weapon = "";
			if (!log.wasKilled || log.sWeapon != log.sFirstWeapon)
				weapon = weaponPart(log.sFirstMeansOfDeath, log.sFirstWeapon);

			text = &"ZPAM_ROUND_REPORT_HIT";
			if (log.teamkill)
				text = &"ZPAM_ROUND_REPORT_TEAM_HIT";
			hitPart = localizedMessage(text, damage, shotgun, target, weapon);
		}

		// Hit was adjusted by fixes
		adjusted = "";
		if (log.adjustedBy == "hand_hitbox_fix" || log.adjustedBy == "torso_hitbox_fix")
			adjusted = " ^1*";

		self iprintln(&"ZPAM_ROUND_REPORT_LINE", getTimeString(log.time, log.bombPlanted), killPart, hitPart, adjusted);
	}

	if (self.round_report_array.size > 0 && isDefined(self.round_report_myKill))
	{
		myKill = self.round_report_myKill;

		weapon = getWeapon(myKill.sMeansOfDeath, myKill.sWeapon);
		via = "";
		if (isDefined(weapon))
			via = localizedMessage(&"ZPAM_ROUND_REPORT_VIA", weapon);

		self iprintln(&"ZPAM_ROUND_REPORT_KILLED", getTimeString(myKill.time, myKill.bombPlanted), self hitLocPart(myKill.hitLoc), via);
	}

}

damageValue(value)
{
	damage = int(value);
	if (damage == 0) damage = 1;
	return damage;
}

// "1 pellet", "2 pellets"... (translated with the right plural form)
pelletsText(pellets)
{
	switch (pellets)
	{
		case 1: return &"ZPAM_STREAMER_HIT_PELLETS_1";
		case 2: return &"ZPAM_STREAMER_HIT_PELLETS_2";
		case 3: return &"ZPAM_STREAMER_HIT_PELLETS_3";
		case 4: return &"ZPAM_STREAMER_HIT_PELLETS_4";
		case 5: return &"ZPAM_STREAMER_HIT_PELLETS_5";
		case 6: return &"ZPAM_STREAMER_HIT_PELLETS_6";
		case 7: return &"ZPAM_STREAMER_HIT_PELLETS_7";
		case 8: return &"ZPAM_STREAMER_HIT_PELLETS_8";
	}
	return pellets; // the shotgun has 8 pellets, just safety
}

// " to <hit location>", "" if there is none
hitLocPart(hitLoc)
{
	if (isDefined(self.round_report_hitLocTexts[hitLoc]))
		return localizedMessage(&"ZPAM_ROUND_REPORT_TO", self.round_report_hitLocTexts[hitLoc]);
	else if (hitLoc != "none")
		return localizedMessage(&"ZPAM_ROUND_REPORT_TO", hitLoc);
	return "";
}

// " (<weapon>)", "" if the weapon is not known
weaponPart(sMeansOfDeath, sWeapon)
{
	weapon = getWeapon(sMeansOfDeath, sWeapon);
	if (!isDefined(weapon))
		return "";
	return localizedMessage(&"ZPAM_ROUND_REPORT_WEAPON", weapon);
}

getTimeString(time, bombPlanted)
{
	if (bombPlanted)
		return "B " + formatTime(int(level.bombtimer - int((time - level.bombtimerstart)/1000)));
	else
		return formatTime(level.strat_time + int((level.roundlength * 60) - int((time - level.starttime)/1000)));
}

getWeapon(sMeansOfDeath, sWeapon)
{
	if (sMeansOfDeath == "MOD_MELEE")
		return &"ZPAM_ROUND_REPORT_WEAPON_BASH";
	if (sMeansOfDeath == "MOD_GRENADE_SPLASH")
		return &"ZPAM_ROUND_REPORT_WEAPON_GRENADE";

	weaponsTexts["m1carbine_mp"] = "Carbine";
	weaponsTexts["m1garand_mp"] = "M1 Garand";
	weaponsTexts["thompson_mp"] = "Thompson";
	weaponsTexts["bar_mp"] = "Bar";
	weaponsTexts["bar_buffed_mp"] = "Bar";
	weaponsTexts["springfield_mp"] = "Springfield";
	weaponsTexts["greasegun_mp"] = "Greasegun";
	weaponsTexts["shotgun_mp"] = "Shotgun";
	weaponsTexts["enfield_mp"] = "Enfield";
	weaponsTexts["sten_mp"] = "Sten";
	weaponsTexts["bren_mp"] = "Bren";
	weaponsTexts["bren_buffed_mp"] = "Bren";
	weaponsTexts["enfield_scope_mp"] = "Enfield Scoped";
	weaponsTexts["mosin_nagant_mp"] = "Mosin Nagant";
	weaponsTexts["SVT40_mp"] = "SVT40";
	weaponsTexts["PPS42_mp"] = "PPS42";
	weaponsTexts["ppsh_mp"] = "PPSH";
	weaponsTexts["ppsh_stick30_mp"] = "PPSH";
	weaponsTexts["mosin_nagant_sniper_mp"] = "Mosin Nagant Scoped";
	weaponsTexts["kar98k_mp"] = "Kar98k";
	weaponsTexts["g43_mp"] = "Gewehr";
	weaponsTexts["mp40_mp"] = "MP40";
	weaponsTexts["mp44_mp"] = "MP44";
	weaponsTexts["fg42_mp"] = "FG42";
	weaponsTexts["kar98k_sniper_mp"] = "Kar98k Scoped";
	weaponsTexts["colt_mp"] = &"ZPAM_WEAPON_SHORT_PISTOL";
	weaponsTexts["webley_mp"] = &"ZPAM_WEAPON_SHORT_PISTOL";
	weaponsTexts["luger_mp"] = &"ZPAM_WEAPON_SHORT_PISTOL";
	weaponsTexts["TT30_mp"] = &"ZPAM_WEAPON_SHORT_PISTOL";
	weaponsTexts["mg42_bipod_stand_mp"] = "MG";
	weaponsTexts["30cal_stand_mp"] = "MG";



	return weaponsTexts[sWeapon];	// undefined if not known
}
