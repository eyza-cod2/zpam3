#include maps\mp\gametypes\global\_global;

/*
XRAY of the streamer system

The players are drawn through walls by the CoD2x client (since 1.4.7.1): a glow in the team color filled up to the health
of the player, the name and the weapon icon over the head. It is drawn for spectators only and is set by client cvars,
the server only turns it on and off for the streamer:
	cg_xraySpectator		0 = none, 1 = outline, 2 = glow
	cg_headNameSpectator		0 = off, 1 = when the player is visible, 2 = also through walls
	cg_headWeaponIconSpectator	0 = off, 1 = when the player is visible, 2 = also through walls
*/

init()
{
	// The cvars stay on the client (and the last values in self.pers) also on the next map, so a former streamer
	// whose XRAY was turned off gets the defaults back even if the streamer system is off now
	addEventListener("onConnected",  ::onConnectedDefaults);

	if (!level.streamerSystem)
		return;

	addEventListener("onConnected",  ::onConnected);
}

onConnectedDefaults()
{
	if (self.pers["team"] != "streamer")
		self XRAY_Set(true);
}

onConnected()
{
	if (!isDefined(self.pers["streamerSystem_XRAY"]))
		self.pers["streamerSystem_XRAY"] = false;

	self.streamerSystem_XRAY_inFreeSpectating = false;

	// Disable XRAY by default every round
	self.pers["streamerSystem_XRAY"] = false;
}


toggle()
{
	if (self.streamerSystem_freeSpectating)
	{
		self.streamerSystem_XRAY_inFreeSpectating = !self.streamerSystem_XRAY_inFreeSpectating;
		self.pers["streamerSystem_XRAY"] = self.streamerSystem_XRAY_inFreeSpectating;
	}
	else
		self.pers["streamerSystem_XRAY"] = !self.pers["streamerSystem_XRAY"];

	self thread maps\mp\gametypes\_streamer_hud::settingsChangedForPlayer("xray");
}


// Turn the XRAY of the CoD2x client on or off
XRAY_Set(enabled)
{
	if (enabled)
	{
		self setClientCvarIfChanged("cg_xraySpectator", 2);
		self setClientCvarIfChanged("cg_headNameSpectator", 2);
		self setClientCvarIfChanged("cg_headWeaponIconSpectator", 2);
	}
	else
	{
		self setClientCvarIfChanged("cg_xraySpectator", 0);
		self setClientCvarIfChanged("cg_headNameSpectator", 1);
		self setClientCvarIfChanged("cg_headWeaponIconSpectator", 1);
	}
}

/*
self is streamer
*/
XRAY_Loop()
{
	self endon("disconnect");

	// Make sure only 1 thread is running for player
	self notify("streamer_XRAY_Loop");
	self endon("streamer_XRAY_Loop");

	self thread FollowCloseByPlayer();

	freeSpectating = self.streamerSystem_freeSpectating;

	for(;;)
	{
		wait level.frame;

		// Changed team
		if (self.pers["team"] != "streamer")
			break;

		// If player started free spectating, force XRAY by another toggler
		if (freeSpectating != self.streamerSystem_freeSpectating && self.streamerSystem_freeSpectating)
			self.streamerSystem_XRAY_inFreeSpectating = true;
		freeSpectating = self.streamerSystem_freeSpectating;

		// In free spectating is XRAY enabled by default, there is separated toggler for that
		enabled = self.pers["streamerSystem_XRAY"];
		if (self.streamerSystem_freeSpectating)
			enabled = self.streamerSystem_XRAY_inFreeSpectating;

		// Hide in bash and killcam
		if (level.in_bash || isDefined(self.killcam))
			enabled = false;

		self XRAY_Set(enabled);
	}

	// Not a streamer anymore, back to the defaults of CoD2x
	self XRAY_Set(true);
}


/*
When free-flying check for close-by player the streamer is looking at
*/
FollowCloseByPlayer()
{
	self endon("disconnect");

	// Make sure only 1 thread is running for player
	self notify("streamer_FollowCloseByPlayer");
	self endon("streamer_FollowCloseByPlayer");

	if (isDefined(self.streamerSystem_HUD_followPlayerName))
		self.streamerSystem_HUD_followPlayerName destroy2();
	self.streamerSystem_HUD_followPlayerName = addHUDClient(self, 0, 50, 1.2, (1,1,1), "center", "top", "center", "top");
	self.streamerSystem_HUD_followPlayerName.alpha = 0;

	saved_player_last = undefined;

	for(;;)
	{
		wait level.frame;

		// All needs to be removed (changed team)
		if (self.pers["team"] != "streamer")
			break;

		if (!self.streamerSystem_freeSpectating)
			continue;

		saved_dist2D = 0;
		saved_player = undefined;

		eye = self maps\mp\gametypes\global\player::getEyeOrigin();
		angles = self getPlayerAngles();

		players = getentarray("player", "classname");
		for(i = 0; i < players.size; i++)
		{
			player = players[i];
			if (player == self || !(player.pers["team"] == "allies" || player.pers["team"] == "axis") || !isAlive(player))
				continue;

			dist3D = distance(self.origin, player.origin);
			if (dist3D >= 1000)
				continue;

			// Position of the name over the head on the screen (640x480)
			point = maps\mp\gametypes\global\hud_system::WorldToScreen(eye, angles, player.headTag.origin + (0, 0, 25), 1);
			x = point[0];
			y = point[1];

			// If name is somewhere in rectangle around center
			if ((x > 160 && x < 480 && y > 120 && y < 360) || (dist3D < 300 && x > 160 && x < 480))
			{
				dist2D = distance((x, y, 0), (320, 240, 0));

				if (!isDefined(saved_player) || dist2D < saved_dist2D)
				{
					saved_dist2D = dist2D;
					saved_player = player;
				}
			}
		}

		time = 0.1;

		if (isDefined(saved_player))
		{
			if (isDefined(saved_player_last) && saved_player_last != saved_player)
			{
				self.streamerSystem_HUD_followPlayerName fadeOverTime(time);
				self.streamerSystem_HUD_followPlayerName.alpha = 0;
				wait level.fps_multiplier * time;
			}
			if (!isDefined(saved_player_last) || saved_player_last != saved_player)
			{
				self.streamerSystem_HUD_followPlayerName SetPlayerNameString(saved_player);
				self.streamerSystem_HUD_followPlayerName fadeOverTime(time);
				self.streamerSystem_HUD_followPlayerName.alpha = 1;
				wait level.fps_multiplier * time;
			}
		}
		else if (isDefined(saved_player_last))
		{
			self.streamerSystem_HUD_followPlayerName fadeOverTime(time);
			self.streamerSystem_HUD_followPlayerName.alpha = 0;
			wait level.fps_multiplier * time;
		}

		saved_player_last = saved_player;

		self.streamerSystem_playerToFollow = saved_player;
	}

	self.streamerSystem_HUD_followPlayerName destroy2();
	self.streamerSystem_HUD_followPlayerName = undefined;
	self.streamerSystem_playerToFollow = undefined;
}
