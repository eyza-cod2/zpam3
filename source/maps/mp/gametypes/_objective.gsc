#include maps\mp\gametypes\global\_global;

init()
{
    addEventListener("onConnected",     ::onConnected);
    addEventListener("onJoinedAlliesAxis",  ::onJoinedAlliesAxis);
    addEventListener("onSpawnedIntermission",  ::onSpawnedIntermission);

    level thread onTimeoutCalled();
    level thread onTimeoutCancel();
}

onConnected()
{
	self setPlayerObjective();
}

onJoinedAlliesAxis()
{
    self setPlayerObjective();
}

onSpawnedIntermission()
{
    self setPlayerObjective();
}

onTimeoutCalled()
{
    // Timeout can be called durring stratTime (SD) or in middle of the game (other gametypes) - so set correct objective text
    level waittill("running_timeout");
    level thread maps\mp\gametypes\_objective::setAllPlayersObjective();
}

onTimeoutCancel()
{
    // Timeout an be called in middle of the game - so after timeout we need to restore original objective text
    level waittill("timeoutover");
    level thread maps\mp\gametypes\_objective::setAllPlayersObjective();
}



setAllPlayersObjective() {
	players = getentarray("player", "classname");
	for(i = 0; i < players.size; i++)
	{
		players[i] setPlayerObjective();
	}
}

setPlayerObjective()
{
	waittillframeend;

	if (self.sessionstate == "intermission")
	{
		if (level.gametype != "dm")
		{
		        if(game["allies_score"] == game["axis_score"])
		    		text = &"MP_THE_GAME_IS_A_TIE";
		    	else if(game["allies_score"] > game["axis_score"])
		    		text = &"MP_ALLIES_WIN";
		    	else
		    		text = &"MP_AXIS_WIN";

			self setClientCvar("cg_objectiveText", text);
		}
		else
		{
			// In DM find player with highest score
			players = getentarray("player", "classname");
			winner = undefined;
			tied = false;
			for(i = 0; i < players.size; i++)
			{
				player = players[i];

				if(player.pers["team"] != "allies" && player.pers["team"] != "axis")
					continue;

				if(!isdefined(winner))
				{
					winner = players[i];
					continue;
				}

				if(player.score > winner.score)
				{
					tied = false;
					winner = players[i];
				}
				else if(player.score == winner.score)
					tied = true;
			}

			if(tied == true)
				self setClientCvar("cg_objectiveText", &"MP_THE_GAME_IS_A_TIE");
			else if(isdefined(winner))
				self setClientCvar("cg_objectiveText", &"MP_WINS", winner);
		}
		return;
	}

	if (level.in_timeout)
	{
		self setClientCvar("cg_objectiveText", &"ZPAM_READYUP_KEY_ACTIVATE_PRESS");
		return;
	}

	if (level.in_readyup)
	{
		if (level.aimTargets.size == 0)	self setClientCvar("cg_objectiveText", &"ZPAM_READYUP_OBJ_KILLING");
		else				self setClientCvar("cg_objectiveText", &"ZPAM_READYUP_OBJ_KILLING_TRAINER");
		return;
	}

	// Empty
	self setClientCvar("cg_objectiveText", "");
}
