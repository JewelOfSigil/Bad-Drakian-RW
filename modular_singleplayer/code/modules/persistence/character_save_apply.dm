// Capture (mob -> datum) and apply (datum -> freshly built human).
// The load path is parallel to copy_to(): the human is built fresh from
// preferences first (species, DNA, patron, vices), then this overwrites it
// with the played state. roll_stats() and the job equip step are NEVER
// re-run here — the saved finals and the saved gear are the state.

// Appearance vars read straight off the human. vars[] is used so the
// code compiles even for vars that exist only on some mobs — but a vars[]
// READ of a var the mob does not have throws "undefined variable" at
// runtime (proven by the voice_pack crash: voice_pack is prefs-only, not
// a human var). Every vars[] read below is therefore guarded with
// `varname in X.vars` first. Prefs-only vars (voice_pack, etc.) are
// simply not in the save — the slot already carries them.
#define CHARACTER_SAVE_APPEARANCE_VARS list( \
	"hairstyle", "hair_color", "facial_hairstyle", "facial_hair_color", \
	"skin_tone", "mutant_skin", "eye_color", "detail", "detail_color", \
	"voice_color", "voice_pitch", "voice_type", "voice_pack", \
	"bark_id", "bark_speed", "bark_pitch", "bark_variance", \
	"char_accent", "char_mannerism", \
	"taur_type", "taur_color", "taur_markings", "taur_tertiary", \
	"flavortext", "flavortext_display", "ooc_notes", "roleplay_ad", "rumour", \
	"noble_gossip", "nsfwflavortext", "nsfw_ooc_extra_img", \
	"nsfw_ooc_extra_img_link", "headshot_link", "headshot_zoom", \
	"headshot_x", "headshot_y", "headshot_framed", "headshot_frame_chat", \
	"image_backdrop", "card_backgrounds", "art_view_settings", \
	"img_gallery", "nsfw_img_gallery", "ooc_extra", "ooc_extra_img", \
	"ooc_extra_img_link", "song_artist", "song_title", "erpprefs")

// ERP toggle prefs saved as the played prefs (slot fields, never re-prompted).
#define CHARACTER_SAVE_ERP_VARS list( \
	"sexable", "erp_visuals", "chastenable", "chastity_hardmode", \
	"quiet_chastity", "extreme_erp", "accept_oviposition", "edging", \
	"free_use_default", "sensitive_brands", "facial_brands", "pubes", "pits", \
	"descriptor_color", "cursed_collarable", "milkable", "stat_drainable", \
	"stat_drain_max_loss", "gnoll_drain_type", "manticore_tail_messages", \
	"hypnosis_content", "cumflation_content", "virgin_attraction", \
	"automatic_egg_laying_default", "milk_production_size", "redolent_type", \
	"redolent_scent", "hypnotic_gaze_text", "hypnotic_gaze_style", \
	"hypnotic_presence_text", "hypnotic_presence_style", "preview_erect_state")

// Capture everything about a living mob into this datum. Returns FALSE if
// the mob has no mind or no ckey to key the save under.
/datum/character_save/proc/capture_from(mob/living/M, left_far_travel = FALSE)
	if(!M || !M.mind || !M.ckey)
		return FALSE
	ckey = M.ckey
	kind = kind_for_mob(M)
	slot = M.client?.prefs?.default_slot || 1
	real_name = M.real_name
	left_via_far_travel = left_far_travel
	was_dead = (M.stat == DEAD)
	var/turf/T = get_turf(M)
	if(T)
		loc_x = T.x
		loc_y = T.y
		loc_z = T.z
		// get_area() is a macro expanding to a parenthesised ternary, and
		// DM rejects ?. directly after that closing paren, so store the
		// area first and read its type off the var.
		var/area/A = get_area(T)
		loc_area_type = A ? A.type : null
	if(ishuman(M))
		capture_human(M)
	else if(istype(M, /mob/living/simple_animal/pet/familiar))
		capture_familiar(M)
	return TRUE

/datum/character_save/proc/capture_human(mob/living/carbon/human/H)
	var/datum/preferences/P = H.client?.prefs
	nickname = H.vars["nickname"]
	age = H.age
	gender = H.gender
	pronouns = H.pronouns
	selected_title = P?.selected_title
	origin_type = P?.origin?.type
	family_id = H.vars["family_id"]
	family_profile_name = H.vars["family_profile_name"]
	species_type = H.dna?.species?.type
	if(H.dna)
		dna_features = H.dna.features?.Copy()
		body_markings = H.dna.body_markings?.Copy()
		blood_type = H.dna.blood_type
	appearance = list()
	for(var/varname in CHARACTER_SAVE_APPEARANCE_VARS)
		// Prefs-only vars (voice_pack, etc.) are not on the mob — reading
		// them via vars[] would throw "undefined variable". Skip them;
		// the slot carries prefs-only values already.
		if(!(varname in H.vars))
			continue
		var/value = H.vars[varname]
		if(!isnull(value))
			// value is untyped (from vars[]), so the compiler cannot
			// resolve .Copy() on it — copy through a typed list temp.
			if(islist(value))
				var/list/value_list = value
				appearance[varname] = value_list.Copy()
			else
				appearance[varname] = value
	// Descriptors are datums: /datum/descriptor_entry (descriptor_choice_type
	// + descriptor_type) and /datum/custom_descriptor_entry (prefix_type +
	// content_text). Save them as plain scalars, rebuild the datums on load.
	if(P)
		descriptor_entries = list()
		for(var/datum/descriptor_entry/entry in P.descriptor_entries)
			if(entry)
				descriptor_entries += list(list("choice" = "[entry.descriptor_choice_type]", "descriptor" = "[entry.descriptor_type]"))
		custom_descriptors = list()
		for(var/datum/custom_descriptor_entry/entry in P.custom_descriptors)
			if(entry)
				custom_descriptors += list(list("prefix" = entry.prefix_type, "content" = entry.content_text))
	// Background / virtues / vices / quirks: types only, never re-granted.
	statpack_type = P?.statpack?.type
	virtue_type = P?.virtue?.type
	virtuetwo_type = P?.virtuetwo?.type
	virtue_background_type = P?.virtue_background?.type
	charflaw_type = P?.charflaw?.type
	vice_types = list()
	if(P)
		for(var/i in 1 to 6)
			var/datum/charflaw/vice = P.vars["vice[i]"]
			if(vice)
				vice_types += vice.type
	quirk_types = list()
	for(var/datum/quirk/Q in P?.quirks)
		quirk_types += Q.type
	// Background choices already made (instrument, journeyman skills, ...):
	// whatever the background stored on the mob/prefs is kept, so a loaded
	// character is never prompted again. Stored generically by var name.
	background_choices = list()
	for(var/varname in list("background_instrument", "background_choice", "journeyman_skills", "performer_instrument"))
		if(!(varname in H.vars))
			continue
		var/value = H.vars[varname]
		if(!isnull(value))
			// See the appearance loop above: copy lists through a typed temp.
			if(islist(value))
				var/list/value_list = value
				background_choices[varname] = value_list.Copy()
			else
				background_choices[varname] = value
	if(P)
		for(var/varname in list("background_instrument", "background_choice", "journeyman_skills", "performer_instrument"))
			if(!(varname in P.vars))
				continue
			var/value = P.vars[varname]
			if(!isnull(value))
				if(islist(value))
					var/list/value_list = value
					background_choices[varname] = value_list.Copy()
				else
					background_choices[varname] = value
	// Seven final stats — roll_stats() is never re-run on load.
	stats = list(
		"STASTR" = H.STASTR, "STAPER" = H.STAPER, "STAINT" = H.STAINT,
		"STACON" = H.STACON, "STAWIL" = H.STAWIL, "STASPD" = H.STASPD,
		"STALUC" = H.STALUC,
	)
	// Traits: lasting sources only, trait -> list of sources.
	traits = list()
	if(H.status_traits)
		for(var/trait in H.status_traits)
			var/list/sources = H.status_traits[trait]
			var/list/kept = list()
			for(var/source in sources)
				if(source in CHARACTER_SAVE_LASTING_TRAIT_SOURCES)
					kept += source
			if(length(kept))
				traits += list(list("trait" = trait, "sources" = kept))
	// Skills: type -> level + XP, through the holder's own data. A savefile
	// deserialises a skill datum as a new instance, so the lists are never
	// copied across directly on load — see apply_to().
	skills = list()
	sleep_xp = list()
	if(H.skills)
		for(var/datum/skill/S in H.skills.known_skills)
			skills += list(list(
				"type" = S.type,
				"level" = H.skills.known_skills[S],
				"xp" = H.skills.skill_experience[S] || 0,
			))
	if(H.mind?.sleep_adv)
		var/datum/sleep_adv/SA = H.mind.sleep_adv
		// sleep_exp is keyed by skill TYPEPATH (get_sleep_xp takes a type).
		for(var/skill_type in SA.sleep_exp)
			sleep_xp += list(list("type" = skill_type, "xp" = SA.sleep_exp[skill_type]))
	// Languages learned in play (creation languages come from the slot).
	languages = list()
	var/datum/language_holder/LH = H.get_language_holder()
	if(LH)
		for(var/datum/language/L in LH.languages)
			languages += L.type
	// Job / advclass: saved, never re-equipped. The advclass is the name
	// string on the mob (H.advjob), resolved by name on load.
	job_title = H.mind?.assigned_role
	advclass_name = H.advjob
	// Faith. polytheist_patron lives only on preferences (verified: no
	// such var exists on the mob), so it is saved from the slot.
	patron_type = H.patron?.type
	polytheist_patron_type = P?.polytheist_patron?.type
	if(H.devotion)
		var/datum/devotion/D = H.devotion
		devotion = list(
			"devotion" = D.devotion,
			"max_devotion" = D.max_devotion,
			"progression" = D.progression,
			"max_progression" = D.max_progression,
			"level" = D.level,
			"passive_devotion_gain" = D.passive_devotion_gain,
			"passive_progression_gain" = D.passive_progression_gain,
			"prayer_effectiveness" = D.prayer_effectiveness,
		)
	// Inventory, stash, loadout.
	inventory = SScharacter_persistence.capture_inventory(H)
	stash = SScharacter_persistence.capture_stash(H.mind)
	if(P)
		loadout = list()
		for(var/i in 1 to 12)
			var/datum/loadout_item/L = P.vars[i == 1 ? "loadout" : "loadout[i]"]
			if(L)
				loadout[i == 1 ? "loadout" : "loadout[i]"] = "[L.type]"
	// Meister account + estate income. The fund account is keyed by the
	// live mob, so only the balance (scalar) and the income rate are saved.
	meister_balance = SStreasury.get_balance(H)
	noble_income = SStreasury.noble_incomes[H] || 0
	// Health / body.
	bodyparts = list()
	for(var/obj/item/bodypart/BP in H.bodyparts)
		var/list/wound_entries = list()
		for(var/datum/wound/W in BP.wounds)
			wound_entries += list(list("type" = W.type, "whp" = W.whp, "sewn_whp" = W.sewn_whp))
		bodyparts += list(list(
			"type" = BP.type,
			"brute_dam" = BP.brute_dam,
			"burn_dam" = BP.burn_dam,
			"stamina_dam" = BP.stamina_dam,
			"disabled" = BP.disabled,
			"rotted" = BP.rotted,
			"skeletonized" = BP.skeletonized,
			"wounds" = wound_entries,
		))
	organs = list()
	for(var/slot_id in H.internal_organs_slot)
		var/obj/item/organ/O = H.internal_organs_slot[slot_id]
		if(O)
			organs += list(list("slot" = slot_id, "type" = O.type, "damage" = O.damage))
	nutrition = H.nutrition
	hydration = H.hydration
	blood_volume = H.get_blood_volume()
	stressors = list()
	for(var/event_type in H.stressors)
		stressors += "[event_type]"
	status_effects = list()
	for(var/datum/status_effect/E in H.status_effects)
		if(E.type in CHARACTER_SAVE_STATUS_EFFECTS)
			status_effects += E.type
	erp_toggles = list()
	for(var/varname in CHARACTER_SAVE_ERP_VARS)
		// Most ERP toggles are prefs-only, not mob vars — same guard as
		// the appearance loop. The slot carries prefs-only values.
		if(!(varname in H.vars))
			continue
		var/value = H.vars[varname]
		if(!isnull(value))
			erp_toggles[varname] = value
	// Magic. Bad Drakian spells are proc_holder spells on the mind only —
	// there is no /datum/action/cooldown/spell here (verified). A spell
	// learned through LearnSpell carries refundable = TRUE, which is how
	// point-spent spells are told apart from granted ones.
	spells = list()
	if(H.mind)
		for(var/obj/effect/proc_holder/spell/S in H.mind.spell_list)
			if(istype(S, /obj/effect/proc_holder/spell/self/learnspell))
				continue
			spells += list(list("type" = S.type, "refundable" = S.refundable))
		spell_points = H.mind.spell_points
		used_spell_points = H.mind.used_spell_points
	// Relationships by reference (names/tags), re-resolved on load.
	known_people = sanitize_value(H.mind.known_people)
	personal_objectives = list()
	for(var/datum/objective/O in H.mind.personal_objectives)
		personal_objectives += O.explanation_text
	curses = list()
	for(var/curse in H.mind.curses)
		curses += "[curse]"
	// Bounties on this character only (saved characters only, locked).
	bounties = SScharacter_persistence.capture_bounties_for(real_name)
	// Gnoll identity, when this is the gnoll save.
	if(kind == CHARACTER_SAVE_KIND_GNOLL && P?.gnoll_prefs)
		var/datum/gnoll_prefs/GP = P.gnoll_prefs
		gnoll_name = GP.gnoll_name
		gnoll_pronouns = GP.gnoll_pronouns
		gnoll_pelt_type = GP.pelt_type
		gnoll_prefs = list(
			"genitals" = GP.genitals?.Copy(),
			"descriptor_height" = "[GP.descriptor_height]",
			"descriptor_body" = "[GP.descriptor_body]",
			"descriptor_fur" = "[GP.descriptor_fur]",
			"descriptor_voice" = "[GP.descriptor_voice]",
			"descriptor_muzzle" = "[GP.descriptor_muzzle]",
			"descriptor_expression" = "[GP.descriptor_expression]",
			"voice_color" = GP.gnoll_voice_color,
			"statpack" = "[GP.gnoll_statpack?.type]",
			"flavortext" = GP.flavortext,
			"erpprefs" = GP.erpprefs,
		)

/datum/character_save/proc/capture_familiar(mob/living/simple_animal/pet/familiar/F)
	familiar_name = F.real_name
	familiar_species_type = F.type
	familiar_pronouns = F.pronouns
	familiar_flavortext = ("flavortext" in F.vars) ? F.vars["flavortext"] : null
	species_type = F.type
	job_title = "Familiar"
	// A familiar's summoner-side prefs (name, species, pronouns) are the
	// identity; the rest of the record is intentionally minimal — a
	// familiar has no job equip, no statpack and no stash of its own.
	if(F.client?.prefs?.familiar_prefs)
		var/datum/familiar_prefs/FP = F.client.prefs.familiar_prefs
		familiar_name = FP.familiar_name || familiar_name
		familiar_species_type = FP.familiar_specie || familiar_species_type
		familiar_pronouns = FP.familiar_pronouns || familiar_pronouns
		familiar_flavortext = FP.familiar_flavortext || familiar_flavortext

// Apply the save to a freshly built human. The human has already been
// through copy_to() and roll_stats(); this overwrites the played state
// and never re-runs creation grants. Returns FALSE if the save cannot be
// applied (missing species type, etc.) — the caller then falls back to
// the fresh character.
/datum/character_save/proc/apply_to(mob/living/carbon/human/H)
	if(!H || !species_type || !ispath(species_type))
		return FALSE
	// Identity. The slot's flavour text wins over the save for text fields
	// (see appearance below); everything else comes from the save.
	if(GLOB.chosen_names)
		GLOB.chosen_names -= H.real_name
	H.real_name = real_name
	H.name = real_name
	H.dna.real_name = real_name
	GLOB.chosen_names += real_name
	H.nickname = nickname
	H.age = age
	H.gender = gender
	H.pronouns = pronouns
	if(H.mind)
		H.mind.assigned_role = job_title
		H.job = job_title
	// Species: only re-set if the saved species differs from the fresh one.
	if(H.dna?.species?.type != species_type)
		H.set_species(species_type, icon_update = FALSE, pref_load = H.client?.prefs)
	if(H.dna)
		if(islist(dna_features))
			H.dna.features = dna_features.Copy()
		if(islist(body_markings))
			H.dna.body_markings = body_markings.Copy()
		if(blood_type)
			H.dna.blood_type = blood_type
		H.dna.update_dna_identity()
	// Appearance from the save, except the slot-wins text fields, which
	// the fresh copy_to() already applied from the current slot.
	var/list/slot_text_fields = list("flavortext", "flavortext_display", "ooc_notes", "roleplay_ad", "rumour", "noble_gossip", "nsfwflavortext", "nsfw_ooc_extra_img", "nsfw_ooc_extra_img_link")
	for(var/varname in appearance)
		if(varname in slot_text_fields)
			continue
		if(varname in H.vars)
			H.vars[varname] = appearance[varname]
	// Descriptors from the save: rebuild the entry datums, then apply.
	if(islist(descriptor_entries) && length(descriptor_entries))
		var/datum/preferences/P = H.client?.prefs
		if(P)
			P.descriptor_entries = list()
			for(var/list/e in descriptor_entries)
				var/choice_type = text2path(e["choice"])
				var/desc_type = text2path(e["descriptor"])
				if(choice_type && desc_type)
					var/datum/descriptor_entry/entry = new /datum/descriptor_entry()
					entry.set_values(choice_type, desc_type)
					P.descriptor_entries += entry
			if(islist(custom_descriptors))
				P.custom_descriptors = list()
				for(var/list/e in custom_descriptors)
					var/datum/custom_descriptor_entry/custom_entry = new /datum/custom_descriptor_entry()
					custom_entry.prefix_type = e["prefix"]
					custom_entry.content_text = e["content"]
					P.custom_descriptors += custom_entry
			P.apply_descriptors(H)
	// Background choices already made — set them so nothing re-prompts.
	for(var/varname in background_choices)
		if(varname in H.vars)
			H.vars[varname] = background_choices[varname]
	// Final stats: write the saved finals back, roll nothing anew.
	H.STASTR = stats["STASTR"] || 10
	H.STAPER = stats["STAPER"] || 10
	H.STAINT = stats["STAINT"] || 10
	H.STACON = stats["STACON"] || 10
	H.STAWIL = stats["STAWIL"] || 10
	H.STASPD = stats["STASPD"] || 10
	H.STALUC = stats["STALUC"] || 10
	// Traits, authoritatively: drop lasting-sourced traits the fresh human
	// has that the save does not list, then re-add every saved trait with
	// its saved sources.
	var/list/saved_trait_names = list()
	for(var/list/entry in traits)
		saved_trait_names += entry["trait"]
	if(H.status_traits)
		for(var/trait in H.status_traits.Copy())
			if(trait in saved_trait_names)
				continue
			var/list/sources = H.status_traits[trait]
			var/all_lasting = TRUE
			for(var/source in sources)
				if(!(source in CHARACTER_SAVE_LASTING_TRAIT_SOURCES))
					all_lasting = FALSE
					break
			if(all_lasting)
				REMOVE_TRAIT(H, trait, sources)
	for(var/list/entry in traits)
		var/trait = entry["trait"]
		var/list/sources = entry["sources"]
		for(var/source in sources)
			ADD_TRAIT(H, trait, source)
	// Skills through the holder's own setters (the saved lists are keyed
	// by deserialised copies, never the singletons — copying the lists
	// across would leave get_skill_level finding nothing).
	H.ensure_skills()
	for(var/list/entry in skills)
		var/skill_type = entry["type"]
		var/level = entry["level"]
		var/xp = entry["xp"]
		if(!ispath(skill_type))
			continue
		if(level > H.get_skill_level(skill_type))
			H.adjust_skillrank_up_to(skill_type, level, silent = TRUE)
		else if(level < H.get_skill_level(skill_type))
			H.adjust_skillrank_down_to(skill_type, level, silent = TRUE)
		if(xp && H.skills)
			// Experience is written back under the SINGLETON key, not
			// the typepath: skill_experience is keyed by skill datums,
			// and a savefile deserialises a datum as a new instance.
			var/datum/skill/singleton = SSskills.all_skills[skill_type]
			if(singleton)
				H.skills.skill_experience[singleton] = xp
	for(var/list/entry in sleep_xp)
		if(H.mind?.sleep_adv)
			var/datum/sleep_adv/SA = H.mind.sleep_adv
			SA.sleep_exp[entry["type"]] = entry["xp"]
	// Languages learned in play.
	var/datum/language_holder/LH = H.get_language_holder()
	if(LH)
		for(var/lang_type in languages)
			if(ispath(lang_type))
				LH.grant_language(lang_type)
	// Job / advclass: the class name is restored, the equip step never runs.
	if(H.mind)
		H.advjob = advclass_name
	// Faith. set_patron fires on_gain once; the polytheist patron is
	// preferences-only (verified: no such var on the mob), so it is kept
	// on the slot and never applied to the mob.
	if(patron_type && ispath(patron_type))
		H.set_patron(patron_type)
	if(devotion && length(devotion))
		if(!H.devotion && H.patron)
			new /datum/devotion(H, H.patron)
		if(H.devotion)
			var/datum/devotion/D = H.devotion
			D.devotion = devotion["devotion"] || 0
			D.max_devotion = devotion["max_devotion"] || D.max_devotion
			D.progression = devotion["progression"] || 0
			D.max_progression = devotion["max_progression"] || D.max_progression
			D.level = devotion["level"] || D.level
			D.passive_devotion_gain = devotion["passive_devotion_gain"]
			D.passive_progression_gain = devotion["passive_progression_gain"]
			D.prayer_effectiveness = devotion["prayer_effectiveness"] || D.prayer_effectiveness
	// Vices / quirks: rebuild the mob's vice list from the saved types.
	// Quirk points are a creation-time calculation and are not re-charged.
	H.vices = list()
	for(var/vice_type in vice_types)
		if(ispath(vice_type))
			H.vices += new vice_type()
	if(charflaw_type && ispath(charflaw_type))
		H.charflaw = new charflaw_type()
		if(!length(H.vices))
			H.vices += H.charflaw
	// Stash as it stands: the saved list replaces what copy_to put there,
	// so an item already withdrawn before the save does not come back.
	SScharacter_persistence.restore_stash(H.mind, stash, H.client?.prefs)
	// Inventory (recursive), then money, health, spells, relationships.
	SScharacter_persistence.restore_inventory(H, inventory)
	restore_health(H)
	restore_spells(H)
	if(H.mind)
		if(islist(known_people))
			H.mind.known_people = known_people.Copy()
		for(var/text in personal_objectives)
			var/datum/objective/O = new /datum/objective()
			O.explanation_text = text
			H.mind.personal_objectives += O
		for(var/curse in curses)
			if(!(curse in H.mind.curses))
				H.mind.curses += curse
	// Meister account + estate income: re-link the fund account with the
	// saved balance, re-register the income rate. The starter bonus is
	// NEVER granted here — grant_estate_income is not called with
	// is_starter, and the balance is set directly, not minted.
	if(!SStreasury.has_account(H))
		SStreasury.create_bank_account(H, 0)
	var/datum/fund/account = SStreasury.get_account(H)
	if(account)
		account.balance = meister_balance
	if(noble_income > 0)
		SStreasury.noble_incomes[H] = noble_income
	// Bounties on this character, re-created if they are not already listed.
	SScharacter_persistence.restore_bounties(bounties)
	// ERP toggles as the played prefs.
	for(var/varname in erp_toggles)
		if(varname in H.vars)
			H.vars[varname] = erp_toggles[varname]
	H.persistence_save_loaded = TRUE
	return TRUE

// Health restore. A character who was dead when saved comes back alive at
// FULL health (locked: this is not a world-persistent project) — saved
// damage and wounds are discarded. A living character loads with the saved
// damage, wounds and organs.
/datum/character_save/proc/restore_health(mob/living/carbon/human/H)
	if(was_dead)
		H.fully_heal(admin_revive = TRUE)
		H.revive(full_heal = TRUE, admin_revive = TRUE)
		return
	for(var/list/entry in bodyparts)
		var/bp_type = entry["type"]
		var/obj/item/bodypart/BP
		for(var/obj/item/bodypart/candidate in H.bodyparts)
			if(candidate.type == bp_type)
				BP = candidate
				break
		if(!BP)
			continue
		BP.brute_dam = entry["brute_dam"] || 0
		BP.burn_dam = entry["burn_dam"] || 0
		BP.stamina_dam = entry["stamina_dam"] || 0
		BP.disabled = entry["disabled"]
		for(var/list/wound_entry in entry["wounds"])
			var/wound_type = wound_entry["type"]
			if(!ispath(wound_type))
				continue
			var/datum/wound/W = BP.add_wound(wound_type)
			if(W)
				W.whp = wound_entry["whp"] || W.whp
				W.sewn_whp = wound_entry["sewn_whp"] || W.sewn_whp
	for(var/list/entry in organs)
		var/slot_id = entry["slot"]
		var/organ_type = entry["type"]
		if(!ispath(organ_type))
			continue
		var/obj/item/organ/existing = H.internal_organs_slot[slot_id]
		if(existing && existing.type == organ_type)
			existing.setOrganDamage(entry["damage"] || 0)
			continue
		if(existing)
			continue
		var/obj/item/organ/O = new organ_type()
		O.Insert(H)
		O.setOrganDamage(entry["damage"] || 0)
	if(nutrition)
		H.set_nutrition(nutrition)
	if(hydration)
		H.set_hydration(hydration)
	if(blood_volume)
		H.set_blood_volume(blood_volume)
	for(var/event_type in stressors)
		var/event_path = text2path(event_type)
		if(event_path)
			H.add_stress(event_path)
	for(var/effect_type in status_effects)
		if(ispath(effect_type))
			H.apply_status_effect(effect_type)

// Spells: re-grant both systems by type through the mind. Bad Drakian has
// only proc_holder spells (verified — no /datum/action/cooldown/spell).
// refundable marks point-spent spells so they still count against the
// budget; spell_points / used_spell_points are restored, then
// check_learnspell() re-adds LearnSpell while points remain. A character
// who spent all their points gets one LearnSpell use on load so prepared
// spells can still be changed once without a spellbook: the subsystem
// grants it by temporarily counting one point as unspent.
/datum/character_save/proc/restore_spells(mob/living/carbon/human/H)
	if(!H.mind)
		return
	H.mind.spell_points = spell_points
	H.mind.used_spell_points = used_spell_points
	var/had_refundable = FALSE
	for(var/list/entry in spells)
		var/spell_type = entry["type"]
		if(!ispath(spell_type))
			continue
		if(H.mind.has_spell(spell_type, specific = TRUE))
			continue
		var/obj/effect/proc_holder/spell/S = new spell_type()
		if(entry["refundable"])
			S.refundable = TRUE
			had_refundable = TRUE
		H.mind.AddSpell(S, H)
	H.mind.check_learnspell()
	if(had_refundable && (H.mind.spell_points - H.mind.used_spell_points) <= 0 && !H.mind.has_spell(/obj/effect/proc_holder/spell/self/learnspell))
		H.mind.persistence_learnspell_grant = TRUE
		H.mind.check_learnspell()

// Placement: Far Travel departures wake where they left, not at their
// anchors. Everyone else wakes at the saved location. There is no
// claimed-bed system in Bad Drakian (verified: no owner/claim var on beds,
// no middle-click claim), so the anchor in Prototype 1 is the saved
// location itself; if that turf is gone, the caller falls back to the
// normal spawn landmark.
/datum/character_save/proc/apply_placement(mob/living/carbon/human/H)
	if(!loc_x || !loc_y || !loc_z)
		return FALSE
	var/turf/T = locate(loc_x, loc_y, loc_z)
	if(!T)
		return FALSE
	H.forceMove(T)
	return TRUE
