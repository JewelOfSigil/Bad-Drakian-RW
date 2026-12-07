// Bad End (modular_singleplayer).
// If a player with the "Bad End" content toggle enabled enters critical
// condition, they are taken to a small prison cell Jon maps in: their
// worn gear goes into the mapped badend chest, a single-use badend key
// is force-equipped to their neck, they are buckled to the mapped badend
// pillory (unresistable while the punishment runs), revived, and four
// Baothan pleasure cultists jaunt in and tickle them for five minutes.
// Then the cultists leave, the pillory can be resisted out of (5s), and
// the player unlocks the cell door with the key and retrieves their gear.
// Bad End state is runtime-only — nothing about it is saved in the
// character save (see the known limitation in modular_singleplayer/
// README.md). The trigger itself never sleeps: it runs from
// update_stat(), so all long-running work (cultist loops, the 5-minute
// timer) is async.

#define BADEND_DURATION (5 MINUTES)
#define BADEND_COOLDOWN (10 MINUTES)
#define BADEND_CULTIST_COUNT 4
#define BADEND_TICKLE_REPS 10

/// Trigger check, called from /mob/living/carbon/human/update_stat()
/// (health updates already resolve critical state, so this fires on
/// first entry into crit without polling). Returns TRUE if a scene
/// was started. Cheap fast-fails first: most mobs have no client or
/// the toggle off, so this is a single prefs check per health update.
/proc/badend_try_trigger(mob/living/carbon/human/victim)
	if(!istype(victim) || QDELETED(victim))
		return FALSE
	if(victim.badend_scene)
		return FALSE
	if(world.time < victim.badend_cooldown_until)
		return FALSE
	if(!victim.client?.prefs?.bad_end)
		return FALSE
	if(!victim.InCritical())
		return FALSE
	if(victim.stat == DEAD)
		return FALSE
	if(victim.buckled)
		return FALSE
	// The cell must exist before anything is touched: find the mapped
	// pillory (nearest to the victim), the mapped chest (nearest to
	// the pillory), and at least one free tile around the pillory for
	// a cultist. If any is missing, fail safe — leave the player in
	// crit and touch nothing.
	var/obj/structure/bondage/x_pillory/badend/pillory = badend_find_pillory(victim)
	if(!pillory)
		log_admin("Bad End: [key_name(victim)] entered crit with the Bad End toggle on, but no mapped badend pillory was found — scene not started.")
		return FALSE
	var/obj/structure/closet/crate/chest/badend/chest = badend_find_chest(pillory)
	if(!chest)
		log_admin("Bad End: [key_name(victim)] entered crit with the Bad End toggle on, but no mapped badend chest was found — scene not started.")
		return FALSE
	if(!length(badend_free_turfs(pillory)))
		log_admin("Bad End: [key_name(victim)] entered crit with the Bad End toggle on, but there is no free tile around the badend pillory — scene not started.")
		return FALSE
	var/datum/badend_scene/scene = new /datum/badend_scene(victim, pillory, chest)
	return scene.start()

/// Nearest mapped badend pillory to the victim, or null. One world
/// iteration per trigger (a rare event), so the cost is acceptable.
/proc/badend_find_pillory(mob/living/carbon/human/victim)
	var/obj/structure/bondage/x_pillory/badend/best
	var/best_dist = INFINITY
	for(var/obj/structure/bondage/x_pillory/badend/pillory as anything in world)
		if(QDELETED(pillory) || !isturf(pillory.loc))
			continue
		var/dist = get_dist(victim, pillory)
		if(dist < best_dist)
			best_dist = dist
			best = pillory
	return best

/// Nearest mapped badend chest to the pillory, or null. The chest
/// belongs to the cell, so it is measured from the pillory, not the
/// victim (who may enter crit anywhere on the map).
/proc/badend_find_chest(obj/structure/bondage/x_pillory/badend/pillory)
	var/obj/structure/closet/crate/chest/badend/best
	var/best_dist = INFINITY
	for(var/obj/structure/closet/crate/chest/badend/chest as anything in world)
		if(QDELETED(chest) || !isturf(chest.loc))
			continue
		var/dist = get_dist(pillory, chest)
		if(dist < best_dist)
			best_dist = dist
			best = chest
	return best

/// Free tiles around the pillory a cultist can stand on: cardinals
/// first, then diagonals. A tile counts if it is not dense and holds
/// no dense atom.
/proc/badend_free_turfs(obj/structure/bondage/x_pillory/badend/pillory)
	var/list/free_turfs = list()
	for(var/dir in list(NORTH, SOUTH, EAST, WEST, NORTHEAST, NORTHWEST, SOUTHEAST, SOUTHWEST))
		var/turf/T = get_step(pillory, dir)
		if(!T || T.density)
			continue
		var/blocked = FALSE
		for(var/atom/movable/thing as anything in T.contents)
			if(thing.density)
				blocked = TRUE
				break
		if(!blocked)
			free_turfs += T
	return free_turfs

/// One running Bad End scene.
/datum/badend_scene
	var/mob/living/carbon/human/victim
	var/obj/structure/bondage/x_pillory/badend/pillory
	var/obj/structure/closet/crate/chest/badend/chest
	var/list/mob/living/carbon/human/cultists = list()
	/// TRUE once the 5 minutes are up: cultists finish their current
	/// 10-rep loop, then leave; the pillory is resistible from now on.
	var/time_up = FALSE
	/// TRUE on an early end (disconnect, death, pillory gone, all
	/// cultists gone): cultists stop at once instead of finishing.
	var/scene_over = FALSE
	var/finished = FALSE

/datum/badend_scene/New(mob/living/carbon/human/victim, obj/structure/bondage/x_pillory/badend/pillory, obj/structure/closet/crate/chest/badend/chest)
	. = ..()
	src.victim = victim
	src.pillory = pillory
	src.chest = chest

/datum/badend_scene/proc/start()
	if(QDELETED(victim) || QDELETED(pillory) || QDELETED(chest))
		return FALSE
	victim.badend_scene = src
	// 1. Transport to the cell (the pillory's turf).
	victim.forceMove(get_turf(pillory))
	// 2. Everything worn goes into the chest. Held items stay held.
	badend_strip_to_chest(victim, chest)
	// 3. Single-use cell key, force-equipped to the neck slot. If the
	// neck is still occupied (a NODROP collar the strip could not
	// remove), the key goes into the victim's hands instead so it is
	// never deleted by a failed equip.
	var/obj/item/roguekey/badend/key = new /obj/item/roguekey/badend()
	if(victim.wear_neck)
		victim.put_in_hands(key)
		to_chat(victim, span_warning("A cold key is pressed into my hand — my neck is already occupied."))
	else
		victim.equip_to_slot_or_del(key, SLOT_NECK)
	// 4. Buckle to the pillory. Punishment on first, so no resist can
	// slip in between.
	pillory.punishment_active = TRUE
	if(!pillory.buckle_mob(victim, force = TRUE))
		// Could not buckle (already buckled elsewhere, pillory full):
		// abort before the revival — do not leave a half-started scene.
		log_admin("Bad End: [key_name(victim)] could not be buckled to the badend pillory — scene aborted.")
		pillory.punishment_active = FALSE
		victim.badend_scene = null
		return FALSE
	// 5. Revive to full health. The scene is the punishment, not a
	// death spiral.
	victim.revive(full_heal = TRUE)
	victim.SetUnconscious(0)
	victim.SetSleeping(0)
	if(victim.stat != CONSCIOUS)
		log_admin("Bad End: [key_name(victim)] was revived but is not conscious (stat [victim.stat]) — scene continuing anyway.")
	to_chat(victim, span_danger("Darkness takes me... and I wake somewhere else. Strapped down. Waiting."))
	// 6. Cultists jaunt in around the pillory.
	badend_spawn_cultists()
	if(!length(cultists))
		// No cultist could spawn after all (tiles taken in the
		// meantime): abort gracefully — the victim is conscious and
		// unbuckled in the cell, key in hand or on neck, gear in the
		// chest, and can leave. Never leave them strapped with no
		// cultists and no way out.
		pillory.punishment_active = FALSE
		pillory.unbuckle_mob(victim, force = TRUE)
		victim.badend_scene = null
		log_admin("Bad End: [key_name(victim)] reached the cell but no cultist could spawn — scene aborted, victim left free in the cell.")
		return FALSE
	// 7. The 5-minute timer. When it fires, the punishment ends; the
	// cultists finish their current loop and leave (see cultist_loop).
	addtimer(CALLBACK(src, PROC_REF(end_scene)), BADEND_DURATION)
	return TRUE

/// Move every worn item (plus underwear and legwear) into the chest.
/// Items that refuse to come off (TRAIT_NODROP, e.g. a cursed collar)
/// stay worn — gear is never deleted or dropped on the floor.
/datum/badend_scene/proc/badend_strip_to_chest(mob/living/carbon/human/victim, obj/structure/closet/crate/chest/badend/chest)
	for(var/obj/item/item as anything in victim.get_equipped_items(TRUE))
		if(item in victim.held_items)
			continue
		// transferItemToLoc unequips without force: NODROP items
		// return FALSE and stay worn.
		victim.transferItemToLoc(item, chest)
	if(victim.underwear)
		var/obj/item/bodypart/chest_bodypart = victim.get_bodypart(BODY_ZONE_CHEST)
		if(chest_bodypart)
			chest_bodypart.remove_bodypart_feature(victim.underwear.undies_feature)
		victim.underwear.forceMove(chest)
		victim.underwear = null
	if(victim.legwear_socks)
		var/obj/item/bodypart/chest_bodypart = victim.get_bodypart(BODY_ZONE_CHEST)
		if(chest_bodypart)
			chest_bodypart.remove_bodypart_feature(victim.legwear_socks.legwears_feature)
		victim.legwear_socks.forceMove(chest)
		victim.legwear_socks = null

/// Spawn the cultists on free tiles around the pillory (cardinals
/// first, then diagonals), jaunt-in effect, Baothan dress, then start
/// each cultist's tickle loop async.
/datum/badend_scene/proc/badend_spawn_cultists()
	var/list/spawn_turfs = badend_free_turfs(pillory)
	for(var/i in 1 to min(BADEND_CULTIST_COUNT, length(spawn_turfs)))
		var/turf/T = spawn_turfs[i]
		new /obj/effect/temp_visual/wizard(T)
		playsound(T, 'sound/blank.ogg', 50, TRUE, -1)
		var/mob/living/carbon/human/cultist = new /mob/living/carbon/human(T)
		cultist.name = "pleasure cultist"
		// Baothan regalia is cursed: it burns the unworthy. Cultists
		// are Baotha's own, so they carry the trait that exempts them.
		ADD_TRAIT(cultist, TRAIT_DEPRAVED, "badend")
		// Clientless NPC_AI_OFF humans fall asleep after 90s idle —
		// the scene lasts 5 minutes, so cultists must never sleep.
		ADD_TRAIT(cultist, TRAIT_NOSLEEP, "badend")
		badend_dress_cultist(cultist)
		cultists += cultist
		INVOKE_ASYNC(src, PROC_REF(cultist_loop), cultist)

/// Dress a cultist in Baothan attire: the full baothaarmor set, minus
/// the whip (cultists tickle with bare hands) and the satchel. Uses
/// the exact typepaths from /datum/outfit/job/roguetown/baothaarmor
/// (note the "boatha" typo in the collar typepath — copied as-is).
/datum/badend_scene/proc/badend_dress_cultist(mob/living/carbon/human/cultist)
	cultist.equip_to_slot_or_del(new /obj/item/clothing/suit/roguetown/armor/plate/baotha(), SLOT_ARMOR)
	cultist.equip_to_slot_or_del(new /obj/item/clothing/suit/roguetown/armor/leather/studded/baotha(), SLOT_SHIRT)
	cultist.equip_to_slot_or_del(new /obj/item/clothing/under/roguetown/platelegs/baotha(), SLOT_PANTS)
	cultist.equip_to_slot_or_del(new /obj/item/clothing/wrists/roguetown/bracers/baotha(), SLOT_WRISTS)
	cultist.equip_to_slot_or_del(new /obj/item/clothing/head/roguetown/helmet/heavy/baotha(), SLOT_HEAD)
	cultist.equip_to_slot_or_del(new /obj/item/storage/belt/rogue/leather/plaquegold/baotha(), SLOT_BELT)
	cultist.equip_to_slot_or_del(new /obj/item/clothing/gloves/roguetown/chain/baotha(), SLOT_GLOVES)
	cultist.equip_to_slot_or_del(new /obj/item/clothing/shoes/roguetown/anklets/baotha(), SLOT_SHOES)
	cultist.equip_to_slot_or_del(new /obj/item/clothing/neck/roguetown/gorget/boatha(), SLOT_NECK)

/// One cultist's tickle loop: pick a random spot, tickle it 10 times
/// (one 2-second do_after + one tickle per repetition, clothwipe sound),
/// then pick a new random spot. Runs until the 5 minutes are up — the
/// cultist finishes its current 10-rep loop first — or the scene ends
/// early, in which case it stops at once.
/datum/badend_scene/proc/cultist_loop(mob/living/carbon/human/cultist)
	while(!QDELETED(src) && !QDELETED(cultist) && !time_up && !scene_over)
		if(!badend_victim_valid())
			end_scene_early()
			break
		if(cultist.incapacitated())
			break
		var/list/spot = badend_random_spot(victim)
		if(!spot)
			break
		for(var/rep in 1 to BADEND_TICKLE_REPS)
			if(QDELETED(src) || QDELETED(cultist) || scene_over)
				break
			if(!badend_victim_valid())
				end_scene_early()
				break
			if(cultist.incapacitated())
				break
			playsound(cultist, "clothwipe", 100, TRUE)
			if(!do_after(cultist, 2 SECONDS, target = victim))
				break
			// Bare hands (tool null). bypass_checks = TRUE: the victim
			// is here by their own toggle, so the cultists are not
			// subject to the normal consent/exposure refusals — the
			// laughter, arousal, stamina drain and squirming still run.
			do_tickle(cultist, victim, spot["spot"], spot["check_zone"], SEX_FORCE_MID, null, TRUE)
	// The scene datum may have been finished (and deleted) while this
	// loop slept in a do_after — in that case leave without touching it
	// (calling a proc on a deleted datum would runtime).
	if(QDELETED(src))
		var/turf/leave_turf = get_turf(cultist)
		if(leave_turf)
			new /obj/effect/temp_visual/wizard/out(leave_turf)
			playsound(leave_turf, 'sound/blank.ogg', 50, TRUE, -1)
		qdel(cultist)
		return
	badend_cultist_leave(cultist)

/// Is the victim still in a state to be punished? Present, connected,
/// alive, and buckled to this scene's pillory. A failure here ends
/// the whole scene early (see cultist_loop).
/datum/badend_scene/proc/badend_victim_valid()
	if(QDELETED(victim) || QDELETED(pillory))
		return FALSE
	if(!victim.client)
		return FALSE
	if(victim.stat == DEAD)
		return FALSE
	if(victim.buckled != pillory)
		return FALSE
	return TRUE

/// A random tickle spot from Jon's list of five, mapped onto the
/// shared tickle_spot_for_zone(). Retries when the pick has nothing
/// to tickle (Genitals on a victim with none). Returns null only if
/// no category maps at all.
/datum/badend_scene/proc/badend_random_spot(mob/living/carbon/human/victim)
	for(var/attempt in 1 to 5)
		var/category = pick("breasts", "armpits", "genitals", "belly", "feet")
		var/list/spot
		switch(category)
			if("breasts")
				spot = tickle_spot_for_zone(victim, BODY_ZONE_CHEST, random_side = TRUE)
			if("armpits")
				spot = tickle_spot_for_zone(victim, pick(BODY_ZONE_L_ARM, BODY_ZONE_R_ARM), random_side = TRUE)
			if("genitals")
				spot = tickle_spot_for_zone(victim, BODY_ZONE_PRECISE_GROIN, random_side = TRUE)
			if("belly")
				spot = tickle_spot_for_zone(victim, BODY_ZONE_PRECISE_STOMACH)
			if("feet")
				spot = tickle_spot_for_zone(victim, pick(BODY_ZONE_PRECISE_L_FOOT, BODY_ZONE_PRECISE_R_FOOT), random_side = TRUE)
		if(spot)
			return spot
	return null

/// A cultist leaves: jaunt-out effect, then deleted.
/datum/badend_scene/proc/badend_cultist_leave(mob/living/carbon/human/cultist)
	cultists -= cultist
	if(QDELETED(cultist))
		badend_check_finished()
		return
	var/turf/T = get_turf(cultist)
	if(T)
		new /obj/effect/temp_visual/wizard/out(T)
		playsound(T, 'sound/blank.ogg', 50, TRUE, -1)
	qdel(cultist)
	badend_check_finished()

/// Normal end of the scene (the 5-minute timer). The punishment
/// stops now — the pillory is resistible — and the cultists finish
/// their current loop and leave. The scene itself finishes once the
/// last cultist has left (or the backstop timer below fires).
/datum/badend_scene/proc/end_scene()
	if(QDELETED(src) || scene_over)
		return
	time_up = TRUE
	if(pillory && !QDELETED(pillory))
		pillory.punishment_active = FALSE
	if(victim && !QDELETED(victim))
		to_chat(victim, span_notice("The cultists slow... and stop. The straps feel looser somehow. I could slip free now."))
	// Backstop: if a cultist is ever stuck (deleted externally, loop
	// wedged), the scene still finishes instead of lingering forever.
	addtimer(CALLBACK(src, PROC_REF(finish_scene)), 30 SECONDS)

/// Early end (disconnect, death, pillory gone, all cultists gone):
/// stop everything at once, free the victim if they are still there.
/// Idempotent — several cultists may call it at once.
/datum/badend_scene/proc/end_scene_early()
	if(QDELETED(src) || scene_over)
		return
	scene_over = TRUE
	time_up = TRUE
	if(pillory && !QDELETED(pillory))
		pillory.punishment_active = FALSE
		if(victim && !QDELETED(victim) && victim.buckled == pillory)
			pillory.unbuckle_mob(victim, force = TRUE)
	if(victim && !QDELETED(victim))
		to_chat(victim, span_warning("The cell fades... the punishment ends early."))
	addtimer(CALLBACK(src, PROC_REF(finish_scene)), 5 SECONDS)

/// If every cultist has left, the scene is over one way or another:
/// if the time is up (or it already ended early), finish; if the
/// cultists are all gone while the scene is still running, end it
/// early rather than leaving the victim strapped with no way out.
/datum/badend_scene/proc/badend_check_finished()
	if(finished || QDELETED(src))
		return
	if(length(cultists))
		return
	if(!time_up && !scene_over)
		end_scene_early()
		return
	finish_scene()

/// Clear the victim's scene pointer, set the retrigger cooldown, and
/// delete the datum. Idempotent.
/datum/badend_scene/proc/finish_scene()
	if(finished)
		return
	finished = TRUE
	if(victim && !QDELETED(victim) && victim.badend_scene == src)
		victim.badend_scene = null
		victim.badend_cooldown_until = world.time + BADEND_COOLDOWN
	qdel(src)
