#include maps\mp\gametypes\global\_global;

init()
{
	addEventListener("onConnected",     ::onConnected);

}

onConnected()
{
	self endon("disconnect");

	if (!isDefined(self.pers["menu_matchinfo_keepRefreshing"]))
		self.pers["menu_matchinfo_keepRefreshing"] = 0;

	// This will make sure menu is still responsible even if map is restarted (next round)
	if (self.pers["menu_matchinfo_keepRefreshing"] > 0)
		self thread refreshMenu();
}



// Called when menu is opened
// Keep refreshing untill we know player closed the menu
refreshMenu() {
	self endon("disconnect");

	// Make sure onlny 1 thread is running
	self notify("menu_matchinfo_refreshMenu");
	self endon("menu_matchinfo_refreshMenu");

	wait level.frame; // wait till level variables are defined

	self.pers["menu_matchinfo_keepRefreshing"] = 1;

	repeats = 0;

	while(true) {

		// Stop when
		// - player is moving (so menu is closed)
		// - player left clicked
		if (self.pers["menu_matchinfo_keepRefreshing"] == 0 || (self.pers["menu_matchinfo_keepRefreshing"] == 1 && (self.isMoving || self attackbuttonpressed())))
		{
			if (repeats > 3) {
				// Stop refreshing
				self.pers["menu_matchinfo_keepRefreshing"] = 0;

				// Hide
				self setClientCvarIfChanged("ui_matchinfo_description", "@ZPAM_MATCHINFO_LOADING");
				self setClientCvarIfChanged("ui_matchinfo_players_names", "");
				self setClientCvarIfChanged("ui_matchinfo_players_nicknames", "");
				self setClientCvarIfChanged("ui_matchinfo_players_side", "");
				self setClientCvarIfChanged("ui_matchinfo_players_status", "");
				
				//self iprintln("^1CANCEL ^7updating menu match info " + self.pers["menu_matchinfo_keepRefreshing"] + " " + self.isMoving + " " + self attackbuttonpressed());

				return;
			}
			repeats++;
		} else {
			repeats = 0;
		}

		// Description and list of players (localized)
		self maps\mp\gametypes\_matchinfo::updateMenuCvars();




		wait level.fps_multiplier * 1;
	}
}

