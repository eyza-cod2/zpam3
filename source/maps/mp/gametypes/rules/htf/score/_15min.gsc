#include maps\mp\gametypes\global\_global;

Load()
{
	game["rules_formatString"] = &"ZPAM_RULES_FORMAT_15MIN";

	game["ruleCvars"] = GetCvars(game["ruleCvars"]);
}

GetCvars(arr)
{
	// Match Style
	arr = ruleCvarDefault(arr, "scr_htf_timelimit", 7.5);		// Time limit. When halftime is enabled, its time limit per half. 0=disabled (minutes)
	arr = ruleCvarDefault(arr, "scr_htf_half_score", 300);		// Number of score when half-time starts. Has no effect when halftime is disabled.
	arr = ruleCvarDefault(arr, "scr_htf_end_score", 600);		// Number of score when map ends. 0=ignored

	// Halftime
	arr = ruleCvarDefault(arr, "scr_htf_halftime", 1);		// Do halftime. When 1, scr_htf_timelimit means time per half

	// Are there OT Rules?
	arr = ruleCvarDefault(arr, "scr_overtime", 0);

	return arr;
}
