#include maps\mp\gametypes\global\_global;

// Snowman event in ready-up, enabled by scr_event_snowman (global/cvars.gsc)
// Snowballs: weapons/mp/zpam_snowman_snowball_mp, a smoke grenade without smoke that looks like a snowball. Smoke
// grenades are not given in ready-up, so the snowballs take their slot, thrown with the smoke grenade key.
// Only the player wearing the snowman head (_snowman_costume.gsc) has one, and a new one right after every throw
// (as the grenades in ready-up). It is taken when he loses the head (thrown away, killed).
// The grenade of the engine is only the trigger: the script deletes it right away (a grenade bounces, with the
// clatter of a grenade) and flies a snowball model in its place, in the same arc (moveGravity: the speed of the weapon
// file along the view of the thrower), spinning, with crumbs of snow falling off it. Its path is traced every frame.
// Where it hits something it bursts in a splash of snow:
// - on a surface it leaves a blob of snow stuck there for a while
// - a player hit by it flinches (1 HP of damage straight by the engine: no hit marker and no hit sound for the
//   thrower, nothing in the log, the game type is not asked) - never to death
// - the snowman of the event is hit by it as by a shot (_snowman.gsc)
// The snowman throws snowballs too (snowmanThrow, called from _snowman.gsc): they fly the same way, but a player hit
// by one is hurt, and becomes a snowman when it kills him (_snowman::throwHit).
// At the end of ready-up the snowballs are taken. Nothing that affects the match.
// Models and effects are generated (by a tool outside the repository)

init()
{
	// Weapon is precached only when the event is enabled at the map start
	if (game["firstInit"])
	{
		game["snowman_snowball_precached"] = maps\mp\gametypes\_snowman::isAllowed();

		if (game["snowman_snowball_precached"])
		{
			precacheItem("zpam_snowman_snowball_mp");
			precacheModel("xmodel/projectile_zpam_snowman_snowball");
			precacheModel("xmodel/zpam_snowman_splat");
			game["snowman_snowball_fx"] = loadfx("fx/zpam/snowman_snowball.efx");
			game["snowman_snowball_fx_trail"] = loadfx("fx/zpam/snowman_snowball_trail.efx");
		}
	}

	level.snowman_snowball_weapon = "zpam_snowman_snowball_mp";
	level.snowman_snowball_count = 1;	// he has one, given again right after the throw
	level.snowman_snowball_speed = 960;	// its projectileSpeed
	level.snowman_snowball_speedUp = 120;	// and projectileSpeedUp
	level.snowman_snowball_flightTime = 6;	// seconds a snowball lasts when it hits nothing
	level.snowman_snowball_damage = 1;	// HP taken from a player hit by a snowball (he flinches)
	level.snowman_snowball_splatTime = 20;	// seconds a blob of snow stays on a surface
	level.snowman_snowball_splatsMax = 30;	// the oldest goes
	level.snowman_snowball_flying = [];	// flights of the snowballs in the air
	level.snowman_snowball_splats = [];

	addEventListener("onSpawnedPlayer", ::onSpawnedPlayer);
}

isEnabled()
{
	return maps\mp\gametypes\_snowman::isAllowed() && isDefined(game["snowman_snowball_precached"]) && game["snowman_snowball_precached"];
}

// Called from _readyup::Start_Readyup_Mode, also when ready-up is started in the middle of the game (timeout)
readyupStarted()
{
	if (!isEnabled())
		return;

	level thread snowballsWatch();

	level waittill("rupover");

	// Map restart takes the weapons and removes everything, but ready-up in timeout does not restart the map
	players = getentarray("player", "classname");
	for(i = 0; i < players.size; i++)
	{
		if (players[i].sessionstate == "playing")
			players[i] takeWeapon(level.snowman_snowball_weapon);
		players[i].snowman_snowball_ammo = undefined;
	}
	for(i = 0; i < level.snowman_snowball_flying.size; i++)
	{
		if (isDefined(level.snowman_snowball_flying[i].ent))
			level.snowman_snowball_flying[i].ent delete();
	}
	level.snowman_snowball_flying = [];
	for(i = 0; i < level.snowman_snowball_splats.size; i++)
	{
		if (isDefined(level.snowman_snowball_splats[i]))
			level.snowman_snowball_splats[i] delete();
	}
	level.snowman_snowball_splats = [];
}

onSpawnedPlayer()
{
	// The spawn takes all weapons (and takes them out again)
	self.snowman_snowball_ammo = undefined;
	self.snowman_snowball_threw = undefined;
}

// Every frame of ready-up: the snowballs of the players, the snowballs in the air, the new throws
snowballsWatch()
{
	level endon("rupover");

	for(;;)
	{
		wait level.frame;

		players = getentarray("player", "classname");
		giveSnowballs(players);
		followFlights();
		catchThrows(players);
	}
}

// The player wearing the snowman head has a snowball. When it is gone he has just thrown it (the engine takes an
// empty clipOnly weapon): he gets the next one.
giveSnowballs(players)
{
	for(i = 0; i < players.size; i++)
	{
		player = players[i];
		if (player.sessionstate != "playing")
			continue;

		if (!isDefined(player.snowman_head))
		{
			if (player hasWeapon(level.snowman_snowball_weapon))
				player takeWeapon(level.snowman_snowball_weapon);
			player.snowman_snowball_ammo = undefined;
			continue;
		}

		has = player hasWeapon(level.snowman_snowball_weapon);
		ammo = 0;
		if (has)
			ammo = player getammocount(level.snowman_snowball_weapon);
		if (isDefined(player.snowman_snowball_ammo) && ammo < player.snowman_snowball_ammo)
			player.snowman_snowball_threw = gettime();

		if (!has)
		{
			player giveWeapon(level.snowman_snowball_weapon);
			// Once a map: how to throw them
			if (!isDefined(player.pers["snowman_snowball_hint"]))
			{
				player.pers["snowman_snowball_hint"] = true;
				player iprintlnbold("^2Snowballs! ^7Throw them with the smoke grenade key");
			}
		}
		if (!has || ammo != level.snowman_snowball_count)
			player setWeaponClipAmmo(level.snowman_snowball_weapon, level.snowman_snowball_count);
		player.snowman_snowball_ammo = level.snowman_snowball_count;
	}
}

// The snowballs in the air fly on, those that hit something are gone
followFlights()
{
	flying = [];
	for(i = 0; i < level.snowman_snowball_flying.size; i++)
	{
		t = level.snowman_snowball_flying[i];
		if (!isDefined(t.ent))
			continue;
		if (snowballFly(t))
			continue;
		flying[flying.size] = t;
	}
	level.snowman_snowball_flying = flying;
}

// New snowballs: a new grenade next to a player who has just thrown a snowball (other grenades are thrown in ready-up
// too; the game sets no model on a grenade entity). The script flies a snowball in its place.
catchThrows(players)
{
	grenades = getentarray("grenade", "classname");
	for(i = 0; i < grenades.size; i++)
	{
		g = grenades[i];
		if (isDefined(g.snowman_checked))
			continue;
		g.snowman_checked = true;

		thrower = undefined;
		best = 100;
		for(j = 0; j < players.size; j++)
		{
			player = players[j];
			if (player.sessionstate != "playing" || !isDefined(player.snowman_snowball_threw))
				continue;
			if (gettime() - player.snowman_snowball_threw > 150)
				continue;
			d = distance(player maps\mp\gametypes\global\player::getEyeOrigin(), g.origin);
			if (d < best)
			{
				best = d;
				thrower = player;
			}
		}
		if (!isDefined(thrower))
			continue;
		thrower.snowman_snowball_threw = undefined;

		origin = g.origin;
		g delete();
		snowballLaunch(thrower, origin);
	}
}

// A snowball model flying from the origin with the velocity, in the arc of a grenade, spinning. Its first trace starts
// at traceFrom. Returns its flight (flown on by followFlights from the next frame), undefined when no entity can be
// spawned.
newFlight(origin, velocity, traceFrom)
{
	if (!maps\mp\gametypes\_snowman::canSpawnEntities(1))
		return undefined;

	t = spawnstruct();
	t.ent = spawn("script_model", origin);
	t.ent setModel("xmodel/projectile_zpam_snowman_snowball");
	t.ent notsolid();
	t.ent moveGravity(velocity, level.snowman_snowball_flightTime);
	t.ent rotateVelocity((randomfloatrange(300, 700), randomfloatrange(-200, 200), randomfloatrange(-300, 300)), level.snowman_snowball_flightTime);
	t.lastOrigin = traceFrom;
	t.lastMove = maps\mp\_utility::vectorScale(velocity, level.frame);
	t.frames = 0;
	level.snowman_snowball_flying[level.snowman_snowball_flying.size] = t;
	return t;
}

// The snowball leaves the hand of the thrower at the origin (where the grenade of the engine was), with the speed of
// the weapon file along his view
snowballLaunch(thrower, origin)
{
	dir = anglesToForward(thrower getPlayerAngles());
	velocity = maps\mp\_utility::vectorScale(dir, level.snowman_snowball_speed) + (0, 0, level.snowman_snowball_speedUp);

	// The first trace starts at the eye of the thrower: a wall right in front of him is not flown through
	t = newFlight(origin, velocity, thrower maps\mp\gametypes\global\player::getEyeOrigin());
	if (!isDefined(t))
		return;
	t.thrower = thrower;
	maps\mp\gametypes\_snowman::debug("snowball thrown by " + thrower.name);
}

// The snowman of the spot throws a snowball from the origin, with the velocity (called from _snowman.gsc)
snowmanThrow(spot, origin, velocity)
{
	t = newFlight(origin, velocity, origin);
	if (isDefined(t))
		t.spot = spot;
}

// One frame of the flight of a snowball: its path from the last position to a bit past the next one is checked for
// what it hits, and crumbs of snow fall off it. Returns true when the flight is over.
snowballFly(t)
{
	t.frames++;
	origin = t.ent.origin;
	moved = origin - t.lastOrigin;
	// The next move: this one changed as much as since the last one (gravity)
	next = moved + (moved - t.lastMove);
	if (t.frames == 1)
		next = t.lastMove;
	ahead = origin + maps\mp\_utility::vectorScale(next, 1.2);

	if (isDefined(t.spot))
		hit = snowmanBallHits(t, moved, ahead);
	else
		hit = playerBallHits(t, moved, ahead);
	if (hit)
		return true;

	if (t.frames * level.frame >= level.snowman_snowball_flightTime)
	{
		t.ent delete();
		return true;
	}

	if (t.frames % 2 == 0)
		playfx(game["snowman_snowball_fx_trail"], origin);
	t.lastMove = moved;
	t.lastOrigin = origin;
	return false;
}

// A snowball thrown by a snowman flies from its last position to 'ahead': the players on its path are found by their
// place (a player hit by it: _snowman::throwHit), then the world. Returns true when it hit something.
snowmanBallHits(t, moved, ahead)
{
	from = t.lastOrigin;
	path = ahead - from;
	length = vectorDot(path, path);

	// The first player on the path: the point of it nearest to his middle is inside of him
	hit = undefined;
	hitPoint = undefined;
	best = 2;
	players = getentarray("player", "classname");
	for(i = 0; i < players.size; i++)
	{
		player = players[i];
		if (player.sessionstate != "playing")
			continue;
		eye = player maps\mp\gametypes\global\player::getEyeOrigin();
		k = 0;
		if (length > 0.01)
			k = vectorDot((player.origin[0], player.origin[1], (player.origin[2] + eye[2]) * 0.5) - from, path) / length;
		if (k < 0)
			k = 0;
		if (k > 1)
			k = 1;
		point = from + maps\mp\_utility::vectorScale(path, k);
		if (k >= best || point[2] < player.origin[2] || point[2] > eye[2] + 8)
			continue;
		if (distance((point[0], point[1], 0), (player.origin[0], player.origin[1], 0)) > 17)
			continue;
		best = k;
		hit = player;
		hitPoint = point;
	}

	trace = bulletTrace(from, ahead, false, undefined);

	if (isDefined(hit) && best <= trace["fraction"])
	{
		dir = vectornormalize(path);
		snowballBurst(hit, hitPoint, vectornormalize((0 - dir[0], 0 - dir[1], 0.2)), undefined);
		t.ent delete();
		maps\mp\gametypes\_snowman::throwHit(t.spot, hit, hitPoint, dir);
		return true;
	}
	if (trace["fraction"] < 1)
	{
		snowballImpact(t, trace, moved);
		return true;
	}
	return false;
}

// A snowball thrown by a player flies from its last position to 'ahead': the path is traced (players too, not the
// thrower), and it hits the snowman of the event when it flies into it first. Returns true when it hit something.
playerBallHits(t, moved, ahead)
{
	ignore = undefined;	// the thrower may have disconnected
	if (isDefined(t.thrower))
		ignore = t.thrower;
	trace = bulletTrace(t.lastOrigin, ahead, true, ignore);

	// The snowman is not solid: a snowball flying into it (before anything else on its path) hits it
	spot = maps\mp\gametypes\_snowman::getSnowmanAt(t.lastOrigin, t.lastOrigin + maps\mp\_utility::vectorScale(ahead - t.lastOrigin, trace["fraction"]));
	if (isDefined(spot))
	{
		snowballBurst(t.ent, spot.hitPoint, spot.hitNormal, undefined);
		if (isDefined(t.thrower))
			maps\mp\gametypes\_snowman::snowmanHit(spot, t.thrower, undefined, undefined);
		t.ent delete();
		return true;
	}

	if (trace["fraction"] < 1)
	{
		snowballImpact(t, trace, moved);
		return true;
	}
	return false;
}

// A splash of snow off a surface with the normal, and the sound of the burst from the entity: by the surface type of
// the trace (undefined: a player, the snowman)
snowballBurst(ent, point, normal, surface)
{
	sound = "zpam_snowman_snowball";	// soft: snow, dirt, grass, sand, cloth, a body
	if (isDefined(surface))
	{
		if (surface == "brick" || surface == "concrete" || surface == "rock" || surface == "plaster" || surface == "asphalt")
			sound = "zpam_snowman_snowball_solid";
		else if (surface == "glass" || surface == "metal")
			sound = "zpam_snowman_snowball_thin";
		else if (surface == "wood" || surface == "bark")
			sound = "zpam_snowman_snowball_wood";
		else if (surface == "water")
			sound = "zpam_snowman_snowball_water";
	}
	ent playSound(sound);
	playfx(game["snowman_snowball_fx"], point + maps\mp\_utility::vectorScale(normal, 2), normal);
}

// The snowball bursts where it hit: on a surface a blob of snow stays, a player flinches
snowballImpact(t, trace, move)
{
	point = trace["position"];
	normal = trace["normal"];
	ent = trace["entity"];
	hitPlayer = isDefined(ent) && isPlayer(ent);

	if (hitPlayer)
	{
		normal = vectornormalize((0 - move[0], 0 - move[1], 0.2));
		snowballBurst(ent, point, normal, undefined);
		t.ent delete();

		// The damage straight by the engine, not by the damage callback of the game type: the victim flinches, the
		// thrower gets no hit marker and hears no hit. Never the last HP.
		if (ent.sessionstate == "playing" && ent.health > level.snowman_snowball_damage && isDefined(t.thrower) && isPlayer(t.thrower))
		{
			maps\mp\gametypes\_snowman::debug("snowball of " + t.thrower.name + " hit " + ent.name);
			ent finishPlayerDamage(t.thrower, t.thrower, level.snowman_snowball_damage, 0, "MOD_PROJECTILE", level.snowman_snowball_weapon,
				point, vectornormalize(move), "none", 0);
		}
		return;
	}

	// The blob of snow on the surface (it plays the sound: the ball is deleted)
	if (vectordot(normal, normal) < 0.5)
		normal = (0, 0, 1);
	splat = snowballSplat(point, normal);
	if (isDefined(splat))
		snowballBurst(splat, point, normal, trace["surfacetype"]);
	else
		playfx(game["snowman_snowball_fx"], point + maps\mp\_utility::vectorScale(normal, 2), normal);
	t.ent delete();
}

// A blob of snow stuck on the surface that was hit (its +Z along the surface normal), for a while
snowballSplat(origin, normal)
{
	// The oldest goes when there are too many
	splats = [];
	for(i = 0; i < level.snowman_snowball_splats.size; i++)
	{
		if (isDefined(level.snowman_snowball_splats[i]))
			splats[splats.size] = level.snowman_snowball_splats[i];
	}
	if (splats.size >= level.snowman_snowball_splatsMax)
	{
		splats[0] delete();
		old = splats;
		splats = [];
		for(i = 1; i < old.size; i++)
			splats[splats.size] = old[i];
	}
	level.snowman_snowball_splats = splats;

	if (!maps\mp\gametypes\_snowman::canSpawnEntities(1))
		return undefined;

	// vectortoangles() turns +X to the normal, 90 degrees more pitch turn +Z to it
	angles = vectortoangles(normal);
	splat = spawn("script_model", origin);
	splat setModel("xmodel/zpam_snowman_splat");
	splat.angles = (angles[0] + 90, angles[1], 0);
	splat notsolid();
	splat thread splatMelt();

	level.snowman_snowball_splats[level.snowman_snowball_splats.size] = splat;
	return splat;
}

// self is a blob of snow: it is gone after a while
splatMelt()
{
	self endon("death");
	wait level.fps_multiplier * level.snowman_snowball_splatTime;
	self delete();
}
