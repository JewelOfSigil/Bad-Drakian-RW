// Bad End types (modular_singleplayer). The mapped objects for the Bad
// End scene: the pillory in the cell, the gear chest outside it, and the
// single-use cell key. The mapping contract (what Jon places in the map)
// is in modular_singleplayer/README.md.

// The cell-door lock id. The mapped cell door (a mineral door) must use
// this lockid, and the badend key below shares it through GLOB.lockids —
// that is how the key opens only that door and nothing else.
/obj/structure/bondage/x_pillory/badend
	name = "bad end pillory"
	desc = "A brutal restraint shaped like a cross. Dark straps hold the victim fast — something is keeping them locked in place."
	// TRUE while the punishment is running: the victim cannot resist out.
	var/punishment_active = FALSE

/obj/structure/bondage/x_pillory/badend/user_unbuckle_mob(mob/living/buckled_mob, mob/living/user)
	// While the punishment is active, nobody gets the victim out — not
	// the victim resisting, and not a bystander unstrapping them.
	if(punishment_active)
		to_chat(user, span_warning("The straps hold fast — something unseen keeps [buckled_mob] locked in place."))
		return
	// NOTE: do NOT call ..() here — that is the x-pillory's own
	// user_unbuckle_mob, which runs its own 10s/3s do_after before
	// unbuckling. This override does its own timing, then unbuckles
	// directly (unbuckle_mob runs post_unbuckle_mob, resetting the
	// pillory's mob offsets).
	if(user == buckled_mob)
		// Punishment over: the victim can resist out in 5 seconds
		// (the base x-pillory takes 10).
		to_chat(user, span_warning("You struggle against the tight straps..."))
		if(do_after(user, 5 SECONDS, src))
			user.visible_message(span_warning("[user] manages to unstrap [user.p_them()]self from [src]!"), \
				span_notice("You manage to unstrap yourself from [src]!"))
			unbuckle_mob(buckled_mob)
		return
	// Someone else unstrapping them: the base behaviour (3 seconds).
	user.visible_message(span_notice("[user] starts unstrapping [buckled_mob] from [src]..."), \
		span_notice("You start unstrapping [buckled_mob] from [src]..."))
	if(do_after(user, 3 SECONDS, src))
		unbuckle_mob(buckled_mob)

// The gear chest outside the cell. Unlocked by default (the base chest
// type is unlocked unless locked); no lockid, so no key can lock it.
/obj/structure/closet/crate/chest/badend
	name = "bad end chest"
	desc = "A sturdy chest, left unlocked. Someone's belongings are inside."
	locked = FALSE

// The single-use cell key. Force-equipped to the victim's neck slot at
// the start of the scene. lockid "badend" shares its lockhash with the
// mapped cell door through GLOB.lockids, so it opens only that door.
// Consumed on a successful unlock — see pre_attack below.
/obj/item/roguekey/badend
	name = "bad end key"
	desc = "A cold iron key. It feels like it only ever opens one door — once."
	icon_state = "iron"
	lockid = "badend"

/obj/item/roguekey/badend/pre_attack(atom/target, mob/living/user, params)
	// A successful click-unlock consumes the key: if this is a locked
	// mineral door whose lock matches, let the attack run (return FALSE)
	// and check a tick later whether the door is now unlocked.
	if(istype(target, /obj/structure/mineral_door))
		var/obj/structure/mineral_door/door = target
		if(door.locked && door.lockhash == lockhash)
			addtimer(CALLBACK(src, PROC_REF(badend_consume_if_unlocked), door, user), 1)
	return ..()

/obj/item/roguekey/badend/proc/badend_consume_if_unlocked(obj/structure/mineral_door/door, mob/living/user)
	if(QDELETED(src) || QDELETED(door))
		return
	// Only consume if the door actually got unlocked by this key.
	if(door.locked)
		return
	if(user)
		to_chat(user, span_notice("The key crumbles to dust in my hand..."))
	playsound(get_turf(src), 'sound/vo/mobs/skel/skeleton_laugh.ogg', 100, TRUE)
	qdel(src)
