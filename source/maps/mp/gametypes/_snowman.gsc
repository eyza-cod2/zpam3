#include maps\mp\gametypes\global\_global;

// Snowman event in ready-up, enabled by scr_event_snowman (global/cvars.gsc): playing in the snow
// Only where it is winter when this version is out (see isAllowed): not in the South American pam modes.
//
// The aim trainer poster in both spawns of the zPAM maps (a brush on the ground, targetname trainer_activator, with a
// damage trigger over it, targetname trainer_activator_damage) is hidden during ready-up. A heap of snow lies on it
// (xmodel/zpam_snowman_mound) and a snowman stands on the heap, looking at the players spawning there, with snow falling
// around. It is made of three models the script moves: its body (xmodel/zpam_snowman_body), its head with the scarf
// (xmodel/zpam_snowman_head) and its right arm (xmodel/zpam_snowman_arm).
//
// The snowman fights back. Every hit (a shot of any weapon - a little snow flies where the bullet goes in - or a
// snowball, _snowman_snowball.gsc) pushes it: it wobbles on its heap, and the player gets his hit marker. It gets
// angry at the player who hits it: it turns to him wherever he stands, its head first, keeps following him, and
// throws a snowball at him right away - and another one every level.snowman_throwDelay as long as he goes on. It
// throws well: to where he will be when the snowball gets there, by how he moves. Left alone for
// level.snowman_calmTime it calms down and turns back.
// A player hit by a snowball of the snowman is hurt, nothing else. Killed by one, he becomes a snowman: he spawns
// with a snowman head (_snowman_costume.gsc: he wears it, and has snowballs to throw). That is the only way to get
// one.
//
// Both spots (one in each spawn) work on their own. Nothing that affects the match, everything is removed at the end
// of ready-up.
// A script model can not be damaged: the shots are the players firing (clip ammo drops) with the snowman in the line
// of fire - the balls of level.snowman_balls, which follow its animation - and nothing in the way. The damage
// trigger of the poster is moved away for the ready-up (it is a box, not a snowman).
// Engine limits: effects (64, the event loads 4), entities (1024, see canSpawnEntities), models attached to a player
// (6, see _snowman_costume::attachHead).
// The models and effects are generated (by a tool outside the repository)
//
// In this file: the event in ready-up, the snowman, the hits, its anger and its throws, its animation, math, the
// spots of the maps.

init()
{
	// Models and effects are precached only when the event is enabled at the map start
	if (game["firstInit"])
	{
		game["snowman_precached"] = isAllowed() && getSpots().size > 0;

		if (game["snowman_precached"])
		{
			precacheModel("xmodel/zpam_snowman_mound");
			precacheModel("xmodel/zpam_snowman_body");
			precacheModel("xmodel/zpam_snowman_head");
			precacheModel("xmodel/zpam_snowman_arm");
			game["snowman_fx_hit"] = loadfx("fx/zpam/snowman_snow_hit.efx");	// a bullet hits the snowman
			game["snowman_fx_snowfall"] = loadfx("fx/zpam/snowman_snowfall.efx");
		}
	}

	// The snowman gets angry at the player who hits it, and throws snowballs at him
	level.snowman_throwDelay = 1200;	// ms between its throws at least
	level.snowman_calmTime = 4000;	// ms without a hit of him: it calms down and turns back
	level.snowman_throwRange = 1000;	// at a player this far at most
	level.snowman_throwSpeed = 600;	// of its snowball
	level.snowman_throwDamage = 10;	// HP taken from the player it hits

	// The sizes of the generated models (the generator: SNOWMAN_SCALE, SNOWMAN_ARM), above the origin of the snowman
	level.snowman_moundHeight = 9;	// the snowman stands this high on its heap of snow
	level.snowman_neckHeight = 46;	// its head turns and leans here
	level.snowman_shoulderRight = 9.2;	// the shoulder of its right arm: to the right
	level.snowman_shoulderHeight = 37.6;	// and up
	level.snowman_mitten = (0, -18.8, 13.6);	// the mitten of its right arm from that shoulder (forward, left, up)
	// The snowman for the hits, as balls (a little more than the models for their lumps): each on a part of it - its
	// body, its head, its right arm (around its shoulder) - at an offset there (forward, left, up)
	level.snowman_balls = [];
	addSnowmanBall("body", (0, 0, 15.2), 16.5);	// bottom
	addSnowmanBall("body", (0.5, -0.3, 35.2), 11.7);	// middle
	addSnowmanBall("body", (0.4, 14.6, 41.4), 2.4);	// its left arm, from the shoulder
	addSnowmanBall("body", (0.8, 20, 45.2), 2.4);
	addSnowmanBall("body", (0.6, 24, 49.4), 2.4);
	addSnowmanBall("body", (0.4, 28.5, 54.1), 3);	// its mitten
	addSnowmanBall("head", (0, 0, 52.6), 6.9);
	addSnowmanBall("head", (0, 0, 58.5), 6.5);	// the brim of its hat
	addSnowmanBall("head", (0, 0, 62), 5.2);
	addSnowmanBall("head", (0, 0, 64.5), 5);
	addSnowmanBall("arm", (0.4, -5.4, 3.2), 2.4);
	addSnowmanBall("arm", (0.8, -10.8, 6.4), 2.4);
	addSnowmanBall("arm", (0.2, -14.8, 10), 2.4);
	addSnowmanBall("arm", (-0.4, -19.3, 14.1), 3);	// its mitten

	// The engine has 1024 entities, one more ends the map ("G_Spawn: no free entities"). A deleted entity is free again
	// only after a second, and the grenades spawned by the engine are not counted: keep a margin
	level.snowman_entitiesMax = 1024 - 160;
	level.snowman_spots = [];	// the spots with a snowman in this ready-up
}

addSnowmanBall(part, offset, radius)
{
	ball = spawnstruct();
	ball.part = part;
	ball.offset = offset;
	ball.radius = radius;
	level.snowman_balls[level.snowman_balls.size] = ball;
}

// The event may run on this server: it is turned on, and it is winter there. This version comes out in December:
// winter in Europe (the pam modes without a region) and in North America (pam_mode with "na", as comp_na), summer in
// South America ("sa"), where the event stays off. The scripts can not ask for the date: the season is this list.
// Also asked by _snowman_costume.gsc and _snowman_snowball.gsc.
isAllowed()
{
	if (!level.scr_event_snowman)
		return false;
	return !maps\mp\gametypes\global\rules::PAMModeContains("sa");
}

isEnabled()
{
	return isAllowed() && isDefined(game["snowman_precached"]) && game["snowman_precached"];
}

// Debug log of the Snowman event, enabled by the cvar debug_snowman (global/developer.gsc): printed to all players
// and to the server console
debug(text)
{
	if (!isDefined(level.debug_snowman) || !level.debug_snowman)
		return;
	iprintln("^2SNOWMAN ^7" + text);
	println("SNOWMAN " + text);
}

// Entities of the event can be spawned: count more entities stay under the limit of the engine
canSpawnEntities(count)
{
	return getentarray().size + count <= level.snowman_entitiesMax;
}


// ---------------------------------------------------------------------------------------------------------------
// The event in ready-up
// ---------------------------------------------------------------------------------------------------------------

// Called from _readyup::Start_Readyup_Mode, also when ready-up is started in the middle of the game (timeout)
readyupStarted()
{
	if (!isEnabled())
		return;

	spots = getSpots();

	// Aim trainer brushes and their damage triggers (deleted by _aim_trainer.gsc when the map starts out of ready-up)
	brushes = getentarray("trainer_activator", "targetname");
	triggers = getentarray("trainer_activator_damage", "targetname");
	if (!brushes.size || !triggers.size)
	{
		debug("no aim trainer poster in the map: " + brushes.size + " brushes, " + triggers.size + " damage triggers");
		return;
	}
	debug("ready-up: " + spots.size + " spots, " + triggers.size + " damage triggers");

	for(i = 0; i < brushes.size; i++)
		brushes[i] hide();
	// The damage triggers of the posters are out of the way: a box around the snowman that takes the shots (with the
	// hit marker and the hint of the aim trainer) and stops the traces
	for(i = 0; i < triggers.size; i++)
	{
		triggers[i].snowman_origin = triggers[i].origin;
		triggers[i].origin = triggers[i].origin - (0, 0, 10000);
	}

	for(i = 0; i < spots.size; i++)
	{
		spawnSnowman(spots[i]);
		if (canSpawnEntities(1))
			spots[i].snowfall = playLoopedFx(game["snowman_fx_snowfall"], 1, spots[i].ground, 0, (0, 0, 1), (1, 0, 0));
	}
	level.snowman_spots = spots;
	level thread shotsThink(spots);

	level waittill("rupover");

	// Map restart removes everything, but ready-up in timeout does not restart the map
	level.snowman_spots = [];
	for(i = 0; i < brushes.size; i++)
	{
		if (isDefined(brushes[i]))
			brushes[i] show();
	}
	for(i = 0; i < triggers.size; i++)
	{
		if (isDefined(triggers[i]) && isDefined(triggers[i].snowman_origin))
		{
			triggers[i].origin = triggers[i].snowman_origin;
			triggers[i].snowman_origin = undefined;
		}
	}
	for(i = 0; i < spots.size; i++)
	{
		if (isDefined(spots[i].mound))
			spots[i].mound delete();
		if (isDefined(spots[i].snowman))
			spots[i].snowman delete();
		if (isDefined(spots[i].head))
			spots[i].head delete();
		if (isDefined(spots[i].arm))
			spots[i].arm delete();
		if (isDefined(spots[i].snowfall))
			spots[i].snowfall delete();
	}
}


// ---------------------------------------------------------------------------------------------------------------
// The snowman
// ---------------------------------------------------------------------------------------------------------------

// The heap of snow on the poster of the spot and the snowman on it (not solid: the players walk through the snow)
spawnSnowman(spot)
{
	if (!canSpawnEntities(5))
	{
		debug("spot " + spot.index + ": no snowman, too many entities");
		return;
	}
	spot.mound = spawn("script_model", spot.ground);
	spot.mound setModel("xmodel/zpam_snowman_mound");
	spot.mound.angles = (0, spot.angles[1], 0);
	spot.mound notsolid();

	spot.snowmanOrigin = spot.ground + (0, 0, level.snowman_moundHeight);
	spot.homeYaw = getSpawnsYaw(spot);	// where it looks by default
	angles = (0, spot.homeYaw, 0);

	// Its body, its head (turned in its neck) and its right arm (turned in its shoulder): all not solid (a script
	// model stops bullets, CONTENTS_CLIPSHOT: the shots fly through)
	spot.snowman = spawnPart("xmodel/zpam_snowman_body", spot.snowmanOrigin, angles);
	spot.head = spawnPart("xmodel/zpam_snowman_head", spot.snowmanOrigin, angles);
	spot.arm = spawnPart("xmodel/zpam_snowman_arm", getShoulder(spot, angles), angles);

	// Its anger (snowmanHit, angerThink): spot.target is the player it is angry at, hit by him at spot.hitTime
	spot.targetVel = (0, 0, 0);	// how he moves
	spot.throwWanted = false;	// it throws as soon as it looks at him
	// Its throw is going on: since spot.throwStart, at spot.throwPlayer, spot.thrown when the snowball is gone
	spot.throwing = false;

	// The state of its animation (animThink): where its head and its body look and how fast they turn (degrees, not
	// wrapped: they turn on the same way around), how it leans by the hits (to where in the map, degrees, as a flat
	// vector) and how its head leans more than that
	spot.headYaw = spot.homeYaw;
	spot.headVel = 0;
	spot.bodyYaw = spot.homeYaw;
	spot.bodyVel = 0;
	spot.tilt = (0, 0, 0);
	spot.tiltVel = (0, 0, 0);
	spot.nod = (0, 0, 0);
	spot.nodVel = (0, 0, 0);

	// Its pose now, for the hits (getBallCenter)
	spot.bodyAngles = angles;
	spot.headOrigin = spot.snowmanOrigin;
	spot.headAngles = angles;
	spot.shoulder = spot.arm.origin;
	spot.armAngles = angles;

	level thread animThink(spot);
}

spawnPart(model, origin, angles)
{
	part = spawn("script_model", origin);
	part setModel(model);
	part.angles = angles;
	part notsolid();
	return part;
}

// The shoulder of the right arm of the snowman whose body has the angles
getShoulder(spot, angles)
{
	return spot.snowmanOrigin + vecScale(anglesToRight(angles), level.snowman_shoulderRight)
		+ vecScale(anglesToUp(angles), level.snowman_shoulderHeight);
}

// The point at the offset (forward, left, up) from the origin of a model with the angles
getPartPoint(origin, angles, offset)
{
	return origin + vecScale(anglesToForward(angles), offset[0]) - vecScale(anglesToRight(angles), offset[1])
		+ vecScale(anglesToUp(angles), offset[2]);
}

// The middle of a ball of the snowman of the spot, where its animation has it now
getBallCenter(spot, ball)
{
	if (ball.part == "head")
		return getPartPoint(spot.headOrigin, spot.headAngles, ball.offset);
	if (ball.part == "arm")
		return getPartPoint(spot.shoulder, spot.armAngles, ball.offset);
	return getPartPoint(spot.snowmanOrigin, spot.bodyAngles, ball.offset);
}

// The snowman looks at the players spawning next to it: the yaw from the spot to the middle of the Search and Destroy
// spawn points around it (the posters are in the SD spawns; the spawn points of all game types are in the map), of
// those of the other game types when there are none, else the direction of the poster
getSpawnsYaw(spot)
{
	classnames = [];
	classnames[0] = "mp_sd_spawn_attacker";
	classnames[1] = "mp_sd_spawn_defender";
	dir = getSpawnsDir(spot, classnames);
	if (!isDefined(dir))
	{
		classnames = [];
		classnames[0] = "mp_tdm_spawn";
		classnames[1] = "mp_dm_spawn";
		classnames[2] = "mp_ctf_spawn_allied";
		classnames[3] = "mp_ctf_spawn_axis";
		dir = getSpawnsDir(spot, classnames);
	}
	if (!isDefined(dir))
		return spot.angles[1];

	return getYawTo(dir, (0, 0, 0));
}

// Flat direction from the spot to the middle of the spawn points of the class names around it, undefined when there are none
getSpawnsDir(spot, classnames)
{
	sum = (0, 0, 0);
	count = 0;
	for(i = 0; i < classnames.size; i++)
	{
		spawns = getentarray(classnames[i], "classname");
		for(j = 0; j < spawns.size; j++)
		{
			if (distance(spawns[j].origin, spot.ground) > 900)
				continue;
			sum = sum + spawns[j].origin;
			count++;
		}
	}
	if (count == 0)
		return undefined;

	middle = vecScale(sum, 1 / count);
	dir = (middle[0] - spot.ground[0], middle[1] - spot.ground[1], 0);
	if (vectordot(dir, dir) < 16 * 16)
		return undefined;	// the snowman stands in the middle of them
	return dir;
}


// ---------------------------------------------------------------------------------------------------------------
// The hits
// ---------------------------------------------------------------------------------------------------------------

// Shots at the snowmen: a player fires (the clip of the weapon in hands drops) with one in the line of fire, nothing
// in the way
shotsThink(spots)
{
	level endon("rupover");

	lastWeapon = [];	// by entity number
	lastClip = [];

	for(;;)
	{
		wait level.frame;

		players = getentarray("player", "classname");
		for(i = 0; i < players.size; i++)
		{
			player = players[i];
			num = player getEntityNumber();

			weapon = "none";
			clip = -1;
			if (player.sessionstate == "playing")
			{
				weapon = player getcurrentweapon();
				if (weapon != "none" && weapon == player getweaponslotweapon("primary"))
					clip = player getweaponslotclipammo("primary");
				else if (weapon != "none" && weapon == player getweaponslotweapon("primaryb"))
					clip = player getweaponslotclipammo("primaryb");
			}

			// Holding attack is not a shot: empty clip, reloading, switching weapons, a weapon still rechambering
			fired = isDefined(lastWeapon[num]) && lastWeapon[num] == weapon && clip >= 0 && clip < lastClip[num];
			lastWeapon[num] = weapon;
			lastClip[num] = clip;
			if (!fired)
				continue;

			eye = player maps\mp\gametypes\global\player::getEyeOrigin();
			forward = anglesToForward(player getPlayerAngles());
			for(j = 0; j < spots.size; j++)
			{
				if (isDefined(spots[j].snowman) && shotHits(player, eye, forward, spots[j]))
					snowmanHit(spots[j], player, spots[j].hitPoint, spots[j].hitNormal);
			}
		}
	}
}

// The shot of the player from his eye along the direction hits the snowman of the spot: the first of its balls the
// line goes into, no wall in the way. Sets spot.hitPoint and spot.hitNormal (out of the ball there).
shotHits(player, eye, forward, spot)
{
	best = undefined;
	for(i = 0; i < level.snowman_balls.size; i++)
	{
		ball = level.snowman_balls[i];
		center = getBallCenter(spot, ball);
		along = vectorDot(center - eye, forward);
		if (along <= 0)
			continue;
		off = distanceSquared(center, eye) - along * along;	// squared distance of the line from the center
		if (off > ball.radius * ball.radius)
			continue;
		enter = along - squareRoot(ball.radius * ball.radius - off);
		if (enter < 0)
			enter = 0;
		if (isDefined(best) && enter >= best)
			continue;
		best = enter;
		spot.hitPoint = eye + vecScale(forward, enter);
		spot.hitNormal = vectornormalize(spot.hitPoint - center + (0, 0, 0.01));
	}
	if (!isDefined(best))
		return false;

	trace = bulletTrace(eye, spot.hitPoint, false, player);
	return trace["fraction"] == 1 || distance(eye, trace["position"]) > best - 4;
}

// Called from _snowman_snowball.gsc for a flying snowball that moved from one point to the other: the spot whose
// snowman it flew into (one of its balls), undefined when none. Sets spot.hitPoint and spot.hitNormal.
getSnowmanAt(from, to)
{
	path = to - from;
	length = vectorDot(path, path);
	for(i = 0; i < level.snowman_spots.size; i++)
	{
		spot = level.snowman_spots[i];
		if (!isDefined(spot.snowman))
			continue;
		for(j = 0; j < level.snowman_balls.size; j++)
		{
			ball = level.snowman_balls[j];
			center = getBallCenter(spot, ball);
			// The point of the path nearest to the center of the ball
			k = 0;
			if (length > 0.01)
				k = vectorDot(center - from, path) / length;
			if (k < 0)
				k = 0;
			if (k > 1)
				k = 1;
			point = from + vecScale(path, k);
			if (distance(point, center) > ball.radius + 2)	// and the size of the snowball
				continue;
			spot.hitNormal = vectornormalize(point - center + (0, 0, 0.01));
			spot.hitPoint = center + vecScale(spot.hitNormal, ball.radius);
			return spot;
		}
	}
	return undefined;
}

// The snowman of the spot was hit by the player: by a shot at the point (a little snow flies out of it there, along
// the normal), or by a snowball (no point: it bursts by itself, _snowman_snowball.gsc). He gets his hit marker,
// the hit pushes it (it wobbles, see wobbleThink), it gets angry at him and throws a snowball at him.
snowmanHit(spot, player, point, normal)
{
	player thread maps\mp\gametypes\_damagefeedback::updateDamageFeedback(undefined);

	// Pushed away from him, its head more: by a snowball, and by a shot in the head
	push = vectornormalize((spot.snowmanOrigin[0] - player.origin[0], spot.snowmanOrigin[1] - player.origin[1], 0));
	side = (0 - push[1], push[0], 0);
	power = 150;
	nod = 110;
	if (isDefined(point))
	{
		playfx(game["snowman_fx_hit"], point, normal);
		spot.snowman playSound("zpam_snowman_hit");
		power = 110;
		nod = 60;
		if (point[2] > spot.snowmanOrigin[2] + 45)
			nod = 150;
	}
	spot.tiltVel = spot.tiltVel + vecScale(push, power) + vecScale(side, randomfloatrange(-0.15, 0.15) * power);
	spot.nodVel = spot.nodVel + vecScale(push, nod) + vecScale(side, randomfloatrange(-0.2, 0.2) * nod);

	if (!canThrowAt(spot, player))
		return;

	// Angry at him - not while it is busy with another player: one who still hits it, or one it is winding up to
	// throw at (it lets that snowball go first)
	now = gettime();
	windingUp = spot.throwing && !spot.thrown;
	if (!isDefined(spot.target) || (spot.target != player && now - spot.hitTime > 1000 && !windingUp))
	{
		debug("spot " + spot.index + ": the snowman is angry at " + player.name);
		spot.target = player;
	}
	if (spot.target != player)
		return;
	spot.hitTime = now;
	spot.throwWanted = true;
}


// ---------------------------------------------------------------------------------------------------------------
// Its anger and its throws
// ---------------------------------------------------------------------------------------------------------------

// The snowman of the spot can throw a snowball at the player: not too near, not too far - wherever he stands
canThrowAt(spot, player)
{
	if (!isDefined(spot.arm) || player.sessionstate != "playing")
		return false;
	dist = distance((player.origin[0], player.origin[1], 0), (spot.snowmanOrigin[0], spot.snowmanOrigin[1], 0));
	return dist >= 48 && dist <= level.snowman_throwRange;
}

// One frame of the anger of the snowman of the spot: left alone it calms down; else it follows how the player it is
// angry at moves, and starts the throw that is wanted when it looks at him
angerThink(spot, dt)
{
	if (!isDefined(spot.target))
		return;

	if (!isPlayer(spot.target) || !canThrowAt(spot, spot.target) || gettime() - spot.hitTime > level.snowman_calmTime)
	{
		debug("spot " + spot.index + ": the snowman calms down");
		spot.target = undefined;
		spot.targetLast = undefined;
		spot.throwWanted = false;
		return;
	}

	// How he moves (flat), for the throw
	if (isDefined(spot.targetLast) && spot.targetLast == spot.target)
	{
		moved = spot.target.origin - spot.targetOrigin;
		spot.targetVel = vecScale(spot.targetVel, 0.5) + vecScale((moved[0], moved[1], 0), 0.5 / dt);
	}
	else
		spot.targetVel = (0, 0, 0);
	spot.targetLast = spot.target;
	spot.targetOrigin = spot.target.origin;

	delta = angleDelta(getYawTo(spot.target.origin, spot.snowmanOrigin), spot.bodyYaw);
	if (spot.throwWanted && !spot.throwing && delta > -40 && delta < 40
		&& (!isDefined(spot.throwStart) || gettime() - spot.throwStart >= level.snowman_throwDelay))
	{
		spot.throwWanted = false;
		spot.throwPlayer = spot.target;
		spot.throwStart = gettime();
		spot.thrown = false;
		spot.throwing = true;
	}
}

// The snowman of the spot lets its snowball go, from the point (flown by _snowman_snowball.gsc): to where the player
// will be when it gets there, moving on as he does
throwRelease(spot, from)
{
	player = spot.throwPlayer;
	if (!isDefined(player) || !isPlayer(player) || !canThrowAt(spot, player))
		return;

	vel = (0, 0, 0);
	if (isDefined(spot.targetLast) && spot.targetLast == player)
		vel = spot.targetVel;
	chest = player maps\mp\gametypes\global\player::getEyeOrigin() - (0, 0, 18);
	target = chest;
	time = 0.2;
	for(i = 0; i < 4; i++)
	{
		time = distance(from, target) / level.snowman_throwSpeed;
		if (time < 0.2)
			time = 0.2;
		target = chest + vecScale(vel, time);
	}
	velocity = vecScale(target - from, 1 / time) + (0, 0, 0.5 * getcvarfloat("g_gravity") * time);
	debug("spot " + spot.index + ": the snowman throws a snowball at " + player.name);
	maps\mp\gametypes\_snowman_snowball::snowmanThrow(spot, from, velocity);
}

// Called from _snowman_snowball.gsc: a snowball thrown by the snowman of the spot hit the player at the point, flying
// along the direction. It hurts (straight by the engine as the snowballs of the players). Killed by it, he becomes a
// snowman: _snowman_costume.gsc gives him the snowman head when it sees self.snowman_kill in his death,
// and he spawns with it.
throwHit(spot, player, point, dir)
{
	debug("spot " + spot.index + ": the snowball of the snowman hit " + player.name);
	means = "MOD_PROJECTILE";
	if (player.health <= level.snowman_throwDamage)
	{
		player.snowman_kill = true;
		iprintln(player.name + "^7 was knocked out by the snowman and became one");
		// Ready-up handles (and respawns) only the players who killed themselves, see _readyup::onPlayerKilling
		means = "MOD_SUICIDE";
	}
	player finishPlayerDamage(player, player, level.snowman_throwDamage, 0, means, level.snowman_snowball_weapon, point, dir, "none", 0);
	if (isDefined(player))
		player.snowman_kill = undefined;
}


// ---------------------------------------------------------------------------------------------------------------
// Its animation
// ---------------------------------------------------------------------------------------------------------------

// The animation of the snowman of the spot: every frame its three parts are moved to the pose of that frame (by
// movers that take the frame, the players see it smooth)
// - It looks at the player it is angry at, else to where it looks by default (lookThink)
// - The hits push it: it leans away and comes back upright (wobbleThink)
// - Its throw (getThrowPose)
// Its head stays on its neck and its arm in its shoulder however the body leans.
animThink(spot)
{
	level endon("rupover");

	for(;;)
	{
		wait level.frame;
		dt = level.frame;

		angerThink(spot, dt);
		lookThink(spot, dt);
		wobbleThink(spot, dt);
		pose = getThrowPose(spot);

		// The pose: its body turns by the twist of the throw and leans with it, its head keeps looking at the player
		// and leans less into the throw
		yaw = spot.bodyYaw + pose.twist;
		forward = anglesToForward((0, yaw, 0));
		tilt = spot.tilt + vecScale(forward, pose.lean);
		spot.bodyAngles = tiltAngles(tilt, yaw, 0, 0);
		spot.headAngles = tiltAngles(spot.tilt + spot.nod + vecScale(forward, pose.lean * 0.5), spot.headYaw + pose.twist * 0.3, 0, 0);
		neck = spot.snowmanOrigin + vecScale(anglesToUp(spot.bodyAngles), level.snowman_neckHeight);
		spot.headOrigin = neck - vecScale(anglesToUp(spot.headAngles), level.snowman_neckHeight);
		spot.armAngles = tiltAngles(tilt, yaw, pose.armPitch, pose.armRoll);
		spot.shoulder = getShoulder(spot, spot.bodyAngles);

		poseTo(spot.snowman, spot.snowmanOrigin, spot.bodyAngles, dt);
		poseTo(spot.head, spot.headOrigin, spot.headAngles, dt);
		poseTo(spot.arm, spot.shoulder, spot.armAngles, dt);

		// The snowball leaves its mitten
		if (pose.release)
			throwRelease(spot, getPartPoint(spot.shoulder, spot.armAngles, level.snowman_mitten));
	}
}

// One frame of where the snowman of the spot looks: at the player it is angry at, else to where it looks by default.
// Its head turns there fast, not more than 80 degrees from its body, and its body follows it slower - on the same
// way around, also to a player behind it. Both speed up and slow down (springs).
lookThink(spot, dt)
{
	look = spot.homeYaw;
	headK = 30;	// stiffness and damping of the springs: calm it turns slowly
	headC = 11;
	bodyK = 12;
	bodyC = 6.5;
	if (isDefined(spot.target))
	{
		look = getYawTo(spot.target.origin, spot.snowmanOrigin);
		headK = 150;
		headC = 24;
		bodyK = 45;
		bodyC = 11.5;
	}
	look = spot.headYaw + angleDelta(look, spot.headYaw);	// the short way for the head, the body goes the same way

	spot.bodyVel = (spot.bodyVel + (look - spot.bodyYaw) * bodyK * dt) * springDamp(bodyK, bodyC, dt);
	spot.bodyYaw += spot.bodyVel * dt;
	if (look > spot.bodyYaw + 80)
		look = spot.bodyYaw + 80;
	if (look < spot.bodyYaw - 80)
		look = spot.bodyYaw - 80;
	spot.headVel = (spot.headVel + (look - spot.headYaw) * headK * dt) * springDamp(headK, headC, dt);
	spot.headYaw += spot.headVel * dt;
}

// One frame of the push of the hits on the snowman of the spot (snowmanHit sets it going): it leans away and comes
// back upright, its head more than its body. Springs damped so much that it is upright again in about half a second,
// swinging over only once and a little.
wobbleThink(spot, dt)
{
	spot.tiltVel = vecScale(spot.tiltVel - vecScale(spot.tilt, 160 * dt), springDamp(160, 15, dt));
	spot.tilt = limitLength(spot.tilt + vecScale(spot.tiltVel, dt), 14);
	spot.nodVel = vecScale(spot.nodVel - vecScale(spot.nod, 110 * dt), springDamp(110, 12, dt));
	spot.nod = limitLength(spot.nod + vecScale(spot.nodVel, dt), 12);
}

// The throw of the snowman of the spot now (angerThink starts it): it winds up - leans back, its right shoulder
// back, its arm up and behind it - whips forward and lets the snowball go over its head, and comes upright again.
// Returns how its body turns (twist, to the left) and leans forward (degrees), its arm in its shoulder (pitch: forward
// and down, roll: below 0 up), and release: true in the frame the snowball goes.
getThrowPose(spot)
{
	pose = spawnstruct();
	pose.twist = 0;
	pose.lean = 0;
	pose.armPitch = 0;
	pose.armRoll = 0;
	pose.release = false;
	if (!spot.throwing)
		return pose;

	time = (gettime() - spot.throwStart) / 1000;
	if (time < 0.25)	// winding up
	{
		k = smooth(time / 0.25);
		pose.armRoll = -45 * k;
		pose.armPitch = -60 * k;
		pose.twist = -30 * k;
		pose.lean = -10 * k;
	}
	else if (time < 0.38)	// the throw, faster and faster
	{
		k = (time - 0.25) / 0.13;
		k = k * k;
		pose.armRoll = -45 + 15 * k;
		pose.armPitch = -60 + 140 * k;
		pose.twist = -30 + 55 * k;
		pose.lean = -10 + 24 * k;
	}
	else if (time < 0.9)	// upright again
	{
		k = 1 - smooth((time - 0.38) / 0.52);
		pose.armRoll = -30 * k;
		pose.armPitch = 80 * k;
		pose.twist = 25 * k;
		pose.lean = 14 * k;
	}
	else
		spot.throwing = false;

	if (!spot.thrown && time >= 0.33)
	{
		spot.thrown = true;
		pose.release = true;
	}
	return pose;
}

// The entity moves to the origin and turns to the angles in the time. Called every frame: the mover of the last
// frame may not be finished for the script yet (the game moves the entities after the scripts, the origin and the
// angles it keeps are behind, and a new mover would start from there again and again - the players would see it jump
// back every frame). So the entity is first put where the last mover ends, and the new one starts from there.
poseTo(ent, origin, angles, time)
{
	if (isDefined(ent.poseOrigin))
	{
		ent.origin = ent.poseOrigin;
		ent.angles = ent.poseAngles;
		ent.poseOrigin = undefined;
	}

	// The shortest way, from the angles as the game keeps them
	now = ent.angles;
	dp = angleDelta(angles[0], now[0]);
	dy = angleDelta(angles[1], now[1]);
	dr = angleDelta(angles[2], now[2]);
	turns = dp * dp + dy * dy + dr * dr >= 0.01;
	moves = distanceSquared(origin, ent.origin) > 0.0025;
	if (!turns && !moves)
		return;

	ent.poseOrigin = ent.origin;
	ent.poseAngles = now;
	if (moves)
	{
		ent moveTo(origin, time);
		ent.poseOrigin = origin;
	}
	if (turns)
	{
		ent.poseAngles = (now[0] + dp, now[1] + dy, now[2] + dr);
		ent rotateTo(ent.poseAngles, time);
	}
}

// Angles of a part of the snowman that looks to the yaw, with its own pitch and roll, leaning by the tilt: a flat
// vector to where in the map it leans, as long as the degrees (small ones: the pitch and the roll are just added)
tiltAngles(tilt, yaw, pitch, roll)
{
	return (pitch + vectorDot(tilt, anglesToForward((0, yaw, 0))), yaw, roll + vectorDot(tilt, anglesToRight((0, yaw, 0))));
}

// What the speed of a spring with the stiffness k and the damping c is multiplied by in a frame (an implicit step: it
// stays stable at any sv_fps)
springDamp(k, c, dt)
{
	return 1 / (1 + c * dt + k * dt * dt);
}


// ---------------------------------------------------------------------------------------------------------------
// Math
// ---------------------------------------------------------------------------------------------------------------

vecScale(vector, k)
{
	return maps\mp\_utility::vectorScale(vector, k);
}

// The yaw of the flat direction from one point to the other
getYawTo(to, from)
{
	angles = vectortoangles((to[0] - from[0], to[1] - from[1], 0));
	return angles[1];
}

// The shortest way from one angle to the other, -180 to 180
angleDelta(to, from)
{
	delta = to - from;
	while (delta > 180)
		delta -= 360;
	while (delta < -180)
		delta += 360;
	return delta;
}

// The vector not longer than max
limitLength(vector, max)
{
	length = distance(vector, (0, 0, 0));
	if (length <= max)
		return vector;
	return vecScale(vector, max / length);
}

// Slow at both ends, 0 to 1
smooth(k)
{
	if (k <= 0)
		return 0;
	if (k >= 1)
		return 1;
	return k * k * (3 - 2 * k);
}

// Square root (the game has none for scripts): Newton's iteration, good to a hundredth for the sizes of a snowman
squareRoot(value)
{
	if (value <= 0)
		return 0;
	root = value;
	if (root < 1)
		root = 1;
	for(i = 0; i < 12; i++)
		root = 0.5 * (root + value / root);
	return root;
}


// ---------------------------------------------------------------------------------------------------------------
// The spots of the maps
// ---------------------------------------------------------------------------------------------------------------

addSpot(spots, origin, radius, angles)
{
	spot = spawnstruct();
	spot.index = spots.size;
	spot.origin = origin;	// center of the emblem of the aim trainer poster, 2 above it
	spot.ground = origin - (0, 0, 2);	// the heap of snow lies here
	spot.radius = radius;
	spot.angles = angles;	// slope of the poster and the direction of its image
	spots[spots.size] = spot;
	return spots;
}

// Spots of this map: center of the emblem of the aim trainer poster (a bit above it), its radius and its angles
getSpots()
{
	mapname = toLower(getcvar("mapname"));
	spots = [];
	// <generated>
	// 10 zPAM maps with the aim trainer poster (zpam_maps_v7.iwd)
	if (mapname == "mp_burgundy_fix")
	{
		spots = addSpot(spots, (503.42, -354.65, 10), 47, (-0.62, 46.72, -0));
		spots = addSpot(spots, (-177.51, 2757.98, 3), 55, (-0, 180, 0));
	}
	if (mapname == "mp_carentan_bal")
	{
		spots = addSpot(spots, (413.91, 2775.03, -29), 40, (-0, 180, 0));
		spots = addSpot(spots, (464.96, 205.61, -4.76), 54, (0.41, -0, -0.04));
	}
	if (mapname == "mp_carentan_fix")
	{
		spots = addSpot(spots, (413.91, 2775.03, -29), 40, (-0, 180, 0));
		spots = addSpot(spots, (464.96, 205.61, -4.76), 54, (0.41, -0, -0.04));
	}
	if (mapname == "mp_chelm_fix")
	{
		spots = addSpot(spots, (-3640.47, -1056.71, -32.36), 64, (0.52, -90, -0.37));
		spots = addSpot(spots, (-203.33, -624.87, -108.62), 58, (0.53, 90.15, 10.95));
	}
	if (mapname == "mp_dawnville_fix")
	{
		spots = addSpot(spots, (-751.42, -17509.67, 37.43), 43, (-2.6, 0.14, -1.85));
		spots = addSpot(spots, (1326.63, -14959.65, -81.01), 37, (-2.02, 179.65, 8.59));
	}
	if (mapname == "mp_dawnville_sun")
	{
		spots = addSpot(spots, (-751.42, -17509.67, 37.43), 43, (-2.6, 0.14, -1.85));
		spots = addSpot(spots, (1326.63, -14959.65, -81.01), 37, (-2.02, 179.65, 8.59));
	}
	if (mapname == "mp_leningrad_tls")
	{
		spots = addSpot(spots, (-1357.22, 46.69, 27.73), 40, (-3.68, -90.68, 6.74));
		spots = addSpot(spots, (1280.82, 133.44, 63), 40, (0, 89.48, 0));
	}
	if (mapname == "mp_matmata_fix")
	{
		spots = addSpot(spots, (2820.41, 5614.66, -5.93), 38, (-0.2, -90, -0.1));
		spots = addSpot(spots, (5631.05, 7560.27, -13), 53, (-0, 90, 0));
	}
	if (mapname == "mp_toujane_fix")
	{
		spots = addSpot(spots, (110.91, 1350.85, -5.57), 40, (-1.32, -75.04, 0.62));
		spots = addSpot(spots, (1987.02, 2366.98, 36.6), 41, (1.52, 120.97, -1.82));
	}
	if (mapname == "mp_trainstation_fix")
	{
		spots = addSpot(spots, (4657.4, -3504.36, -29), 45, (-0, -90, 0));
		spots = addSpot(spots, (7614.83, -3024.79, -29), 50, (-0, 90, 0));
	}
	// </generated>
	return spots;
}
