#include maps\mp\gametypes\global\_global;

init()
{
    if (!isDefined(game["playerstats"]))
    {
      game["playerstats"] = [];
    }

    // Set all players unconnected
    resetConnectedStatus();

    addEventListener("onConnected",       ::onConnected);
    addEventListener("onDisconnect",      ::onDisconnect);
    addEventListener("onConnectedAll",    ::onConnectedAll);
    addEventListener("onJoinedTeam",    ::onJoinedTeam);

    // Minimal team size to count entry kills, 1vX clutches and aces (to ignore 1v1 matches)
    level.stat_round_min_team_size = 2;

    // Time window to trade a death of teammate (ms)
    level.stat_trade_time = 5000;

    // Weapon classes for kills_<class> stats
    level.stat_weapon_classes = getWeaponKillClasses();

    //thread printThread();
}

resetConnectedStatus()
{
  for (i = 0; i < game["playerstats"].size; i++)
  {
    data = game["playerstats"][i];
    if (data["deleted"]) continue;
    game["playerstats"][i]["isConnected"] = false;
  }
}


onConnectedAll()
{
    level thread removeOld();
}

// Remove stats from disconnected players
removeOld()
{
  wait level.frame * 3; // wait untillplayers are fully proccesed on new round

  time = getTime();
  for (i = 0; i < game["playerstats"].size; i++)
  {
    data = game["playerstats"][i];

    //iprintln("Looping " + i + ": "+ data["name"] + "   " + data["isConnected"] + "  " + (time - data["lastTime"]));


    if (data["deleted"] || data["isConnected"]) continue;

    // Keep stats of disconnected players for the whole match, so player who reconnects later
    // (router / PC restart) will get his score back
    if (game["match_exists"] || matchIsActivated()) continue;

    timeout = 2; // wait 2min by default
    if (game["is_public_mode"])
    	timeout = 0.1; // 6sec in public mode
    else if (isDefined(level.in_readyup) && level.in_readyup)
    	timeout = 5;

    // Delete data after x mins
    if ((time - data["lastTime"]) > (timeout * 60 * 1000))
    {
      game["playerstats"][i]["deleted"] = true;

      //wait level.fps_multiplier * 1;
      //iprintln("Deleting old player stats for " + game["playerstats"][i]["name"] + "   " + data["isConnected"] + "  " + (time - data["lastTime"]));
    }
  }
}

findData(name, entityId, hwid)
{
  potencialId = -1;
  for (i = 0; i < game["playerstats"].size; i++)
  {
    data = game["playerstats"][i];
    if (data["deleted"]) continue;

    if (isDefined(entityId))
    {
      if (isDefined(hwid) && hwid != "" && data["hwid"] == hwid) {
        if (data["entityId"] == entityId)
          return i;
        else {
          potencialId = i; // in case there is a duplicate HWID (primarly when testing locally) trust only HWID after we pair also agains entityId
          continue;
        }
      } 
      else if (data["name"] == name && data["entityId"] == entityId)
        return i;
    }
    else
    {
      if (data["name"] == name)
        return i;
    }
  }
  if (potencialId >= 0)
    return potencialId;
  return -1;
}

findReconnectData(name, entityId, hwid)
{
  dataId = findData(name, entityId, hwid);
  if (dataId >= 0 && game["playerstats"][dataId]["isConnected"] == false)
    return dataId;

  // Reclaim stale 999 client row immediately when the same player reconnects
  // before the old connection times out on cracked servers.
  if (isDefined(hwid) && hwid != "")
  {
    for (i = 0; i < game["playerstats"].size; i++)
    {
      data = game["playerstats"][i];
      if (data["deleted"]) continue;

      if (data["hwid"] == hwid && data["name"] == name)
        return i;
    }
  }

  for (i = 0; i < game["playerstats"].size; i++)
  {
    data = game["playerstats"][i];
    if (data["deleted"]) continue;

    if (data["name"] == name && data["isConnected"] == false)
      return i;
  }

  return -1;
}

handleRename()
{
  if (isDefined(self.pers["lastName"]))
  {
    if (self.pers["lastName"] != self.name)
    {
      //println("PLayer renamed");

      dataId = findData(self.pers["lastName"], self getEntityNumber(), self getHWID());
      if (dataId >= 0)
      {
        // if we rename to name that is already in stat unconnected, we need to delete them
        dataId2 = findData(self.name);
        if (dataId2 >= 0 && game["playerstats"][dataId2]["isConnected"] == false)
        {
          game["playerstats"][dataId2]["deleted"] = true;
          //setCvar("sv_playerstats_" + dataId2 + "_deleted", 1);
        }

        game["playerstats"][dataId]["name"] = self.name;
        //setCvar("sv_playerstats_" + dataId + "_name", self.name);
      }

      self.pers["lastName"] = self.name;
    }
  }
  else
    self.pers["lastName"] = self.name;
}


getStatId()
{
  handleRename();

  return findData(self.name, self getEntityNumber(), self getHWID());
}

getStats()
{
  id = self getStatId();

  if (id >= 0)
  {
    return game["playerstats"][id];
  }

  return undefined;
}


print()
{
  for (i = 0; i < game["playerstats"].size; i++)
  {
    data = game["playerstats"][i];
    if (data["deleted"] == false)
    {
      println("game[playerstats]["+i+"][entityId]    = " + data["entityId"]);
      println("game[playerstats]["+i+"][name]        = " + data["name"]);
      println("game[playerstats]["+i+"][hwid]        = " + data["hwid"]);
      println("game[playerstats]["+i+"][isConnected] = " + data["isConnected"]);
      println("game[playerstats]["+i+"][lastTime]    = " + data["lastTime"]);
      println("game[playerstats]["+i+"][kills]       = " + data["kills"]);
      println("game[playerstats]["+i+"][damage]      = " + data["damage"]);
      println("game[playerstats]["+i+"][assists]     = " + data["assists"]);
      println("game[playerstats]["+i+"][deaths]      = " + data["deaths"]);
      println("game[playerstats]["+i+"][kills]       = " + data["score"]);
      println("game[playerstats]["+i+"][grenades]    = " + data["grenades"]);
      println("game[playerstats]["+i+"][plants]      = " + data["plants"]);
      println("game[playerstats]["+i+"][defuses]     = " + data["defuses"]);
      println("game[playerstats]["+i+"][damage_dealt]= " + data["damage_dealt"]);
      println("game[playerstats]["+i+"][headshots]   = " + data["headshots"]);
      println("game[playerstats]["+i+"][entry_kills] = " + data["entry_kills"]);
      println("game[playerstats]["+i+"][entry_deaths]= " + data["entry_deaths"]);
      println("game[playerstats]["+i+"][aces]        = " + data["aces"]);
      println("game[playerstats]["+i+"][multi_kills] = " + data["multi_kills_2"] + " / " + data["multi_kills_3"] + " / " + data["multi_kills_4"] + " / " + data["multi_kills_5"]);
      println("game[playerstats]["+i+"][trades]      = " + data["trade_kills"] + " kills, " + data["traded_deaths"] + " traded deaths");
      println("game[playerstats]["+i+"][exit_frags]  = " + data["exit_frags"]);
      classes = level.stat_weapon_classes;
      for (c = 0; c < classes.size; c++)
        println("game[playerstats]["+i+"][kills_"+classes[c]+"] = " + data["kills_" + classes[c]]);
      for (c = 1; c <= data["clutches_max"]; c++)
        if (isDefined(data["clutches_won_1v" + c]))
          println("game[playerstats]["+i+"][clutches_won_1v"+c+"]  = " + data["clutches_won_1v" + c] + " / " + data["clutches_attempts_1v" + c]);
    }
    else
    {
      println("game[playerstats]["+i+"] - deleted");
    }
    println("");
  }
}

printThread()
{
  setcvar("p", "0");

  for(;;)
  {
    wait level.fps_multiplier * 0.5;

    if (getcvar("p") == "1")
    {
      setcvar("p", "0");
      print();
    }
  }
}



onConnected()
{
	handleRename();

	id = self getEntityNumber();

	dataId = findReconnectData(self.name, id, self getHWID());
	if (dataId >= 0) // note: isConnected is reseted every map_restart
	{
		oldPlayer = game["playerstats"][dataId]["player"];

		game["playerstats"][dataId]["player"] = self;
		game["playerstats"][dataId]["entityId"] = id;
		game["playerstats"][dataId]["hwid"] = self getHWID();
		game["playerstats"][dataId]["isConnected"] = true;
		game["playerstats"][dataId]["team"] = self.sessionteam;
		game["playerstats"][dataId]["lastTime"] = getTime();
		game["playerstats"][dataId]["name"] = self.name;

		self updateScoreboard(dataId);
		self thread restoreScore(game["playerstats"][dataId]["kills"], game["playerstats"][dataId]["deaths"]);

		// Player reconnected into another slot while his old connection is still there (999 ping) - drop the old connection now
		// instead of waiting for sv_timeout. Only for new connection in the middle of the map, not when all players
		// are connected again after map_restart / map change (old and new connection would be processed in random order)
		// Not in public mode, where kick ban time is not set to 0 and player with same IP would be temporary banned
		if (!game["is_public_mode"] && self.pers["callbacksetup_firstTime"] && isDefined(level.allPlayersConnected) &&
			isDefined(oldPlayer) && oldPlayer != self && self getHWID() != "" && oldPlayer getHWID() == self getHWID())
		{
			iprintln(&"ZPAM_PLAYERSTAT_RECONNECTED", self);
			kick(oldPlayer getEntityNumber());
		}
	}
	else
	{
		// Player was not found via name and id, give other players connecting in same time time to identified them via name and id before this player will be found only by name.. (to avoid stat steal by duplicating name)
		waittillframeend;

		dataId = findData(self.name);
		if (dataId >= 0 && game["playerstats"][dataId]["isConnected"] == false)
		{
			game["playerstats"][dataId]["player"] = self;
			game["playerstats"][dataId]["entityId"] = id;
			game["playerstats"][dataId]["isConnected"] = true;
			game["playerstats"][dataId]["team"] = self.sessionteam;
			game["playerstats"][dataId]["lastTime"] = getTime();

			self updateScoreboard(dataId);
			self thread restoreScore(game["playerstats"][dataId]["kills"], game["playerstats"][dataId]["deaths"]);
			//setCvar("sv_playerstats_" + dataId + "_entityId", id);
		}
		else
		{
			// Create new entry
			newIndex = game["playerstats"].size;
			game["playerstats"][newIndex]["id"] = newIndex;
			game["playerstats"][newIndex]["player"] = self;
			game["playerstats"][newIndex]["deleted"] = false;
			game["playerstats"][newIndex]["entityId"] = id;
			game["playerstats"][newIndex]["name"] = self.name;
			game["playerstats"][newIndex]["hwid"] = self getHWID();
			game["playerstats"][newIndex]["guid"] = "";
			game["playerstats"][newIndex]["uuid"] = "";
			game["playerstats"][newIndex]["team"] = self.sessionteam;
			game["playerstats"][newIndex]["isConnected"] = true;
			game["playerstats"][newIndex]["lastTime"] = getTime();
			game["playerstats"][newIndex]["kills"] = 0;
			game["playerstats"][newIndex]["assists"] = 0;
			game["playerstats"][newIndex]["damage"] = 0;
			game["playerstats"][newIndex]["deaths"] = 0;
			game["playerstats"][newIndex]["score"] = 0.0;
			game["playerstats"][newIndex]["grenades"] = 0;
			game["playerstats"][newIndex]["plants"] = 0;
			game["playerstats"][newIndex]["defuses"] = 0;
			game["playerstats"][newIndex]["series"] = 0;			// the most kills without a death (best kill streak)
			game["playerstats"][newIndex]["series_current"] = 0;
			game["playerstats"][newIndex]["flags_taken"] = 0;		// CTF
			game["playerstats"][newIndex]["flags_returned"] = 0;
			game["playerstats"][newIndex]["damage_dealt"] = 0;
			game["playerstats"][newIndex]["headshots"] = 0;
			game["playerstats"][newIndex]["entry_kills"] = 0;
			game["playerstats"][newIndex]["entry_deaths"] = 0;
			game["playerstats"][newIndex]["aces"] = 0;
			game["playerstats"][newIndex]["round_kills"] = 0;
			game["playerstats"][newIndex]["round_kills_team"] = "";
			game["playerstats"][newIndex]["clutches_max"] = 5;
			for (c = 1; c <= 5; c++)
			{
				game["playerstats"][newIndex]["clutches_won_1v" + c] = 0;
				game["playerstats"][newIndex]["clutches_attempts_1v" + c] = 0;
			}
			for (c = 2; c <= 5; c++)
				game["playerstats"][newIndex]["multi_kills_" + c] = 0;
			game["playerstats"][newIndex]["trade_kills"] = 0;
			game["playerstats"][newIndex]["traded_deaths"] = 0;
			game["playerstats"][newIndex]["exit_frags"] = 0;
			game["playerstats"][newIndex]["round_trade_kills"] = 0;
			game["playerstats"][newIndex]["round_traded_deaths"] = 0;
			classes = level.stat_weapon_classes;
			for (c = 0; c < classes.size; c++)
			{
				game["playerstats"][newIndex]["kills_" + classes[c]] = 0;
				game["playerstats"][newIndex]["round_kills_" + classes[c]] = 0;
			}

			self updateScoreboard(newIndex);
		}
	}

}

onJoinedTeam(team)
{
	dataId = findData(self.name, self getEntityNumber(), self getHWID());
	if (dataId >= 0)
	{
		game["playerstats"][dataId]["team"] = team;
		self saveIdentity(dataId);
	}
}

// Save ids of the player for the server log, so they are known also after the player disconnects
saveIdentity(dataId)
{
	game["playerstats"][dataId]["guid"] = self getGuid();

	// sessionteam saved on connect is not the real team for streamers, DM players and after half-time swap
	if (isDefined(self.pers["team"]))
		game["playerstats"][dataId]["team"] = self.pers["team"];

	uuid = maps\mp\gametypes\_log::getPlayerUuid(self);
	if (uuid != "")
		game["playerstats"][dataId]["uuid"] = uuid;
}

saveIdentityOfConnectedPlayers()
{
	players = getentarray("player", "classname");
	for (i = 0; i < players.size; i++)
	{
		dataId = players[i] getStatId();
		if (dataId >= 0)
			players[i] saveIdentity(dataId);
	}
}


onDisconnect()
{
  dataId = findData(self.name, self getEntityNumber(), self getHWID());
  if (dataId >= 0)
  {
    // Old 999 connection timed out after the same player already reconnected into another slot
    // and reclaimed this stats row - keep the row connected and bound to the new connection
    newPlayer = self findReconnectedPlayer();
    if (isDefined(newPlayer))
    {
      game["playerstats"][dataId]["player"] = newPlayer;
      game["playerstats"][dataId]["entityId"] = newPlayer getEntityNumber();
      game["playerstats"][dataId]["isConnected"] = true;
      game["playerstats"][dataId]["lastTime"] = getTime();
      newPlayer updateScoreboard(dataId);
      return;
    }

    // A connection that never came into the game (downloading the mod) has no entry of its own: findData would give
    // the entry of another player with the same HWID (two games on one computer)
    if (!isOwnStats(dataId))
      return;

    self saveIdentity(dataId);

    game["playerstats"][dataId]["isConnected"] = false;
    game["playerstats"][dataId]["player"] = undefined;
    game["playerstats"][dataId]["lastTime"] = getTime();
    game["playerstats"][dataId]["name"] = self.name;		// in case player renamed since connect
  }
}

// The entry of the statistics belongs to this connection of the player (onConnected bound it to him)
isOwnStats(dataId)
{
  player = game["playerstats"][dataId]["player"];
  return isDefined(player) && player == self;
}

// Halftime: the teams of the connected players are swapped by their pers["team"], the saved team of the players that left too
swapTeamOfDisconnected()
{
  for (i = 0; i < game["playerstats"].size; i++)
  {
    data = game["playerstats"][i];
    if (data["deleted"] || data["isConnected"]) continue;

    if (data["team"] == "allies")
      game["playerstats"][i]["team"] = "axis";
    else if (data["team"] == "axis")
      game["playerstats"][i]["team"] = "allies";
  }
}

// Returns other connected player with the same HWID and name as disconnecting player
findReconnectedPlayer()
{
  hwid = self getHWID();
  if (hwid == "")
    return undefined;

  players = getentarray("player", "classname");
  for (i = 0; i < players.size; i++)
  {
    player = players[i];
    if (player == self) continue;

    if (player getHWID() == hwid && player.name == self.name)
      return player;
  }
  return undefined;
}


restoreScore(kills, deaths)
{
  self endon("disconnect");

  // Score is restored from kills only in gametypes where kills were always tracked (keep previous behaviour)
  // Other gametypes have score based on objective points and teamkill penalties
  if (level.gametype != "sd" && level.gametype != "re" && level.gametype != "dm")
    return;

  wait level.frame; // wait untill score if properly initialized

  if (self.score == 0 && self.deaths == 0)
  {
    self.pers["score"] = kills;
    self.score = kills;

    self.pers["deaths"] = deaths;
    self.deaths = deaths;
  }
}


// Values of the scoreboard when the player connects and when a statistic of the scoreboard changes
updateScoreboard(dataId)
{
    player = game["playerstats"][dataId]["player"];
    if (isPlayer(player))
      player maps\mp\gametypes\_menu_scoreboard::updateStats(dataId);
}

AddScore(score)
{
    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["score"] += score;
      updateScoreboard(dataId);
    }
}

AddAssist()
{
    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["assists"] += 1;
      updateScoreboard(dataId);
    }
}

AddDamage(iDamage)
{
    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["damage"] += iDamage;
      updateScoreboard(dataId);
    }
}


AddKill()
{
    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["kills"] += 1;
      game["playerstats"][dataId]["series_current"] += 1;
      if (game["playerstats"][dataId]["series_current"] > game["playerstats"][dataId]["series"])
        game["playerstats"][dataId]["series"] = game["playerstats"][dataId]["series_current"];
      updateScoreboard(dataId);
    }
}

AddDeath()
{
    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["deaths"] += 1;
      game["playerstats"][dataId]["series_current"] = 0;
      updateScoreboard(dataId);
    }
}

// CTF: the player took the enemy flag
AddFlagTaken()
{
    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["flags_taken"] += 1;
      updateScoreboard(dataId);
    }
}

// CTF: the player returned the flag of his team
AddFlagReturned()
{
    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["flags_returned"] += 1;
      updateScoreboard(dataId);
    }
}

AddGrenade()
{
    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["grenades"] += 1;
      updateScoreboard(dataId);
    }
}

AddPlant()
{
    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["plants"] += 1;
      updateScoreboard(dataId);
    }
}

AddDefuse()
{
    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["defuses"] += 1;
      updateScoreboard(dataId);
    }
}

// Real HP damage dealt to enemy, capped by the victim's remaining health so overkill is not counted
// Must be called before finishPlayerDamage is applied
AddDamageDealt(iDamage, victim)
{
    if (iDamage < 1)
      iDamage = 1;
    if (iDamage > victim.health)
      iDamage = victim.health;
    if (iDamage <= 0)
      return;

    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["damage_dealt"] += iDamage;
    }
}

AddHeadshot()
{
    dataId = self getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["headshots"] += 1;
    }
}

// Weapon classes for kills_<class> stats (saved in level.stat_weapon_classes)
getWeaponKillClasses()
{
    classes = [];
    classes[classes.size] = "smg";
    classes[classes.size] = "assault";
    classes[classes.size] = "rifle";
    classes[classes.size] = "scope";
    classes[classes.size] = "shotgun";
    classes[classes.size] = "secondary";
    classes[classes.size] = "grenade";
    classes[classes.size] = "knife";
    classes[classes.size] = "other";
    return classes;
}

// self is attacker
getWeaponKillClass(sWeapon, sMeansOfDeath)
{
    if (sMeansOfDeath == "MOD_MELEE")
      return "knife";

    // Same rule as grenades stat
    if (sMeansOfDeath == "MOD_GRENADE_SPLASH")
      return "grenade";

    // Mounted MG - game may report weapon in hands instead of the MG
    if (self isUsingTurret())
      return "other";

    if (maps\mp\gametypes\_weapons::isPistol(sWeapon))
      return "secondary";

    // FG42 is automatic rifle (in zPAM weapon classes it is smg)
    if (sWeapon == "fg42_mp")
      return "assault";

    if (maps\mp\gametypes\_weapons::isMainWeapon(sWeapon))
    {
      switch(level.weapons[sWeapon].classname)
      {
        case "smg":           return "smg";
        case "mg":            return "assault";
        case "boltaction":
        case "semiautomatic": return "rifle";
        case "sniper":        return "scope";
        case "shotgun":       return "shotgun";
      }
    }

    // Mounted MGs, unknown weapons
    return "other";
}

// self is attacker, called for every counted enemy kill
AddWeaponKill(sWeapon, sMeansOfDeath)
{
    dataId = self getStatId();
    if (dataId < 0)
      return;

    weaponClass = self getWeaponKillClass(sWeapon, sMeansOfDeath);

    // In round based gametypes kills are added to totals when round ends (round cut by map_restart is not counted)
    if (isRoundActive())
      game["playerstats"][dataId]["round_kills_" + weaponClass] += 1;
    else
      game["playerstats"][dataId]["kills_" + weaponClass] += 1;
}



/*
Round based stats (entry kills, aces, clutches, exit frags, multi-kills, trades) - used in SD and RE
Flow:
  RoundStarted()          - when round goes live (after strat time)
  AddRoundKill(victim)    - for every enemy kill counted into stats
  UpdateClutch()          - every time alive players are recounted
  RoundEnded(roundwinner) - when round ends
*/

RoundStarted()
{
    level.stat_round_active = true;
    level.stat_round_entry_done = false;
    level.stat_round_clutch = [];
    level.stat_round_clutch_enemies = [];
    level.stat_round_clutch_kills = [];
    level.stat_round_team_size = [];
    level.stat_round_team_size["allies"] = 0;
    level.stat_round_team_size["axis"] = 0;
    level.stat_round_open_deaths = [];

    updateRoundTeamSize();

    classes = level.stat_weapon_classes;
    for (i = 0; i < game["playerstats"].size; i++)
    {
      game["playerstats"][i]["round_kills"] = 0;
      game["playerstats"][i]["round_kills_team"] = "";
      game["playerstats"][i]["round_trade_kills"] = 0;
      game["playerstats"][i]["round_traded_deaths"] = 0;
      for (c = 0; c < classes.size; c++)
        game["playerstats"][i]["round_kills_" + classes[c]] = 0;
    }
}

// Team size is the max count of alive players seen in round
// (with strat time 0 players may not be spawned yet when round starts, so its updated also on kills)
updateRoundTeamSize()
{
    alive["allies"] = 0;
    alive["axis"] = 0;

    players = getentarray("player", "classname");
    for(i = 0; i < players.size; i++)
    {
      player = players[i];
      if ((player.pers["team"] == "allies" || player.pers["team"] == "axis") && player.sessionstate == "playing")
        alive[player.pers["team"]]++;
    }

    if (alive["allies"] > level.stat_round_team_size["allies"])
      level.stat_round_team_size["allies"] = alive["allies"];
    if (alive["axis"] > level.stat_round_team_size["axis"])
      level.stat_round_team_size["axis"] = alive["axis"];
}

isRoundActive()
{
    return isDefined(level.stat_round_active) && level.stat_round_active;
}

// self is attacker
AddRoundKill(victim)
{
    if (!isRoundActive())
      return;

    // Victim is still counted as alive here
    updateRoundTeamSize();

    dataId = self getStatId();
    victimId = victim getStatId();
    if (dataId >= 0)
    {
      game["playerstats"][dataId]["round_kills"] += 1;
      game["playerstats"][dataId]["round_kills_team"] = victim.pers["team"];
    }

    addTrade(dataId, victimId);

    // First kill of the round
    if (!level.stat_round_entry_done &&
        level.stat_round_team_size["allies"] >= level.stat_round_min_team_size &&
        level.stat_round_team_size["axis"] >= level.stat_round_min_team_size)
    {
      level.stat_round_entry_done = true;

      if (dataId >= 0)
        game["playerstats"][dataId]["entry_kills"] += 1;

      if (victimId >= 0)
        game["playerstats"][victimId]["entry_deaths"] += 1;
    }
}

// Save 1vX situation when player becomes the last alive player of his team
UpdateClutch()
{
    if (!isRoundActive() || level.roundended)
      return;

    // Catch players spawned after round start (strat time 0) even if no kill was counted yet
    updateRoundTeamSize();

    alive["allies"] = [];
    alive["axis"] = [];
    players = getentarray("player", "classname");
    for(i = 0; i < players.size; i++)
    {
      player = players[i];
      if ((player.pers["team"] == "allies" || player.pers["team"] == "axis") && player.sessionstate == "playing")
        alive[player.pers["team"]][alive[player.pers["team"]].size] = player;
    }

    teams[0] = "allies";
    teams[1] = "axis";
    for (t = 0; t < teams.size; t++)
    {
      team = teams[t];
      enemy = "axis";
      if (team == "axis") enemy = "allies";

      if (isDefined(level.stat_round_clutch[team]))
        continue;
      if (level.stat_round_team_size[team] < level.stat_round_min_team_size)
        continue;
      if (alive[team].size != 1 || alive[enemy].size < 1)
        continue;

      dataId = alive[team][0] getStatId();
      if (dataId < 0)
        continue;

      level.stat_round_clutch[team] = dataId;
      level.stat_round_clutch_enemies[team] = alive[enemy].size;
      level.stat_round_clutch_kills[team] = game["playerstats"][dataId]["round_kills"];
    }
}

// Trade - kill of enemy who killed a teammate in last 5 seconds
// Each death can be traded only once, player cannot trade his own death (e.g. by grenade thrown before death)
addTrade(killerId, victimId)
{
    time = getTime();
    traded = false;

    openDeaths = [];
    for (i = 0; i < level.stat_round_open_deaths.size; i++)
    {
      death = level.stat_round_open_deaths[i];

      // Too old to be traded
      if ((time - death.time) > level.stat_trade_time)
        continue;

      // Victim of this kill killed a teammate of the killer
      if (victimId >= 0 && death.killerId == victimId)
      {
        // Killer avenged his own death - not a trade, death stays untraded
        if (death.victimId == killerId)
          continue;

        game["playerstats"][death.victimId]["round_traded_deaths"] += 1;
        traded = true;
        continue;
      }

      openDeaths[openDeaths.size] = death;
    }

    if (traded && killerId >= 0)
      game["playerstats"][killerId]["round_trade_kills"] += 1;

    // This death can be traded by victim's teammates
    if (killerId >= 0 && victimId >= 0)
    {
      death = spawnstruct();
      death.killerId = killerId;
      death.victimId = victimId;
      death.time = time;
      openDeaths[openDeaths.size] = death;
    }

    level.stat_round_open_deaths = openDeaths;
}

RoundEnded(roundwinner)
{
    if (!isRoundActive())
      return;
    level.stat_round_active = false;

    // Clutches - won only if player's team won the round
    teams[0] = "allies";
    teams[1] = "axis";
    for (t = 0; t < teams.size; t++)
    {
      team = teams[t];
      enemy = "axis";
      if (team == "axis") enemy = "allies";

      if (!isDefined(level.stat_round_clutch[team]))
        continue;

      enemies = level.stat_round_clutch_enemies[team];
      dataId = level.stat_round_clutch[team];

      // 1v1 - 1v5 are inited on connect, bigger situations (6v6 etc.) are created on demand
      if (!isDefined(game["playerstats"][dataId]["clutches_won_1v" + enemies]))
      {
        game["playerstats"][dataId]["clutches_won_1v" + enemies] = 0;
        game["playerstats"][dataId]["clutches_attempts_1v" + enemies] = 0;
        if (enemies > game["playerstats"][dataId]["clutches_max"])
          game["playerstats"][dataId]["clutches_max"] = enemies;
      }

      game["playerstats"][dataId]["clutches_attempts_1v" + enemies] += 1;
      if (roundwinner == team)
        game["playerstats"][dataId]["clutches_won_1v" + enemies] += 1;

      // Exit frags - kills made as the last alive player in a lost round (draw is not a loss)
      if (roundwinner == enemy)
        game["playerstats"][dataId]["exit_frags"] += game["playerstats"][dataId]["round_kills"] - level.stat_round_clutch_kills[team];
    }

    // Aces - player killed every enemy that was alive at round start
    for (i = 0; i < game["playerstats"].size; i++)
    {
      data = game["playerstats"][i];
      if (data["deleted"] || data["round_kills_team"] == "")
        continue;

      enemyCount = level.stat_round_team_size[data["round_kills_team"]];
      if (enemyCount >= level.stat_round_min_team_size && data["round_kills"] >= enemyCount)
        game["playerstats"][i]["aces"] += 1;
    }

    // Multi-kills, trades and weapon kills of finished round are added to totals
    classes = level.stat_weapon_classes;
    for (i = 0; i < game["playerstats"].size; i++)
    {
      data = game["playerstats"][i];
      if (data["deleted"])
        continue;

      // One bucket per round - 2, 3, 4 or 5+ kills
      kills = data["round_kills"];
      if (kills > 5)
        kills = 5;
      if (kills >= 2)
        game["playerstats"][i]["multi_kills_" + kills] += 1;

      game["playerstats"][i]["trade_kills"] += data["round_trade_kills"];
      game["playerstats"][i]["traded_deaths"] += data["round_traded_deaths"];

      for (c = 0; c < classes.size; c++)
        game["playerstats"][i]["kills_" + classes[c]] += data["round_kills_" + classes[c]];
    }
}
