/*
	Test build only (tests/gsc, packed over the zPAM source by tests/zpamtest.py): replaces the empty
	_custom_rules.gsc of zPAM, the file meant to be replaced by an extra iwd.

	The tests run pam_mode comp_custom: zPAM loads these rule values over the comp rules on every map start and
	map_restart, so the timers are short and the match has few rounds. The test is chosen by the cvar zpam_test
	(fast, long, scoreboard, screenshots). It also starts the test driver (_zpam_test.gsc), which the tests talk to.
*/
LoadCvars() {
	arr = [];

	test = getCvar("zpam_test");

	// Short timers (screenshots: the round length of the rules, it is seen)
	arr = add(arr, "scr_sd_strat_time", 1);
	if (test != "screenshots")
		arr = add(arr, "scr_sd_roundlength", 1);
	arr = add(arr, "scr_sd_end_time", 0);
	arr = add(arr, "scr_readyup_start_timer", 1);
	arr = add(arr, "scr_readyup_autoresume_half", 0);	// the tests ready up the players
	arr = add(arr, "scr_readyup_autoresume_map", 0);
	arr = add(arr, "scr_timeout_length", 1);
	arr = add(arr, "scr_recording", 0);					// no demos of the test client
	arr = add(arr, "scr_map_vote", 0);

	if (test == "long")
	{
		arr = add(arr, "scr_sd_strat_time", 3);			// time for the human to call a timeout in the strat time (ESC, click)

		// 3 rounds per side, 3:3 goes to the overtime
		arr = add(arr, "scr_sd_half_round", 3);
		arr = add(arr, "scr_sd_half_score", 0);
		arr = add(arr, "scr_sd_end_round", 6);
		arr = add(arr, "scr_sd_end_score", 4);
		arr = add(arr, "scr_overtime", 1);

		// Overtime: 2 rounds per side, 3 more won rounds end it
		if (isDefined(game["overtime_active"]) && game["overtime_active"])
		{
			arr = add(arr, "scr_sd_half_round", 2);
			arr = add(arr, "scr_sd_end_round", 4);
			arr = add(arr, "scr_sd_end_score", game["overtime_score"] + 3);
		}
	}
	else if (test == "scoreboard")
	{
		// The scoreboard of the other gametypes: a map of 1 minute without halftime (time based), 1 round per side (RE)
		gametypes[0] = "dm";
		gametypes[1] = "tdm";
		gametypes[2] = "ctf";
		gametypes[3] = "hq";
		gametypes[4] = "htf";
		for (i = 0; i < gametypes.size; i++)
		{
			arr = add(arr, "scr_" + gametypes[i] + "_timelimit", 1);
			arr = add(arr, "scr_" + gametypes[i] + "_halftime", 0);
		}
		arr = add(arr, "scr_dm_strat_time", 0);
		arr = add(arr, "scr_tdm_strat_time", 0);

		arr = add(arr, "scr_re_strat_time", 1);
		arr = add(arr, "scr_re_roundlength", 1);
		arr = add(arr, "scr_re_end_time", 0);
		arr = add(arr, "scr_re_half_round", 1);
		arr = add(arr, "scr_re_half_score", 0);
		arr = add(arr, "scr_re_end_round", 2);
		arr = add(arr, "scr_re_end_score", 0);
		arr = add(arr, "scr_overtime", 0);
	}
	else if (test == "screenshots")
	{
		// Screenshots of the scoreboard: the rounds of the comp rules (MR12), the test plays them fast; no snowman event
		// in the ready-up
		arr = add(arr, "scr_event_snowman", 0);
	}
	else
	{
		// fast: 1 round per side
		arr = add(arr, "scr_sd_half_round", 1);
		arr = add(arr, "scr_sd_half_score", 0);
		arr = add(arr, "scr_sd_end_round", 2);
		arr = add(arr, "scr_sd_end_score", 0);
		arr = add(arr, "scr_overtime", 0);
	}

	// Called once per map start / map_restart, from the rules before zPAM's modules
	maps\mp\gametypes\_zpam_test::init(test);

	return arr;
}

// A later value of the same cvar replaces the earlier one (the overtime values above)
add(arr, cvar, value)
{
	for (i = 0; i < arr.size; i++)
	{
		if (arr[i].cvar == cvar)
		{
			arr[i].value = value;
			return arr;
		}
	}
	return maps\mp\gametypes\rules\custom::AddCustomCvar(arr, cvar, value, false);
}
