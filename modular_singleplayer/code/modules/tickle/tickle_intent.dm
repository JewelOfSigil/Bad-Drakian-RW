// Tickle intent (modular_singleplayer). Selected like any other item intent
// from the HUD, but only tickle tools offer it (see tickle_tool_types()).
// Clicking a carbon mob with a tickle tool while this intent is selected
// tickles them instead of attacking (see tickle_try_pre_attack()).

/datum/intent/tickle
	name = "tickle"
	desc = "Tickle with a light touch. Only tickle tools offer this intent."
	// Icon state "intickle" in icons/mob/rogueintents.dmi, drawn by
	// Derflammenwerfer (added 2026-12-06).
	icon_state = "intickle"
	chargetime = 0
	noaa = TRUE
	dodgeable_intent = FALSE
	parriable_intent = FALSE
	misscost = 0
	no_attack = TRUE
	releasedrain = 0
	blade_class = BCLASS_PUNCH
