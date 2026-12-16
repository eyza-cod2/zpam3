#include maps\mp\gametypes\global\_global;

// Snowman event in ready-up, enabled by scr_event_snowman (global/cvars.gsc)
// Snowman head: a player killed by a snowball of the snowman (_snowman.gsc) spawns with it, and wears it during
// every ready-up of the map until he loses it. One model over his own head and helmet: the head of a snowman with a carrot nose, a Santa hat (allies: red, axis:
// green) and a scarf. A rigid model with the bone j_head, attached like the stock helmets (which have j_helmet): it
// follows the head of the player in every animation.
// The player wearing it looks out of it: a picture of snow with two holes for the eyes covers his screen
// (materials/zpam_snowman_mask, a HUD element), as long as he lives.
// He takes the head off by holding the use key for level.snowman_head_throwTime (a short press is still his ready
// status: _readyup.gsc asks useHeld). Killed by anything but the snowman, he loses it.
// As long as he wears it he has snowballs to throw (_snowman_snowball.gsc), and does not fly with his grenades
// (strat.gsc, Watch_Grenade_Throw).
// Nothing that affects the match: at the end of ready-up it is detached.
// Models are generated (by a tool outside the repository)

init()
{
	// Models are precached only when the event is enabled at the map start
	if (game["firstInit"])
	{
		game["snowman_costume_precached"] = maps\mp\gametypes\_snowman::isAllowed();

		if (game["snowman_costume_precached"])
		{
			precacheModel("xmodel/zpam_snowman_costume_allies");
			precacheModel("xmodel/zpam_snowman_costume_axis");
			precacheShader("zpam_snowman_mask");
		}
	}

	level.snowman_head_throwTime = 0.5;	// seconds the use key is held to take the head off

	addEventListener("onSpawnedPlayer", ::onSpawnedPlayer);
	addEventListener("onPlayerKilling", ::onPlayerKilling);
}

isEnabled()
{
	return maps\mp\gametypes\_snowman::isAllowed() && isDefined(game["snowman_costume_precached"]) && game["snowman_costume_precached"];
}

// Called from _readyup::Start_Readyup_Mode, also when ready-up is started in the middle of the game (timeout)
readyupStarted()
{
	if (!isEnabled())
		return;

	// Players that are already alive (timeout)
	players = getentarray("player", "classname");
	for(i = 0; i < players.size; i++)
	{
		if (players[i].sessionstate == "playing" && players[i] hasHead())
			players[i] attachHead();
	}

	level waittill("rupover");

	// Map restart removes the heads, but ready-up in timeout does not restart the map
	players = getentarray("player", "classname");
	for(i = 0; i < players.size; i++)
		players[i] detachHead();
}

onSpawnedPlayer()
{
	// The spawn sets the player model again, which detaches all models
	self.snowman_head = undefined;

	if (level.in_readyup && isEnabled() && self hasHead())
		self attachHead();
}

// self is player who is being killed: by a snowball of the snowman (_snowman::throwHit) he gets the snowman head
// for his next spawn, by anything else he loses the one he wears
onPlayerKilling(eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration)
{
	if (!level.in_readyup || !isEnabled())
		return;

	if (isDefined(self.snowman_kill))
	{
		self.pers["snowman_head"] = true;
		self playSound("zpam_snowman_head");
		maps\mp\gametypes\_snowman::debug(self.name + " earned the snowman head");
		return;
	}

	if (!isDefined(self.snowman_head))
		return;
	self.pers["snowman_head"] = false;
	self detachHead();
}

// self is player: he has a snowman head (not lost yet)
hasHead()
{
	return isDefined(self.pers["snowman_head"]) && self.pers["snowman_head"];
}

// self is player who pressed the use key in ready-up, called from _readyup.gsc before it changes his ready status.
// Wearing the snowman head he may be holding the key to take the head off: this waits to see. Returns true when he
// held it long enough and the head is off (his ready status stays), false for a short press (the key may be up
// again by then: self.snowman_head_pressed tells _readyup.gsc it was pressed), or without the head.
useHeld()
{
	self.snowman_head_pressed = undefined;
	if (!isDefined(self.snowman_head) || self.sessionstate != "playing")
		return false;

	for(held = 0; held < level.snowman_head_throwTime; held += level.frame)
	{
		wait level.frame;
		if (!self useButtonPressed() || !isDefined(self.snowman_head) || self.sessionstate != "playing")
		{
			self.snowman_head_pressed = true;	// a short press: the key is up again, but it was pressed
			return false;
		}
	}

	self.pers["snowman_head"] = false;
	self detachHead();
	self playSound("zpam_snowman_head");
	return true;
}

attachHead()
{
	if (isDefined(self.snowman_head))
		return;

	model = undefined;
	if (self.pers["team"] == "allies")
		model = "xmodel/zpam_snowman_costume_allies";
	else if (self.pers["team"] == "axis")
		model = "xmodel/zpam_snowman_costume_axis";
	if (!isDefined(model))
		return;
	if (self getAttachSize() >= 6)	// MAX_MODEL_ATTACHMENTS (head and helmet use 2, other mods may attach more)
	{
		maps\mp\gametypes\_snowman::debug(self.name + ": snowman head not attached, " + self getAttachSize() + " models attached already");
		return;
	}

	// Rigid model with the bone j_head of the attached head model
	self attach(model, "", true);
	self.snowman_head = model;

	self thread maskThink();
}

// self is player wearing the snowman head: the mask covers his screen (under the rest of the HUD) until he takes the
// head off or dies
maskThink()
{
	self endon("disconnect");

	if (isDefined(self.snowman_mask))
		return;
	self.snowman_mask = addHUDClient(self, 0, 0, undefined, (1, 1, 1), "left", "top", "fullscreen", "fullscreen");
	self.snowman_mask.sort = -10;
	self.snowman_mask.foreground = false;
	self.snowman_mask.archived = false;	// not for his spectators and killcam
	self.snowman_mask setShader("zpam_snowman_mask", 640, 480);

	while (isDefined(self.snowman_head) && self.sessionstate == "playing")
		wait level.frame;

	self.snowman_mask destroy2();
	self.snowman_mask = undefined;
}

detachHead()
{
	if (!isDefined(self.snowman_head))
		return;

	self detach(self.snowman_head, "");
	self.snowman_head = undefined;
}
