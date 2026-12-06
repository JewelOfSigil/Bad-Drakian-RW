// Character persistence subsystem. Named SScharacter_persistence on
// purpose: Bad Drakian already has an SSpersistence (trophies, recent
// modes, antag reputation — code/controllers/subsystem/persistence.dm),
// and this must not touch it or its CollectData() call.
SUBSYSTEM_DEF(character_persistence)
	name = "Character Persistence"
	init_order = INIT_ORDER_PERSISTENCE
	flags = SS_NO_FIRE

	var/manual_save_running = FALSE
	var/manual_save_started_at = 0

/datum/controller/subsystem/character_persistence/proc/save_file_name(ckey, char_name, kind)
	var/datum/character_save/CS = new /datum/character_save()
	return CS.save_path(ckey, char_name, kind)

// Save one character (human or familiar) as they are right now.
// Returns the datum on success, null on failure (logged).
/datum/controller/subsystem/character_persistence/proc/save_character(mob/living/M, left_far_travel = FALSE)
	if(!M || !M.mind || !M.ckey)
		return null
	var/datum/character_save/CS = new /datum/character_save()
	if(!CS.capture_from(M, left_far_travel))
		return null
	if(!CS.write_to_disk())
		CS.log_save_error("write_to_disk failed for [M.real_name] ([CS.kind])")
		return null
	return CS

// Save every player character in the round, including logged-out mobs
// standing in the world (a logged-out mob keeps its mind and key) and
// dead characters (they save, and revive at full health on load — locked).
// Returns the number saved.
/datum/controller/subsystem/character_persistence/proc/save_all_characters()
	var/count = 0
	for(var/mob/living/carbon/human/H in GLOB.human_list)
		if(!H.mind || !H.mind.key)
			continue
		if(save_character(H))
			count++
	for(var/mob/living/simple_animal/pet/familiar/F in GLOB.mob_list)
		if(!F.mind || !F.mind.key)
			continue
		if(save_character(F))
			count++
	return count

// ---- Load: finding saves ----

// Every save kind that exists for this client's active slot character.
/datum/controller/subsystem/character_persistence/proc/list_saves_for_client(client/C)
	if(!C?.prefs)
		return list()
	var/datum/character_save/CS = new /datum/character_save()
	return CS.list_kinds_for_slot(C.ckey, C.prefs.real_name)

// Load one saved kind for this client. Returns the datum, or null.
/datum/controller/subsystem/character_persistence/proc/load_save_for_client(client/C, kind)
	if(!C?.prefs)
		return null
	var/datum/character_save/CS = new /datum/character_save()
	if(!CS.read_from_disk(C.ckey, C.prefs.real_name, kind))
		return null
	return CS

// ---- Load: prompts ----

// Ask the player which save to rejoin as, if any exist for their active
// slot. Returns the chosen kind ("main"/"familiar"/"gnoll"), or "" for a
// fresh character. Only saves that exist are offered.
/datum/controller/subsystem/character_persistence/proc/ask_which_save(client/C)
	var/list/kinds = list_saves_for_client(C)
	if(!length(kinds))
		return ""
	var/list/choices = list()
	var/first_label
	for(var/kind in kinds)
		var/label = "Main"
		if(kind == CHARACTER_SAVE_KIND_FAMILIAR)
			label = "Familiar"
		else if(kind == CHARACTER_SAVE_KIND_GNOLL)
			label = "Gnoll"
		var/full_label = "[label] — [C.prefs.real_name]"
		if(!first_label)
			first_label = full_label
		choices[full_label] = kind
	choices["Fresh character (no save)"] = ""
	var/choice = input(C.mob, "You have a saved character for this slot. Rejoin as the saved character, or start fresh?", "Saved character", first_label) as null|anything in choices
	if(!choice)
		return ""
	return choices[choice]

// ---- Load: latejoin ----

// Latejoin hook, called from the lobby's late_join branch BEFORE the role
// list is shown. If the player picks a save, spawns them straight into it
// (saved job wins, equip skipped) and returns TRUE so the caller skips
// LateChoices(). Returns FALSE for a fresh join.
// Note: Topic() runs on the new_player mob; alert()/input() here are the
// same synchronous prompts Far Travel already uses.
/datum/controller/subsystem/character_persistence/proc/offer_latejoin_load(mob/dead/new_player/NP)
	if(!NP?.client)
		return FALSE
	var/kind = ask_which_save(NP.client)
	if(!kind)
		return FALSE
	return spawn_loaded_latejoin(NP, kind)

// Spawn a saved character as a latejoin. Mirrors AttemptLateSpawn's tail
// (AssignRole -> create_character -> SendToLateJoin -> manifest), except
// the job equip step and the class/post-equipment steps are skipped: the
// loaded character already has their class and their gear.
/datum/controller/subsystem/character_persistence/proc/spawn_loaded_latejoin(mob/dead/new_player/NP, kind)
	var/client/join_client = NP.client
	var/datum/mind/join_mind = NP.mind
	if(!join_client || !join_mind)
		return FALSE
	var/datum/character_save/CS = load_save_for_client(join_client, kind)
	if(!CS)
		to_chat(NP, span_warning("That save could not be loaded. Joining fresh instead."))
		return FALSE
	if(!CS.job_title)
		to_chat(NP, span_warning("That save has no job. Joining fresh instead."))
		return FALSE
	if(NP.spawning || NP.latejoin_in_progress)
		return FALSE
	NP.latejoin_in_progress = TRUE
	if(!SSjob.AssignRole(NP, CS.job_title, TRUE))
		NP.latejoin_in_progress = FALSE
		to_chat(NP, span_warning("Could not take the saved job ([CS.job_title]). Joining fresh instead."))
		return FALSE
	var/mob/living/character = NP.create_character(TRUE)
	if(QDELETED(character))
		NP.latejoin_in_progress = FALSE
		return FALSE
	character.islatejoin = TRUE
	if(!ishuman(character))
		NP.latejoin_in_progress = FALSE
		return FALSE
	var/mob/living/carbon/human/H = character
	// Apply the save (state, gear, health, spells, stash, Meister account).
	// Placement happens after SendToLateJoin, below, so the latejoin
	// positioning does not overwrite the saved location.
	if(!CS.apply_to(H))
		NP.latejoin_in_progress = FALSE
		to_chat(H, span_warning("Your save could not be applied. You joined with a fresh character instead."))
		log_admin("Character persistence: apply_to failed for [join_client.ckey]/[CS.real_name] ([kind]) at latejoin; fresh character kept.")
		return FALSE
	var/datum/job/job = SSjob.GetJob(H.job)
	if(job && !job.override_latejoin_spawn(H))
		SSjob.SendToLateJoin(H)
	CS.apply_placement(H)
	SSticker.minds += H.mind
	var/mob/living/carbon/human/humanc = H
	GLOB.joined_player_list += H.ckey
	GLOB.character_list[H.mobid] = "[H.ckey] was [H.real_name] ([H.job])<BR>"
	GLOB.character_ckey_list[H.real_name] = H.ckey
	log_character("[H.ckey] - [H.real_name] - [H.job] (loaded save)")
	if(GLOB.respawncounts[H.ckey])
		GLOB.respawncounts[H.ckey]++
	else
		GLOB.respawncounts[H.ckey] = 1
	// No setup_class_handler / try_apply_character_post_equipment: a loaded
	// character already has their class and their gear.
	log_manifest(H.mind.key, H.mind, H, latejoin = TRUE)
	if(H.client)
		H.client.update_ooc_verb_visibility()
	NP.latejoin_in_progress = FALSE
	return TRUE

// ---- Load: roundstart ----

// Roundstart hook, called from SSticker.create_characters() after a ready
// player has been built. If that player answered yes to the ready-up
// prompt, applies their save and marks the human so the equip step and
// the class/post-equipment steps skip them.
/datum/controller/subsystem/character_persistence/proc/apply_roundstart_load(mob/dead/new_player/player)
	if(!player?.new_character || !ishuman(player.new_character))
		return FALSE
	if(!player.persistence_load_kind)
		return FALSE
	var/datum/character_save/CS = load_save_for_client(player.client, player.persistence_load_kind)
	if(!CS)
		to_chat(player, span_warning("Your save could not be loaded. Starting fresh instead."))
		log_admin("Character persistence: apply failed for [player.ckey] at roundstart; fresh character kept.")
		player.persistence_load_kind = ""
		return FALSE
	var/mob/living/carbon/human/H = player.new_character
	if(!CS.apply_to(H))
		to_chat(player, span_warning("Your save could not be applied. Starting fresh instead."))
		log_admin("Character persistence: apply_to failed for [player.ckey]/[CS.real_name] at roundstart; fresh character kept.")
		player.persistence_load_kind = ""
		return FALSE
	CS.apply_placement(H)
	return TRUE

// ---- Manual save verb support ----

// Save every character immediately. Joining is disabled while the save
// runs (GLOB.enter_allowed, the same lock the "Toggle Entering" verb
// flips), and a watchdog re-enables it one tick later if the save is
// still marked running — which only happens if the save crashed, since
// the save itself is synchronous.
/datum/controller/subsystem/character_persistence/proc/manual_save_all()
	if(manual_save_running)
		return -1
	manual_save_running = TRUE
	manual_save_started_at = world.realtime
	var/old_enter_allowed = GLOB.enter_allowed
	GLOB.enter_allowed = FALSE
	addtimer(CALLBACK(src, PROC_REF(manual_save_watchdog), old_enter_allowed), 1)
	var/count = 0
	try
		count = save_all_characters()
	catch(var/exception/E)
		log_admin("Character persistence: Manual Character Save crashed: [E]")
		message_admins("Character persistence: Manual Character Save crashed: [E]")
		count = -2
	GLOB.enter_allowed = old_enter_allowed
	manual_save_running = FALSE
	return count

/datum/controller/subsystem/character_persistence/proc/manual_save_watchdog(old_enter_allowed)
	if(!manual_save_running)
		return
	// The save crashed mid-run: joining was left disabled, so restore it.
	GLOB.enter_allowed = old_enter_allowed
	manual_save_running = FALSE
	log_admin("Character persistence: Manual Character Save watchdog fired — the save was still marked running after one tick, so joining was re-enabled. The save may be incomplete.")
	message_admins("Character persistence: Manual Character Save watchdog fired — joining re-enabled after an interrupted save.")
