// Vars added to existing types by character persistence, and the admin
// verb. Kept in one file so the footprint on the rest of the codebase is
// easy to see.

// A human built from a save. Read by the roundstart equip/transfer steps
// so they skip re-equipping and re-classing a loaded character.
/mob/living/carbon/human/var/persistence_save_loaded = FALSE

// The lobby player's answer to the roundstart ready-up prompt: which save
// kind to load ("main"/"familiar"/"gnoll"), or "" for a fresh character.
// Cleared when the player unreadies or switches character.
/mob/dead/new_player/var/persistence_load_kind = ""
/mob/dead/new_player/var/persistence_load_asked = FALSE

// One LearnSpell use granted by a character load. The mind's
// check_learnspell() (code/datums/mind.dm) honours it: while the flag is
// set, LearnSpell is present even when all spell points are spent. The
// flag is cleared the first time check_learnspell() grants from it, so
// the grant is one use per load.
// NOTE: this flag is spent on the grant, not on the change — if the
// player opens the LearnSpell picker and closes it without changing
// anything, a later check_learnspell() call may remove LearnSpell again.
// That is a known Prototype 1 limitation.
/datum/mind/var/persistence_learnspell_grant = FALSE

// Manual Character Save — admin-only verb (Server category). Saves every
// character immediately, reports how many and how long it took, and
// disables joining while the save runs (with a watchdog to re-enable it).
// Ported from Crestfallen's "Test Character Save" verb, renamed.
/datum/admins/proc/manual_character_save()
	set category = "-Server-"
	set name = "Manual Character Save"
	set desc = "Save every character immediately (character persistence)"
	if(!check_rights(R_ADMIN))
		return
	if(SScharacter_persistence.manual_save_running)
		to_chat(usr, span_warning("A manual character save is already running."))
		return
	var/start = world.realtime
	var/count = SScharacter_persistence.manual_save_all()
	var/took = (world.realtime - start) / 10
	if(count == -1)
		to_chat(usr, span_warning("A manual character save is already running."))
		return
	if(count == -2)
		to_chat(usr, span_danger("Manual Character Save crashed part-way. See the admin log. Joining was re-enabled by the watchdog."))
		message_admins("[key_name(usr)] ran Manual Character Save — it crashed part-way. See the admin log.")
		return
	to_chat(usr, span_notice("Manual Character Save: saved [count] character\s in [took] second\s."))
	message_admins("[key_name(usr)] ran Manual Character Save: [count] character\s in [took] second\s.")
	log_admin("[key_name(usr)] ran Manual Character Save: [count] characters in [took] seconds.")
