#include maps\mp\gametypes\global\_global;

Load()
{
	game["rules_formatString"] = &"ZPAM_RULES_FORMAT_CLASSIC";
	game["ruleCvars"] = GetCvars(game["ruleCvars"]);
}

GetCvars(arr)
{
	// Match Style
	arr = ruleCvarDefault(arr, "scr_re_timelimit", 0);		// Time limit for map. 0=disabled (minutes)
	arr = ruleCvarDefault(arr, "scr_re_half_round", 10);	// Number of rounds when half-time starts. 0=ignored
	arr = ruleCvarDefault(arr, "scr_re_half_score", 0);	// Number of score when half-time starts. 0=ignored
	arr = ruleCvarDefault(arr, "scr_re_end_round", 20);	// Number of rounds when map ends. 0=ignored
	arr = ruleCvarDefault(arr, "scr_re_end_score", 0);	// Number of score when map ends. 0=ignored

	// Are there OT Rules?
	arr = ruleCvarDefault(arr, "scr_overtime", 0);

	arr = ruleCvarDefault(arr, "scr_show_scoreboard_limit", 0);	// show limit in score with slash

	return arr;
}
