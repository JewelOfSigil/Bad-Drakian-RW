// Tickle interactions (modular_singleplayer).
// Two routes share one effect (do_tickle()): clicking a carbon mob with a
// tickle tool while the tickle intent is selected, and the "Tickle them"
// sexcon action (bare hands, ERP menu). Tickling is transient runtime
// state only — nothing about it is saved in the character save.
// Effects: laughter + arousal + stamina drain + squirming. No damage,
// no wounds, never injures.

/// The whole registry of tickle tools. Add a new tool typepath here and it
/// works on both routes — do not scatter istype checks around the codebase.
/proc/tickle_tool_types()
	var/static/list/tools = list(
		/obj/item/natural/feather,
		/obj/item/dye_brush,
		/obj/item/armor_brush,
	)
	return tools

/proc/is_tickle_tool(obj/item/I)
	if(!istype(I))
		return FALSE
	for(var/tool_type in tickle_tool_types())
		if(istype(I, tool_type))
			return TRUE
	return FALSE

/// Jon's consent rule: the target must be sexable OR free-use. Free-use is
/// the target's own sexcon flag (set from their free_use_default pref).
/proc/tickle_target_consents(mob/living/carbon/human/target)
	if(!target)
		return FALSE
	if(target.client?.prefs?.sexable)
		return TRUE
	if(target.sexcon?.freeuse)
		return TRUE
	return FALSE

/// Map a targeted zone to the tickled spot: list("spot" = display name,
/// "check_zone" = BODY_ZONE to run the exposure check against).
/// random_side: left/right is chosen randomly instead of from the zone
/// (sexcon route). Returns null when the zone is not a ticklish spot.
/proc/tickle_spot_for_zone(mob/living/carbon/human/target, zone, random_side = FALSE)
	var/spot
	var/check_zone
	switch(zone)
		if(BODY_ZONE_L_ARM, BODY_ZONE_R_ARM)
			var/left = (zone == BODY_ZONE_L_ARM)
			if(random_side)
				left = prob(50)
			var/side = left ? "left" : "right"
			spot = "[side] armpit"
			check_zone = left ? BODY_ZONE_L_ARM : BODY_ZONE_R_ARM
		if(BODY_ZONE_PRECISE_STOMACH)
			// Belly is belly and bellybutton.
			spot = pick("belly", "bellybutton")
			check_zone = BODY_ZONE_PRECISE_STOMACH
		if(BODY_ZONE_CHEST)
			// Breasts (if applicable) and nipples.
			if(target.getorganslot(ORGAN_SLOT_BREASTS))
				spot = pick("breasts", "nipples")
			else
				spot = "chest"
			check_zone = BODY_ZONE_CHEST
		if(BODY_ZONE_PRECISE_GROIN, BODY_ZONE_TAUR)
			// Randomly one of whatever genitals the victim has.
			var/list/genitals = list()
			if(target.getorganslot(ORGAN_SLOT_PENIS))
				genitals += "penis"
			if(target.getorganslot(ORGAN_SLOT_VAGINA))
				genitals += "vagina"
			if(target.getorganslot(ORGAN_SLOT_TESTICLES))
				genitals += "testicles"
			if(!length(genitals))
				return null
			spot = pick(genitals)
			check_zone = zone
		if(BODY_ZONE_HEAD)
			spot = "neck"
			check_zone = BODY_ZONE_PRECISE_NECK
		if(BODY_ZONE_L_LEG, BODY_ZONE_R_LEG)
			var/left = (zone == BODY_ZONE_L_LEG)
			if(random_side)
				left = prob(50)
			var/side = left ? "left" : "right"
			spot = "[side] inner thigh"
			check_zone = left ? BODY_ZONE_L_LEG : BODY_ZONE_R_LEG
		if(BODY_ZONE_PRECISE_L_FOOT, BODY_ZONE_PRECISE_R_FOOT)
			var/left = (zone == BODY_ZONE_PRECISE_L_FOOT)
			if(random_side)
				left = prob(50)
			var/side = left ? "left" : "right"
			spot = "[side] foot"
			check_zone = left ? BODY_ZONE_PRECISE_L_FOOT : BODY_ZONE_PRECISE_R_FOOT
		else
			return null
	return list("spot" = spot, "check_zone" = check_zone)

/// Is the tickled spot bare skin? Modeled on
/// /obj/item/armor_brush/proc/brushing_area_exposed: worn clothing coverage
/// (dynamic), underwear, socks, chastity device. So bikini armor exposes
/// the belly, footwraps expose the feet, and a skirt with no pants or
/// underwear exposes groin and legs — all through the clothing's own
/// body_parts_covered, nothing special-cased per garment.
/proc/tickle_spot_exposed(mob/living/carbon/human/target, spot_zone)
	for(var/obj/item/covering as anything in target.get_equipped_items(include_pockets = FALSE, include_beltslots = FALSE))
		if(!istype(covering) || (covering in target.held_items))
			continue
		if(zone2covered(spot_zone, covering.body_parts_covered_dynamic) || (spot_zone == BODY_ZONE_TAUR && (covering.body_parts_covered_dynamic & (LEG_LEFT|LEG_RIGHT|GROIN))))
			return FALSE
	var/obj/item/undies/underwear = target.underwear
	if(istype(underwear))
		if(spot_zone == BODY_ZONE_PRECISE_GROIN || spot_zone == BODY_ZONE_TAUR || (spot_zone == BODY_ZONE_CHEST && underwear.covers_breasts))
			return FALSE
		if(spot_zone == BODY_ZONE_PRECISE_STOMACH && (istype(underwear, /obj/item/undies/leotard) || istype(underwear, /obj/item/undies/athletic_leotard)))
			return FALSE
	var/body_zone = check_zone(spot_zone)
	if(target.legwear_socks && (body_zone == BODY_ZONE_L_LEG || body_zone == BODY_ZONE_R_LEG || body_zone == BODY_ZONE_TAUR))
		return FALSE
	if(target.chastity_device && (spot_zone == BODY_ZONE_PRECISE_GROIN || spot_zone == BODY_ZONE_TAUR))
		return FALSE
	return TRUE

/// The shared tickle effect, used by both routes. Returns TRUE if the
/// tickle landed. No damage, no wounds — laughter, arousal, stamina drain
/// and squirming only.
/proc/do_tickle(mob/living/carbon/human/user, mob/living/carbon/human/target, spot, spot_zone, force = SEX_FORCE_MID, obj/item/tool = null)
	if(!user || !target || QDELETED(user) || QDELETED(target))
		return FALSE
	if(user.incapacitated())
		return FALSE
	if(user != target && !user.Adjacent(target))
		return FALSE
	// Consent: sexable OR free-use. Tickling yourself needs none.
	if(user != target && !tickle_target_consents(target))
		to_chat(user, span_warning("[target] doesn't want to be touched."))
		return FALSE
	// Bare skin only — unless the target is free-use, which bypasses the
	// exposure check the same way it does for other sexcon actions.
	if(!target.sexcon?.freeuse && !tickle_spot_exposed(target, spot_zone))
		to_chat(user, span_warning("[target]'s [spot] is covered by clothing."))
		return FALSE
	var/with_what = tool ? " with [tool]" : ""
	user.visible_message(span_notice("[user] tickles [target]'s [spot][with_what]!"), span_notice("I tickle [target]'s [spot][with_what]!"))
	// Laughter: the laugh emote plays the target's species laugh sound.
	// (A TRAIT_DETACHED target will not laugh — the message above still shows.)
	target.emote("laugh")
	// Arousal, scaled by force, through the standard sexcon path.
	if(user.sexcon)
		var/arousal_amt = 1 + force * 0.4
		user.sexcon.perform_sex_action(target, arousal_amt, 0, TRUE)
	// Stamina drain on the target, scaled by force.
	target.adjustStaminaLoss(3 + force)
	// Squirming: a wiggle message, and a small chance of briefly losing
	// balance — a stumble in place, never a hard stun, never damage.
	target.visible_message(span_notice("[target] squirms and wriggles, helpless with laughter!"))
	if(prob(15))
		target.OffBalance(10)
		to_chat(target, span_warning("I stumble, helpless with laughter!"))
	return TRUE

/// Click-route entry point, called from a tickle tool's pre_attack.
/// One click starts the repeating tickle loop (tickle_click_loop) instead
/// of a single instant tickle — see that proc for the timing.
/// Returns TRUE when the click was handled as a tickle (loop started, or a
/// refused tickle attempt), so the attack chain stops. Returns FALSE when
/// this is not a tickle click at all, so the item's normal pre_attack and
/// attack behaviour runs unchanged.
/proc/tickle_try_pre_attack(atom/target, mob/living/user, obj/item/tool)
	if(!ishuman(target) || !isliving(user))
		return FALSE
	if(!istype(user.a_intent, /datum/intent/tickle))
		return FALSE
	if(!is_tickle_tool(tool))
		return FALSE
	var/mob/living/carbon/human/tickler = user
	var/mob/living/carbon/human/victim = target
	if(tickler.incapacitated() || QDELETED(tickler) || QDELETED(victim))
		return TRUE
	if(tickler != victim && !tickler.Adjacent(victim))
		return TRUE
	// A loop is already running on this user: do_after's action lock
	// (user.doing) would reject a second one anyway, and the click
	// cooldown throttles re-clicks — consume the click without starting
	// another loop, so repeated clicking can never stack loops.
	// DEBUG (temporary, 2026-12-06): trace the loop until the do-after
	// is confirmed working, then remove these lines.
	if(tickler.doing)
		to_chat(tickler, "DEBUG tickle: already doing, not starting loop")
		return TRUE
	to_chat(tickler, "DEBUG tickle: starting loop")
	tickle_click_loop(tickler, victim, tool)
	return TRUE

/// The click-route tickle loop. One click starts it; each cycle is a
/// 2-second do_after against the victim, and the shared tickle effect
/// (do_tickle()) lands once per completed cycle. The loop then repeats
/// the next cycle automatically — no re-click needed.
/// Modeled on the repeating while(do_after(...)) loops used for hearth
/// fanning, shovel digging and training-dummy practice. do_after has no
/// callback mechanism for sounds, so each 2-second cycle is chunked
/// into four 0.5-second do_afters, with the clothwipe sound played
/// before each chunk — that is how the wipe is heard a few times during
/// the cycle rather than only after it. Each chunk is its own do_after,
/// so moving, swapping the tool or being interrupted ends the cycle —
/// and the loop — at once. (Each chunk shows its own short progress
/// bar instead of one continuous 2-second bar; that is the tradeoff
/// for hearing the sound during the cycle.)
/proc/tickle_click_loop(mob/living/carbon/human/tickler, mob/living/carbon/human/victim, obj/item/tool)
	// DEBUG (temporary, 2026-12-06): trace the loop until the do-after
	// is confirmed working, then remove these lines.
	to_chat(tickler, "DEBUG tickle: loop entered")
	var/cycle_chunks = 4
	var/chunk_time = (2 SECONDS) / cycle_chunks
	while(TRUE)
		// --- Re-check everything at the start of each cycle. The zone
		// may have changed between cycles, so it is re-read each time. ---
		if(QDELETED(tickler) || QDELETED(victim))
			return
		if(tickler.incapacitated() || victim.stat != CONSCIOUS)
			return
		if(tickler != victim && !tickler.Adjacent(victim))
			return
		// Same tickle tool still in the active hand, tickle intent
		// still selected. (do_after's needhand check also ends a chunk
		// at once if the held item changes mid-cycle.)
		if(tickler.get_active_held_item() != tool || !is_tickle_tool(tool))
			return
		if(!istype(tickler.a_intent, /datum/intent/tickle))
			return
		// Consent: sexable OR free-use. Tickling yourself needs none.
		if(tickler != victim && !tickle_target_consents(victim))
			to_chat(tickler, span_warning("[victim] doesn't want to be touched."))
			return
		var/zone = tickler.zone_selected
		if(!zone)
			zone = BODY_ZONE_CHEST
		var/list/spot = tickle_spot_for_zone(victim, zone)
		if(!spot)
			to_chat(tickler, span_warning("That isn't a ticklish spot."))
			return
		var/spot_name = spot["spot"]
		var/spot_zone = spot["check_zone"]
		// Bare skin only — unless the target is free-use.
		if(!victim.sexcon?.freeuse && !tickle_spot_exposed(victim, spot_zone))
			to_chat(tickler, span_warning("[victim]'s [spot_name] is covered by clothing."))
			return
		// --- One 2-second cycle. ---
		// DEBUG (temporary, 2026-12-06): trace the loop until the
		// do-after is confirmed working, then remove these lines.
		to_chat(tickler, "DEBUG tickle: cycle start, chunk_time=[chunk_time]")
		var/interrupted = FALSE
		for(var/i in 1 to cycle_chunks)
			// The turf-wiping cloth sound, same key and call as the
			// broom's sweep ("clothwipe" resolves to a random pick of
			// the three cloth_wipe foley files).
			playsound(tickler, "clothwipe", 100, TRUE)
			var/chunk_result = do_after(tickler, chunk_time, target = victim)
			to_chat(tickler, "DEBUG tickle: chunk [i]/[cycle_chunks] do_after=[chunk_result]")
			if(!chunk_result)
				interrupted = TRUE
				break
		if(interrupted)
			to_chat(tickler, "DEBUG tickle: interrupted, loop ending")
			return
		to_chat(tickler, "DEBUG tickle: cycle complete, tickling")
		tickler.changeNext_move(CLICK_CD_MELEE)
		// do_tickle() re-checks consent, exposure and adjacency itself,
		// so a change during the final chunk still lands safely — and
		// if it refuses, the next cycle's re-check ends the loop.
		do_tickle(tickler, victim, spot_name, spot_zone, SEX_FORCE_MID, tool)
