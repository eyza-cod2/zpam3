#include maps\mp\gametypes\global\_global;

/*
Killfeed

CoD2x (since 1.4.7.1) extends the function obituary by icons that are drawn behind the weapon icon:
	obituary(victim, attacker, sWeapon, sMeansOfDeath [, icon1, icon2, icon3, icon4])
With at least one icon the weapon icon is drawn also for a headshot (the original game shows only the headshot icon).
Without icons, and for players and servers with older versions, the killfeed is the original one.

Icons of a kill by a bullet:
	nozoom		- killed from a distance without aiming down the sight (by a bolt-action or scoped rifle at any distance)
	smoke		- the bullet flew through a cloud of smoke
	headshot
*/

init()
{
	if(game["firstInit"])
	{
		precacheShader("killiconheadshot");
		precacheShader("zpam_killicon_smoke");
		precacheShader("zpam_killicon_nozoom");
	}

	// Distance from which a kill without aiming down the sight is a nozoom, by the class of the weapon (used also by the replays of the streamer system)
	// Automatic weapons are fired from the hip often, so only longer kills count; the shotgun is never a nozoom
	level.obituary_nozoomDistance = [];
	level.obituary_nozoomDistance["sniper"] = 0;		// rifles without aiming down the sight: at any distance
	level.obituary_nozoomDistance["boltaction"] = 0;
	level.obituary_nozoomDistance["semiautomatic"] = 800;
	level.obituary_nozoomDistance["smg"] = 1000;
	level.obituary_nozoomDistance["mg"] = 1000;
	level.obituary_nozoomDistance["pistol"] = 400;		// pistols are not in the list of weapons, see isNozoom()

	// The cloud of a smoke grenade is seen through for the first seconds and when it fades away
	// (the particles that block the sight start 3 - 8 seconds after the grenade bursts and live 30 - 40 seconds)
	level.obituary_smokeTimeFrom = 4000;
	level.obituary_smokeTimeTo = 33000;
	level.obituary_smokeRadius = 200;	// around the point 50 units over the grenade

	level thread smokeLoop();
}

/*
Send out an obituary message to all clients about the kill
*/
send(victim, attacker, sWeapon, sMeansOfDeath)
{
	iconNozoom = undefined;
	iconSmoke = undefined;
	iconHeadshot = undefined;

	if (isPlayer(attacker) && attacker != victim && isBullet(sMeansOfDeath))
	{
		if (isNozoom(attacker, victim, sWeapon, sMeansOfDeath))
			iconNozoom = "zpam_killicon_nozoom";

		if (isThroughSmoke(attacker maps\mp\gametypes\global\player::getEyeOrigin(), victim.origin + (0, 0, 40)))
			iconSmoke = "zpam_killicon_smoke";

		if (sMeansOfDeath == "MOD_HEAD_SHOT")
			iconHeadshot = "killiconheadshot";
	}

	obituary(victim, attacker, sWeapon, sMeansOfDeath, iconNozoom, iconSmoke, iconHeadshot);
}

isBullet(sMeansOfDeath)
{
	return sMeansOfDeath == "MOD_PISTOL_BULLET" || sMeansOfDeath == "MOD_RIFLE_BULLET" || sMeansOfDeath == "MOD_HEAD_SHOT";
}

// True if the kill is from a distance without aiming down the sight (the distance by the class of the weapon)
isNozoom(attacker, victim, sWeapon, sMeansOfDeath)
{
	if (!isBullet(sMeansOfDeath) || attacker playerAds() != 0)
		return false;

	// Pistols and mounted machine guns are not in the list of weapons
	if (maps\mp\gametypes\_weapons::isPistol(sWeapon))
		className = "pistol";
	else if (isDefined(level.weapons[sWeapon]))
		className = level.weapons[sWeapon].classname;
	else
		return false;

	if (!isDefined(level.obituary_nozoomDistance[className]))
		return false;

	return distance(attacker.origin, victim.origin) > level.obituary_nozoomDistance[className];
}


/*
Smoke grenades

A smoke grenade bursts when its fuse is over (1 second) and it lies on the ground. Its entity is not removed then, as
the entity of other grenades is - it stays at the place for the time of the effect. That is how the smokes are found:
a grenade that stays at one place.
*/
smokeLoop()
{
	for(;;)
	{
		wait level.fps_multiplier * 0.1;

		time = gettime();

		grenades = getentarray("grenade", "classname");
		for(i = 0; i < grenades.size; i++)
		{
			grenade = grenades[i];

			// Time since the grenade lies at its place
			if (!isDefined(grenade.obituary_origin) || grenade.obituary_origin != grenade.origin)
			{
				grenade.obituary_origin = grenade.origin;
				grenade.obituary_restTime = time;
			}
		}
	}
}

// True if the line goes through a cloud of smoke
isThroughSmoke(from, to)
{
	time = gettime();

	grenades = getentarray("grenade", "classname");
	for(i = 0; i < grenades.size; i++)
	{
		grenade = grenades[i];
		if (!isDefined(grenade.obituary_restTime))
			continue;

		// Other grenades are gone before this time
		smokeTime = time - grenade.obituary_restTime;
		if (smokeTime < level.obituary_smokeTimeFrom || smokeTime > level.obituary_smokeTimeTo)
			continue;

		if (distanceToLine(grenade.origin + (0, 0, 50), from, to) < level.obituary_smokeRadius)
			return true;
	}

	return false;
}

// Distance of the point to the closest point of the line between from and to
distanceToLine(point, from, to)
{
	line = to - from;
	lengthSquared = vectorDot(line, line);
	if (lengthSquared <= 0)
		return distance(point, from);

	t = vectorDot(point - from, line) / lengthSquared;
	if (t < 0) t = 0;
	if (t > 1) t = 1;

	return distance(point, from + (line[0] * t, line[1] * t, line[2] * t));
}
