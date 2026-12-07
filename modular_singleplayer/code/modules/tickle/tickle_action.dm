// "Tickle them" — bare-hands tickling through the ERP menu (sexcon route).
// Continuous, like spanking and rub_ears, using the sexcon speed/force
// toggles. The tickled spot comes from the user's zone selector, with the
// same mapping as the click route, except left/right is chosen randomly.
// The shared effect (laughter, arousal, stamina drain, squirming) lives in
// do_tickle() — see tickle.dm.

/datum/sex_action/tickle
	name = "Tickle them"
	do_time = 2.5 SECONDS
	continous = TRUE
	stamina_cost = 0.5
	check_same_tile = FALSE
	category = SEX_CATEGORY_HANDS

/datum/sex_action/tickle/shows_on_menu(mob/living/carbon/human/user, mob/living/carbon/human/target)
	if(!(. = ..()))
		return FALSE
	// Jon's rule: the target must be sexable OR free-use.
	if(!tickle_target_consents(target))
		return FALSE
	return TRUE

/datum/sex_action/tickle/can_perform(mob/living/carbon/human/user, mob/living/carbon/human/target)
	if(!(. = ..()))
		return FALSE
	// Jon's rule: the target must be sexable OR free-use.
	if(!tickle_target_consents(target))
		return FALSE
	if(!user.sexcon.Adjacent_Or_Closet(target))
		return FALSE
	// The spot must exist and be bare skin (unless the target is free-use,
	// which bypasses the exposure check). Checked again on every tick in
	// do_tickle(), since the zone can change mid-action.
	var/zone = user.zone_selected
	if(!zone)
		zone = BODY_ZONE_CHEST
	var/list/spot = tickle_spot_for_zone(target, zone, random_side = TRUE)
	if(!spot)
		return FALSE
	if(!target.sexcon?.freeuse && !tickle_spot_exposed(target, spot["check_zone"]))
		return FALSE
	return TRUE

/datum/sex_action/tickle/on_start(mob/living/carbon/human/user, mob/living/carbon/human/target)
	user.visible_message(span_notice("[user] reaches out to tickle [target]..."))

/datum/sex_action/tickle/on_perform(mob/living/carbon/human/user, mob/living/carbon/human/target, datum/callback/still_active)
	var/zone = user.zone_selected
	if(!zone)
		zone = BODY_ZONE_CHEST
	// Same mapping as the click route, left/right chosen randomly.
	var/list/spot = tickle_spot_for_zone(target, zone, random_side = TRUE)
	if(!spot)
		to_chat(user, span_warning("That isn't a ticklish spot."))
		return
	var/force = user.sexcon ? user.sexcon.force : SEX_FORCE_MID
	do_tickle(user, target, spot["spot"], spot["check_zone"], force, null)

/datum/sex_action/tickle/on_finish(mob/living/carbon/human/user, mob/living/carbon/human/target)
	user.visible_message(span_notice("[user] stops tickling [target]."))

/datum/sex_action/tickle/is_finished(mob/living/carbon/human/user, mob/living/carbon/human/target)
	if(user.sexcon.finished_check())
		return TRUE
	return FALSE
