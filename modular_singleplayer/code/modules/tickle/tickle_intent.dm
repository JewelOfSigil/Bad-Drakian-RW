// Tickle intent (modular_singleplayer). Selected like any other item intent
// from the HUD, but only tickle tools offer it (see tickle_tool_types()).
// Clicking a carbon mob with a tickle tool while this intent is selected
// tickles them instead of attacking (see tickle_try_pre_attack()).

/datum/intent/tickle
	name = "tickle"
	desc = "Tickle with a light touch. Only tickle tools offer this intent."
	// No "intickle" state exists in icons/mob/rogueintents.dmi (72 states).
	// "intouch" is the closest existing state (a touch/hand) and is used
	// as a placeholder — add a dedicated "intickle" state to that .dmi
	// with the DreamMaker icon editor later and switch this over. Do not
	// invent an icon_state: a missing state renders the slot blank.
	icon_state = "intouch"
	chargetime = 0
	noaa = TRUE
	dodgeable_intent = FALSE
	parriable_intent = FALSE
	misscost = 0
	no_attack = TRUE
	releasedrain = 0
	blade_class = BCLASS_PUNCH
