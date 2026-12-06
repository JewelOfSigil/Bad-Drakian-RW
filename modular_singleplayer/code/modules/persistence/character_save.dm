// Character persistence for Bad Drakian (single-player).
// Character saves only — no world persistence. Adapted from the
// Crestfallen character-save design; all field choices here were verified
// against the Bad Drakian code in this checkout, not copied from Crestfallen.
//
// Save layout (one file per character, per kind):
//   data/player_saves/[first letter of ckey]/[ckey]/[character-name]/[kind].sav
// where [kind] is "main", "familiar" or "gnoll". The backup of the previous
// generation lives next to it as "[kind].backup". A save is only trusted if
// it carries a supported version, a matching checksum, and the completion
// marker written last by the atomic write.

#define CHARACTER_SAVE_VERSION_MIN 1
#define CHARACTER_SAVE_VERSION_MAX 1

#define CHARACTER_SAVE_KIND_MAIN "main"
#define CHARACTER_SAVE_KIND_FAMILIAR "familiar"
#define CHARACTER_SAVE_KIND_GNOLL "gnoll"

// Lasting trait sources only. Passing sources (spells, drink, status
// effects, worn gear, TRAIT_GENERIC) are never saved. Verified against
// code/__DEFINES/trait_sources.dm: there is no "background" or "curse"
// trait source in Bad Drakian, so whatever source string is actually in
// status_traits is what gets saved, filtered by this list.
#define CHARACTER_SAVE_LASTING_TRAIT_SOURCES list("job", "virtue", "species", "roundstart", "adventurer", "origin", "miracle")

// Status effects worth saving: only effects with an infinite duration
// (duration = -1) whose removal is condition-driven. Finite-duration
// effects carry a world.time expiry that is meaningless across a reboot.
// Verified against code/datums/status_effects/rogue/.
#define CHARACTER_SAVE_STATUS_EFFECTS list( \
	/datum/status_effect/debuff/bleeding, \
	/datum/status_effect/debuff/bleedingworse, \
	/datum/status_effect/debuff/bleedingworst, \
	/datum/status_effect/debuff/excomm, \
	/datum/status_effect/debuff/apostasy, \
	/datum/status_effect/debuff/rotted_zombie)

/datum/character_save
	// Identity
	var/ckey
	var/slot = 1
	var/kind = CHARACTER_SAVE_KIND_MAIN
	var/real_name
	var/nickname
	var/age
	var/gender
	var/pronouns
	var/selected_title
	var/origin_type
	var/family_id
	var/family_profile_name
	// Species / appearance (played result)
	var/species_type
	var/list/dna_features
	var/list/body_markings
	var/blood_type
	var/list/appearance = list()
	var/list/descriptor_entries
	var/list/custom_descriptors
	// Background / virtues / vices / quirks (types only — never re-granted)
	var/statpack_type
	var/virtue_type
	var/virtuetwo_type
	var/virtue_background_type
	var/charflaw_type
	var/list/vice_types = list()
	var/list/quirk_types = list()
	var/list/background_choices = list()
	// Stats / traits / skills
	var/list/stats = list()
	var/list/traits = list()
	var/list/skills = list()
	var/list/languages = list()
	var/list/sleep_xp = list()
	// Job / faith
	var/job_title
	// Advclass is a NAME string on the mob (H.advjob) in Bad Drakian —
	// verified: there is no mind.picked_advclass here.
	var/advclass_name
	var/patron_type
	var/polytheist_patron_type
	var/list/devotion = list()
	// Inventory / stash / money
	var/list/inventory = list()
	var/list/stash = list()
	var/list/loadout = list()
	var/meister_balance = 0
	var/noble_income = 0
	// Health / body
	var/was_dead = FALSE
	var/list/bodyparts = list()
	var/list/organs = list()
	var/nutrition = 0
	var/hydration = 0
	var/blood_volume = 0
	var/list/stressors = list()
	var/list/status_effects = list()
	var/list/erp_toggles = list()
	// Magic
	var/list/spells = list()
	var/spell_points = 0
	var/used_spell_points = 0
	// Relationships / location / anchor
	var/list/known_people = list()
	var/list/personal_objectives = list()
	var/list/curses = list()
	var/loc_x = 0
	var/loc_y = 0
	var/loc_z = 0
	var/loc_area_type
	var/left_via_far_travel = FALSE
	var/list/bounties = list()
	// Gnoll / familiar identity (used when kind is gnoll/familiar)
	var/gnoll_name
	var/gnoll_pronouns
	var/gnoll_pelt_type
	var/list/gnoll_prefs = list()
	var/familiar_name
	var/familiar_species_type
	var/familiar_pronouns
	var/familiar_flavortext

// Folder name for a character: lowercase, no spaces or punctuation.
// ckey() is BYOND's own sanitizer, so two names that differ only in
// punctuation share a folder; that is accepted for Prototype 1.
/datum/character_save/proc/sanitize_name(name)
	if(!name)
		return "unknown"
	return ckey(name)

/datum/character_save/proc/save_dir(ckey, char_name)
	return "data/player_saves/[copytext(ckey, 1, 2)]/[ckey]/[sanitize_name(char_name)]"

/datum/character_save/proc/save_path(ckey, char_name, kind)
	return "[save_dir(ckey, char_name)]/[kind].sav"

/datum/character_save/proc/backup_path(ckey, char_name, kind)
	return "[save_dir(ckey, char_name)]/[kind].backup"

/datum/character_save/proc/save_error_path(ckey, char_name)
	return "[save_dir(ckey, char_name)]/save_errors.log"

// Every save kind that exists for this slot's character. Only kinds with
// a file on disk are returned, so the join prompt never offers a kind the
// player has never played.
/datum/character_save/proc/list_kinds_for_slot(ckey, char_name)
	var/list/found = list()
	for(var/kind in list(CHARACTER_SAVE_KIND_MAIN, CHARACTER_SAVE_KIND_FAMILIAR, CHARACTER_SAVE_KIND_GNOLL))
		if(fexists(save_path(ckey, char_name, kind)))
			found += kind
	return found

// Deep-copy a value keeping only savefile-safe scalars: text, numbers,
// typepaths and lists of those. Live references (mobs, datums that are not
// typepaths) are dropped, never written.
/datum/character_save/proc/sanitize_value(value)
	if(islist(value))
		var/list/out = list()
		for(var/k in value)
			var/safe_k = sanitize_value(k)
			var/safe_v = sanitize_value(value[k])
			if(isnull(safe_k) && !isnull(k))
				continue
			out[safe_k] = safe_v
		return out
	if(istext(value) || isnum(value) || ispath(value))
		return value
	return null

// Checksum over the identifying scalars. It is a tamper tripwire, not
// cryptography: a save whose fields were hand-edited after writing fails
// the check and is refused, with a log line, instead of half-loading.
/datum/character_save/proc/compute_checksum()
	var/list/bits = list(
		"[CHARACTER_SAVE_VERSION_MAX]",
		"[ckey]",
		"[slot]",
		"[kind]",
		"[real_name]",
		"[job_title]",
		"[advclass_name]",
		"[length(inventory)]",
		"[stats["STASTR"]]|[stats["STAPER"]]|[stats["STAINT"]]|[stats["STACON"]]|[stats["STAWIL"]]|[stats["STASPD"]]|[stats["STALUC"]]",
		"[meister_balance]",
		"[length(skills)]",
	)
	return md5(jointext(bits, "|"))

// Write the datum to disk: temp file, then replace. The previous generation
// is kept as [kind].backup first. "complete" is written last, so a save
// interrupted mid-write (crash, reboot) is recognised as incomplete and
// refused on load instead of half-loading.
/datum/character_save/proc/write_to_disk()
	if(!ckey || !real_name)
		log_admin("Character persistence: refusing to save with no ckey or name.")
		return FALSE
	var/dir = save_dir(ckey, real_name)
	var/path = save_path(ckey, real_name, kind)
	var/temp_path = "[path].tmp"
	var/savefile/S = new /savefile(temp_path)
	if(!S)
		log_save_error("could not open temp savefile at [temp_path]")
		return FALSE
	S["version"] << CHARACTER_SAVE_VERSION_MAX
	S["ckey"] << ckey
	S["slot"] << slot
	S["kind"] << kind
	S["real_name"] << real_name
	S["nickname"] << nickname
	S["age"] << age
	S["gender"] << gender
	S["pronouns"] << pronouns
	S["selected_title"] << selected_title
	S["origin_type"] << origin_type
	S["family_id"] << family_id
	S["family_profile_name"] << family_profile_name
	S["species_type"] << species_type
	S["dna_features"] << dna_features
	S["body_markings"] << body_markings
	S["blood_type"] << blood_type
	S["appearance"] << appearance
	S["descriptor_entries"] << descriptor_entries
	S["custom_descriptors"] << custom_descriptors
	S["statpack_type"] << statpack_type
	S["virtue_type"] << virtue_type
	S["virtuetwo_type"] << virtuetwo_type
	S["virtue_background_type"] << virtue_background_type
	S["charflaw_type"] << charflaw_type
	S["vice_types"] << vice_types
	S["quirk_types"] << quirk_types
	S["background_choices"] << background_choices
	S["stats"] << stats
	S["traits"] << traits
	S["skills"] << skills
	S["languages"] << languages
	S["sleep_xp"] << sleep_xp
	S["job_title"] << job_title
	S["advclass_name"] << advclass_name
	S["patron_type"] << patron_type
	S["polytheist_patron_type"] << polytheist_patron_type
	S["devotion"] << devotion
	S["inventory"] << inventory
	S["stash"] << stash
	S["loadout"] << loadout
	S["meister_balance"] << meister_balance
	S["noble_income"] << noble_income
	S["was_dead"] << was_dead
	S["bodyparts"] << bodyparts
	S["organs"] << organs
	S["nutrition"] << nutrition
	S["hydration"] << hydration
	S["blood_volume"] << blood_volume
	S["stressors"] << stressors
	S["status_effects"] << status_effects
	S["erp_toggles"] << erp_toggles
	S["spells"] << spells
	S["spell_points"] << spell_points
	S["used_spell_points"] << used_spell_points
	S["known_people"] << known_people
	S["personal_objectives"] << personal_objectives
	S["curses"] << curses
	S["loc_x"] << loc_x
	S["loc_y"] << loc_y
	S["loc_z"] << loc_z
	S["loc_area_type"] << loc_area_type
	S["left_via_far_travel"] << left_via_far_travel
	S["bounties"] << bounties
	S["gnoll_name"] << gnoll_name
	S["gnoll_pronouns"] << gnoll_pronouns
	S["gnoll_pelt_type"] << gnoll_pelt_type
	S["gnoll_prefs"] << gnoll_prefs
	S["familiar_name"] << familiar_name
	S["familiar_species_type"] << familiar_species_type
	S["familiar_pronouns"] << familiar_pronouns
	S["familiar_flavortext"] << familiar_flavortext
	S["checksum"] << compute_checksum()
	S["complete"] << TRUE
	// Atomic replace: keep the previous generation as backup, then swap.
	if(fexists(path))
		fcopy(path, backup_path(ckey, real_name, kind))
	if(!fcopy(temp_path, path))
		log_save_error("atomic replace failed for [path]")
		fdel(temp_path)
		return FALSE
	fdel(temp_path)
	return TRUE

// Read a save from disk. Returns TRUE on a trusted, complete save, FALSE
// otherwise (missing file, old version, bad checksum, incomplete write).
// A refused save is logged, never half-loaded.
/datum/character_save/proc/read_from_disk(ckey, char_name, kind)
	var/path = save_path(ckey, char_name, kind)
	if(!fexists(path))
		return FALSE
	var/savefile/S = new /savefile(path)
	if(!S)
		return FALSE
	var/complete = FALSE
	S["complete"] >> complete
	if(!complete)
		log_admin("Character persistence: save at [path] is incomplete (interrupted write); refusing to load.")
		return FALSE
	var/version = 0
	S["version"] >> version
	if(version < CHARACTER_SAVE_VERSION_MIN || version > CHARACTER_SAVE_VERSION_MAX)
		log_admin("Character persistence: save at [path] has unsupported version [version]; refusing to load.")
		return FALSE
	S["ckey"] >> src.ckey
	S["slot"] >> slot
	S["kind"] >> src.kind
	S["real_name"] >> real_name
	S["nickname"] >> nickname
	S["age"] >> age
	S["gender"] >> gender
	S["pronouns"] >> pronouns
	S["selected_title"] >> selected_title
	S["origin_type"] >> origin_type
	S["family_id"] >> family_id
	S["family_profile_name"] >> family_profile_name
	S["species_type"] >> species_type
	S["dna_features"] >> dna_features
	S["body_markings"] >> body_markings
	S["blood_type"] >> blood_type
	S["appearance"] >> appearance
	S["descriptor_entries"] >> descriptor_entries
	S["custom_descriptors"] >> custom_descriptors
	S["statpack_type"] >> statpack_type
	S["virtue_type"] >> virtue_type
	S["virtuetwo_type"] >> virtuetwo_type
	S["virtue_background_type"] >> virtue_background_type
	S["charflaw_type"] >> charflaw_type
	S["vice_types"] >> vice_types
	S["quirk_types"] >> quirk_types
	S["background_choices"] >> background_choices
	S["stats"] >> stats
	S["traits"] >> traits
	S["skills"] >> skills
	S["languages"] >> languages
	S["sleep_xp"] >> sleep_xp
	S["job_title"] >> job_title
	S["advclass_name"] >> advclass_name
	S["patron_type"] >> patron_type
	S["polytheist_patron_type"] >> polytheist_patron_type
	S["devotion"] >> devotion
	S["inventory"] >> inventory
	S["stash"] >> stash
	S["loadout"] >> loadout
	S["meister_balance"] >> meister_balance
	S["noble_income"] >> noble_income
	S["was_dead"] >> was_dead
	S["bodyparts"] >> bodyparts
	S["organs"] >> organs
	S["nutrition"] >> nutrition
	S["hydration"] >> hydration
	S["blood_volume"] >> blood_volume
	S["stressors"] >> stressors
	S["status_effects"] >> status_effects
	S["erp_toggles"] >> erp_toggles
	S["spells"] >> spells
	S["spell_points"] >> spell_points
	S["used_spell_points"] >> used_spell_points
	S["known_people"] >> known_people
	S["personal_objectives"] >> personal_objectives
	S["curses"] >> curses
	S["loc_x"] >> loc_x
	S["loc_y"] >> loc_y
	S["loc_z"] >> loc_z
	S["loc_area_type"] >> loc_area_type
	S["left_via_far_travel"] >> left_via_far_travel
	S["bounties"] >> bounties
	S["gnoll_name"] >> gnoll_name
	S["gnoll_pronouns"] >> gnoll_pronouns
	S["gnoll_pelt_type"] >> gnoll_pelt_type
	S["gnoll_prefs"] >> gnoll_prefs
	S["familiar_name"] >> familiar_name
	S["familiar_species_type"] >> familiar_species_type
	S["familiar_pronouns"] >> familiar_pronouns
	S["familiar_flavortext"] >> familiar_flavortext
	var/saved_checksum
	S["checksum"] >> saved_checksum
	if(saved_checksum != compute_checksum())
		log_admin("Character persistence: save at [path] failed its checksum; refusing to load.")
		return FALSE
	// Normalise anything an older or hand-touched save left as null.
	if(!islist(stats))
		stats = list()
	if(!islist(skills))
		skills = list()
	if(!islist(inventory))
		inventory = list()
	if(!islist(traits))
		traits = list()
	if(!islist(spells))
		spells = list()
	if(!islist(stash))
		stash = list()
	if(!islist(bounties))
		bounties = list()
	return TRUE

// A soft save failure is logged in the character's own save folder as well
// as the admin log, so a failed save is findable without the admin log.
/datum/character_save/proc/log_save_error(reason)
	var/line = "[time2text(world.realtime, "YYYY-MM-DD hh:mm:ss")] - [reason]"
	log_admin("Character persistence save error for [ckey]/[real_name]: [reason]")
	if(ckey && real_name)
		var/path = save_error_path(ckey, real_name)
		var/savefile/E = new /savefile(path)
		if(E)
			var/existing = ""
			E["log"] >> existing
			E["log"] << "[existing][line]\n"

// Which save kind is this mob playing as right now? Gnolls are the Gnoll
// job (or gnoll species); familiars are simple-animal familiar mobs;
// everything else is the main character.
/datum/character_save/proc/kind_for_mob(mob/living/M)
	if(!M)
		return CHARACTER_SAVE_KIND_MAIN
	if(istype(M, /mob/living/simple_animal/pet/familiar))
		return CHARACTER_SAVE_KIND_FAMILIAR
	if(ishuman(M))
		var/mob/living/carbon/human/H = M
		if(H.mind?.assigned_role == "Gnoll")
			return CHARACTER_SAVE_KIND_GNOLL
		if(istype(H.dna?.species, /datum/species/gnoll))
			return CHARACTER_SAVE_KIND_GNOLL
	return CHARACTER_SAVE_KIND_MAIN
