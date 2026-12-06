// Inventory capture/restore, mind stash, and bounties.
// All of these live on the subsystem so the datum stays a plain record.

// One item, recursively. Only plain scalars and typepaths are recorded.
// A type that no longer exists on load falls back to nothing (the item is
// skipped and logged) — it never crashes the load.
/datum/controller/subsystem/character_persistence/proc/capture_item(obj/item/I, atom/container)
	if(!I || QDELETED(I))
		return null
	var/list/entry = list(
		"type" = I.type,
		"slot" = null,
		"grid_x" = null,
		"grid_y" = null,
		"grid_w" = I.grid_width,
		"grid_h" = I.grid_height,
		"name" = (I.name != initial(I.name) ? I.name : null),
		"detail_color" = I.detail_color,
		"altdetail_color" = I.altdetail_color,
		// Dye vars exist only on some item types — a vars[] read of a
		// missing var throws "undefined variable" at runtime, so guard
		// each one (same lesson as voice_pack on the human).
		"ducal_primary" = ("ducal_primary" in I.vars) ? I.vars["ducal_primary"] : null,
		"ducal_detail" = ("ducal_detail" in I.vars) ? I.vars["ducal_detail"] : null,
		"ducal_altdetail" = ("ducal_altdetail" in I.vars) ? I.vars["ducal_altdetail"] : null,
		"barony_primary" = ("barony_primary" in I.vars) ? I.vars["barony_primary"] : null,
		"barony_detail" = ("barony_detail" in I.vars) ? I.vars["barony_detail"] : null,
		"barony_altdetail" = ("barony_altdetail" in I.vars) ? I.vars["barony_altdetail"] : null,
		"primary_color" = null,
		"overarmor" = ("overarmor" in I.vars) ? I.vars["overarmor"] : null,
		"alternate_worn_layer" = I.alternate_worn_layer,
		"quantity" = ("quantity" in I.vars) ? I.vars["quantity"] : null,
		"enchantments" = list(),
		"blessing" = null,
		"blessing_silver" = null,
		"contents" = list(),
	)
	// Primary dye colour is the atom-colour entry at FIXED_COLOUR_PRIORITY
	// (there is no primary_color var — verified in the dyer code).
	if(I.atom_colours && length(I.atom_colours) >= FIXED_COLOUR_PRIORITY)
		entry["primary_color"] = I.atom_colours[FIXED_COLOUR_PRIORITY]
	// Enchantments live in the magic_item component; the blessing in the
	// silverbless component (Psydonian / Tennite only — verified: there is
	// no Malum blessing in this component, so none is saved).
	var/datum/component/magic_item/MI = I.GetComponent(/datum/component/magic_item)
	if(MI)
		for(var/datum/magic_item/effect in MI.magical_effects)
			entry["enchantments"] += effect.type
	var/datum/component/silverbless/SB = I.GetComponent(/datum/component/silverbless)
	if(SB && SB.is_blessed)
		entry["blessing"] = SB.is_blessed
		entry["blessing_silver"] = SB.silver_type
	// Grid position is recorded on the container's storage component, not
	// on the item (verified: first_coordinates_item on the component).
	if(container)
		var/datum/component/storage/ST = container.GetComponent(/datum/component/storage)
		if(ST?.grid)
			var/list/origin = ST.first_coordinates_item[I]
			if(origin)
				entry["grid_x"] = origin[1]
				entry["grid_y"] = origin[2]
	for(var/obj/item/K in I.contents)
		var/list/child = capture_item(K, I)
		if(child)
			entry["contents"] += list(child)
	return entry

// Everything the character is wearing, holding, or carrying, recursively.
// Worn items record their numeric SLOT_* (the equip proc takes a slot
// number, not a var name — verified in human/inventory.dm), so they are
// re-equipped into the same slot, not just carried.
/datum/controller/subsystem/character_persistence/proc/capture_inventory(mob/living/carbon/human/H)
	var/list/out = list()
	// Worn-slot var name -> numeric SLOT_* (code/__DEFINES/inventory.dm).
	var/list/slot_numbers = list(
		"wear_armor" = SLOT_ARMOR, "wear_pants" = SLOT_PANTS,
		"wear_shirt" = SLOT_SHIRT, "cloak" = SLOT_CLOAK,
		"belt" = SLOT_BELT, "beltl" = SLOT_BELT_L, "beltr" = SLOT_BELT_R,
		"backr" = SLOT_BACK_R, "backl" = SLOT_BACK_L,
		"wear_mask" = SLOT_WEAR_MASK, "mouth" = SLOT_MOUTH,
		"wear_neck" = SLOT_NECK, "head" = SLOT_HEAD,
		"gloves" = SLOT_GLOVES, "shoes" = SLOT_SHOES,
		"glasses" = SLOT_GLASSES, "ears" = SLOT_HEAD,
		"wear_ring" = SLOT_RING, "wear_wrists" = SLOT_WRISTS,
		"r_store" = SLOT_R_STORE, "l_store" = SLOT_L_STORE,
		"s_store" = SLOT_S_STORE,
	)
	var/list/worn = list()
	for(var/slot_name in slot_numbers)
		// Same vars[] lesson: a slot name with no matching human var
		// (e.g. "ears" — head and ears share SLOT_HEAD here) would throw.
		if(!(slot_name in H.vars))
			continue
		var/obj/item/I = H.vars[slot_name]
		if(I && istype(I))
			worn[I] = slot_numbers[slot_name]
	for(var/obj/item/I in H.get_equipped_items(include_pockets = TRUE))
		if(!worn[I])
			worn[I] = 0
	for(var/obj/item/I in worn)
		var/list/entry = capture_item(I, H)
		if(entry)
			entry["slot"] = worn[I]
			out += list(entry)
	// Held items (not already counted as worn).
	for(var/obj/item/I in H.held_items)
		if(!I || (I in worn))
			continue
		var/list/entry = capture_item(I, H)
		if(entry)
			entry["slot"] = "held"
			out += list(entry)
	// Anything else directly on the mob (should be none, but do not lose it).
	for(var/obj/item/I in H.contents)
		if((I in worn) || (I in H.held_items))
			continue
		var/list/entry = capture_item(I, H)
		if(entry)
			entry["slot"] = "carried"
			out += list(entry)
	return out

// Rebuild one saved item. The item is created fresh, its auto-populated
// contents are cleared first (PopulateContents has no suppression flag —
// verified), then the saved contents are restored into it. Per-item state
// (dye, enchantment, blessing, name, layer, quantity) is set BEFORE the
// item is placed or equipped, so the worn icon is built from the saved
// state. A failed item is logged and skipped, never fatal.
/datum/controller/subsystem/character_persistence/proc/restore_item(list/entry, atom/destination)
	if(!entry || !ispath(entry["type"]))
		return null
	var/item_type = entry["type"]
	var/obj/item/I
	try
		if(istype(destination, /mob/living/carbon/human) && entry["quantity"] && ispath(item_type, /obj/item/roguecoin))
			I = new item_type(destination, entry["quantity"])
		else
			I = new item_type(destination)
	catch(var/exception/E)
		log_admin("Character persistence: could not create [item_type] on load: [E]")
		return null
	if(!I || QDELETED(I))
		return null
	// Clear whatever Initialize()/PopulateContents() put inside, then
	// restore the saved contents. The save is the authority.
	for(var/obj/item/existing in I.contents)
		qdel(existing)
	// Quantity: pile subtypes randomise it in their own Initialize, so the
	// saved amount is set again after creation (verified in coins.dm).
	if(entry["quantity"] && istype(I, /obj/item/roguecoin))
		var/obj/item/roguecoin/C = I
		C.set_quantity(entry["quantity"])
	// Dye: primary is the FIXED-priority atom colour; detail colours are
	// plain vars. Set before equipping so the worn icon is built dyed.
	if(entry["primary_color"])
		I.add_atom_colour(entry["primary_color"], FIXED_COLOUR_PRIORITY)
	if(entry["detail_color"])
		I.detail_color = entry["detail_color"]
	if(entry["altdetail_color"])
		I.altdetail_color = entry["altdetail_color"]
	for(var/varname in list("ducal_primary", "ducal_detail", "ducal_altdetail", "barony_primary", "barony_detail", "barony_altdetail"))
		if(!isnull(entry[varname]) && (varname in I.vars))
			I.vars[varname] = entry[varname]
	// Worn layer, before equipping.
	if(!isnull(entry["alternate_worn_layer"]))
		I.alternate_worn_layer = entry["alternate_worn_layer"]
	if(!isnull(entry["overarmor"]) && ("overarmor" in I.vars))
		I.vars["overarmor"] = entry["overarmor"]
	// Enchantments through the component, blessing directly on the
	// component already on a freshly created weapon (no sound/message).
	for(var/effect_type in entry["enchantments"])
		if(!ispath(effect_type))
			continue
		var/datum/component/magic_item/MI = I.GetComponent(/datum/component/magic_item)
		if(!MI)
			MI = I.AddComponent(/datum/component/magic_item)
		if(MI)
			MI.add_single_enchantment(new effect_type())
	if(entry["blessing"])
		var/datum/component/silverbless/SB = I.GetComponent(/datum/component/silverbless)
		if(SB)
			SB.apply_bless(entry["blessing"])
	// Name last, so the saved name is final (a blessing prefixes it, an
	// enchantment suffixes it).
	if(entry["name"])
		I.name = entry["name"]
	// Contents, recursively.
	for(var/list/child in entry["contents"])
		restore_item(child, I)
	return I

// Restore the whole saved inventory onto a fresh human. Worn items are
// equipped into their saved slot; grid items go back to their saved cell
// when it is still free, otherwise the first free cell; an item that fits
// nowhere drops on the floor at the character's tile.
/datum/controller/subsystem/character_persistence/proc/restore_inventory(mob/living/carbon/human/H, list/saved)
	if(!H || !islist(saved))
		return
	for(var/list/entry in saved)
		var/obj/item/I = restore_item(entry, H.loc)
		if(!I)
			continue
		var/slot = entry["slot"]
		var/placed = FALSE
		if(isnum(slot) && slot)
			// Equip into the saved numeric SLOT_*.
			if(H.equip_to_slot_if_possible(I, slot))
				placed = TRUE
		if(!placed && (slot == "held" || slot == "carried" || !slot))
			if(H.put_in_hands(I))
				placed = TRUE
		if(!placed)
			// Not equipped and not held: try the character's own storage
			// (backpack/belt) by grid cell, else first free cell, else floor.
			var/obj/item/container = find_storage_for(H, I)
			if(container)
				place_in_storage(H, I, container, entry)
				placed = TRUE
		if(!placed)
			I.forceMove(get_turf(H))

// First storage container on the character that can take this item.
/datum/controller/subsystem/character_persistence/proc/find_storage_for(mob/living/carbon/human/H, obj/item/I)
	for(var/obj/item/container in H.get_equipped_items(include_pockets = TRUE))
		if(container == I)
			continue
		var/datum/component/storage/ST = container.GetComponent(/datum/component/storage)
		if(ST && ST.can_be_inserted(I, TRUE))
			return container
	return null

// Put an item into a storage container, on its saved grid cell if free,
// otherwise the first free cell. The item is forceMoved into the container
// (the saved state was valid when saved) and the grid maps are updated
// through the component's own grid_add_item().
/datum/controller/subsystem/character_persistence/proc/place_in_storage(mob/living/carbon/human/H, obj/item/I, obj/item/container, list/entry)
	I.forceMove(container)
	var/datum/component/storage/ST = container.GetComponent(/datum/component/storage)
	if(!ST)
		return
	if(!ST.grid)
		return
	var/placed = FALSE
	if(!isnull(entry["grid_x"]) && !isnull(entry["grid_y"]))
		var/coords = "[entry["grid_x"]],[entry["grid_y"]]"
		if(ST.validate_grid_coordinates(coords, I.grid_width, I.grid_height, I))
			ST.grid_add_item(I, coords)
			placed = TRUE
	if(!placed)
		var/free = ST.find_grid_slot(I, I.grid_width, I.grid_height)
		if(free)
			ST.grid_add_item(I, free)
		else
			// Fits nowhere: out of the container, onto the floor.
			I.forceMove(get_turf(H))

// Mind stash: assoc key -> typepath, or a /datum/stashed_loadout_item
// (selection + palette + custom name/desc). Saved as plain scalars.
/datum/controller/subsystem/character_persistence/proc/capture_stash(datum/mind/M)
	var/list/out = list()
	if(!M)
		return out
	for(var/key in M.special_items)
		var/value = M.special_items[key]
		if(istype(value, /datum/stashed_loadout_item))
			var/datum/stashed_loadout_item/SLI = value
			out += list(list(
				"key" = key,
				"type" = SLI.selection?.type,
				"loadout" = TRUE,
				"palette" = SLI.palette?.Copy(),
				"custom_name" = SLI.custom_name,
				"custom_desc" = SLI.custom_desc,
			))
		else if(ispath(value))
			out += list(list("key" = key, "type" = value, "loadout" = FALSE))
	return out

/datum/controller/subsystem/character_persistence/proc/restore_stash(datum/mind/M, list/saved, datum/preferences/P)
	if(!M)
		return
	M.special_items = list()
	for(var/list/entry in saved)
		if(!ispath(entry["type"]))
			continue
		if(entry["loadout"])
			// /datum/stashed_loadout_item/New() calls prefs helpers, so
			// it must be built with real prefs — never with nulls. The
			// saved palette/name/desc then overwrite what New() filled in.
			if(!P)
				M.special_items[entry["key"]] = entry["type"]
				continue
			var/loadout_type = entry["type"]
			var/datum/loadout_item/selection = new loadout_type()
			var/datum/stashed_loadout_item/SLI = new /datum/stashed_loadout_item(selection, P, 1)
			// entry["palette"] is untyped, so copy it through a typed list temp.
			if(islist(entry["palette"]))
				var/list/saved_palette = entry["palette"]
				SLI.palette = saved_palette.Copy()
			else
				SLI.palette = entry["palette"]
			SLI.custom_name = entry["custom_name"]
			SLI.custom_desc = entry["custom_desc"]
			M.special_items[entry["key"]] = SLI
		else
			M.special_items[entry["key"]] = entry["type"]

// Bounties on this character only. /datum/bounty fields verified in
// code/modules/roguetown/roguemachine/bounty.dm. The banner is saved too,
// so a restored bounty reads exactly as it did.
/datum/controller/subsystem/character_persistence/proc/capture_bounties_for(real_name)
	var/list/out = list()
	if(!real_name)
		return out
	for(var/datum/bounty/B in GLOB.head_bounties)
		if(B.target != real_name && B.target_hidden != real_name)
			continue
		out += list(list(
			"target" = B.target,
			"target_hidden" = B.target_hidden,
			"target_race" = B.target_race,
			"gender" = B.gender,
			"target_body_type" = B.target_body_type,
			"target_body" = B.target_body,
			"target_body_prefix" = B.target_body_prefix,
			"target_height" = B.target_height,
			"target_voice" = B.target_voice,
			"target_voice_prefix" = B.target_voice_prefix,
			"target_hidden_voice" = B.target_hidden_voice,
			"target_hidden_voice_prefix" = B.target_hidden_voice_prefix,
			"amount" = B.amount,
			"reason" = B.reason,
			"employer" = B.employer,
			"banner" = B.banner,
			"bandit" = B.bandit,
			"description_level" = B.description_level,
			"recognition" = B.recognition,
			"church_issued" = B.church_issued,
		))
	return out

// Re-create saved bounties that are not already listed (same target,
// amount and reason). Called when the character loads.
/datum/controller/subsystem/character_persistence/proc/restore_bounties(list/saved)
	if(!islist(saved))
		return
	for(var/list/entry in saved)
		var/already = FALSE
		for(var/datum/bounty/existing in GLOB.head_bounties)
			if(existing.target == entry["target"] && existing.amount == entry["amount"] && existing.reason == entry["reason"])
				already = TRUE
				break
		if(already)
			continue
		var/datum/bounty/B = new /datum/bounty()
		B.target = entry["target"]
		B.target_hidden = entry["target_hidden"]
		B.target_race = entry["target_race"]
		B.gender = entry["gender"]
		B.target_body_type = entry["target_body_type"]
		B.target_body = entry["target_body"]
		B.target_body_prefix = entry["target_body_prefix"]
		B.target_height = entry["target_height"]
		B.target_voice = entry["target_voice"]
		B.target_voice_prefix = entry["target_voice_prefix"]
		B.target_hidden_voice = entry["target_hidden_voice"]
		B.target_hidden_voice_prefix = entry["target_hidden_voice_prefix"]
		B.amount = entry["amount"]
		B.reason = entry["reason"]
		B.employer = entry["employer"]
		B.banner = entry["banner"]
		B.bandit = entry["bandit"]
		B.description_level = entry["description_level"]
		B.recognition = entry["recognition"]
		B.church_issued = entry["church_issued"]
		GLOB.head_bounties += B
