# modular_singleplayer — character persistence (Prototype 1) + tickling

Character persistence only. No world persistence. Tickling is the first
kink-adventure content, built on top of persistence.

A character's earned state — stats, skills, traits, inventory, spells,
health, Meister balance, bounties on them — is saved when they leave
through Far Travel, when the round ends, or when an admin runs the
**Manual Character Save** verb. On the next round the player is asked
whether to rejoin as the saved character (Main, Familiar, or Gnoll — one
save each per preferences slot, only kinds that exist are offered).

## Files

- `code/modules/persistence/character_save.dm` — the save datum: versioned
  savefile, checksum, atomic write (temp file, then replace), backup of
  the previous generation, completion marker. One file per character per
  kind under `data/player_saves/[letter]/[ckey]/[character]/[kind].sav`.
- `code/modules/persistence/character_save_apply.dm` — capture (mob to
  datum) and apply (datum to a freshly built human). The load path is
  parallel to `copy_to()`: the human is built fresh first, then the saved
  state overwrites it. `roll_stats()` and the job equip step are never
  re-run on load.
- `code/modules/persistence/character_save_items.dm` — recursive inventory
  capture/restore (grid cells, dye, enchantments, blessings, names,
  quantities), mind stash, and bounties.
- `code/modules/persistence/character_persistence.dm` — the
  `SScharacter_persistence` subsystem (named so, because Bad Drakian
  already has an `SSpersistence` for trophies/recent modes/antag
  reputation, which this does not touch), save triggers, load prompts,
  and the latejoin/roundstart spawn paths.
- `code/modules/persistence/persistence_vars_and_verb.dm` — vars added to
  existing types, and the Manual Character Save admin verb.

## Hooks into the rest of the code (all marked in place)

- `modular_azurepeak/code/game/objects/structures/fartravel.dm` —
  dead characters cannot depart; save before cleanup/deletion; bounties
  on the departing character are no longer deleted.
- `code/__HELPERS/roundend.dm` (`declare_completion()`) — save all
  characters after the triumph awards, before `do_game_over()`.
- `code/modules/mob/dead/new_player/new_player.dm` — ready-up prompt and
  latejoin prompt, both before the role list.
- `code/controllers/subsystem/ticker.dm` — apply the roundstart load;
  skip the equip step and the class/post-equipment steps for a loaded
  character.
- `code/datums/mind.dm` (`check_learnspell()`) — honours the one
  LearnSpell use granted per character load.
- `code/modules/admin/admin_verbs.dm` — registers the Manual Character
  Save verb.

## Locked rules implemented here

- Dead characters save at round-end and revive **alive at full health**
  on load; living characters load with their saved damage and wounds.
- Bounties persist, but only for saved characters.
- Meister account balance and estate income rate are saved; the fund
  account is re-linked and the income re-registered on load. The estate
  starter bonus is never granted on load.
- Background choices are saved and never re-prompted.
- Gnoll and familiar are separate character saves tied to the same
  preferences slot.
- A type that no longer exists on load falls back to its default and is
  logged — it never crashes the load.

## Known Prototype 1 limitations (see the report for detail)

- No claimed-bed system exists in Bad Drakian, so the anchor is the saved
  location itself; a Far Travel departure wakes where they left.
- The LearnSpell grant is spent on the grant, not on the change.
- The familiar save is a reduced record (identity + location); a familiar
  rejoins as a standalone familiar mob at its saved location.
- Head and ears share `SLOT_HEAD` in this codebase, so an earring and a
  hat saved together may conflict on restore.

## Tickling

Two routes share one effect (`do_tickle()` in
`code/modules/tickle/tickle.dm`): laughter + arousal + stamina drain +
squirming. No damage, no wounds. Tickling is transient runtime state
only — nothing about it is saved.

- Click route: hold a tickle tool (feather, dye brush, armor brush — see
  `tickle_tool_types()` to extend the list), select the **tickle** intent,
  click a carbon mob. One click starts a repeating loop: each cycle is a
  2-second do_after (chunked into four 0.5-second do_afters so the
  clothwipe sound plays a few times during it) and the tickle lands once
  per completed cycle. The loop stops on interruption, loss of adjacency,
  tool/intent change, lost consent, or the spot becoming covered. The
  tickled spot comes from your zone selector, re-read each cycle.
- Sexcon route: bare hands, **"Tickle them"** in the ERP menu
  (`SEX_CATEGORY_HANDS`), continuous like spanking. Same zone mapping,
  left/right chosen randomly.
- Zones: arms → that side's armpit; belly → belly/bellybutton; chest →
  breasts (if applicable) and nipples; groin → a random genital the victim
  has; head → neck; legs → that side's inner thigh; feet → that side's foot.
- Bare skin only: the spot must be exposed by the target's clothing
  (checked against worn coverage, underwear, socks, chastity device —
  modeled on the armor brush's `brushing_area_exposed()`). Free-use
  bypasses the exposure check, as it does for other sexcon actions.
- Consent: the target must be sexable OR free-use.
- Intent icon: `icon_state = "intickle"` in `icons/mob/rogueintents.dmi`
  (drawn by Derflammenwerfer, added 2026-12-06).

## Hooks into the rest of the code (tickling, all marked in place)

- `code/game/objects/items/rogueitems/natural/feather.dm` — tickle intent
  added; tickle clicks take priority over body writing.
- `code/modules/roguetown/roguejobs/tailor/dyer.dm` (`/obj/item/dye_brush`)
  — tickle intent added; new `pre_attack` for tickle clicks.
- `code/modules/roguetown/roguejobs/blacksmith/items.dm`
  (`/obj/item/armor_brush`) — tickle intent added; tickle clicks take
  priority over brushing.

## Bad End

A content toggle ("Bad End", default OFF) in the Content Toggles menu.
If it is on and the player enters critical condition
(`/mob/living/proc/InCritical()` — first entry only), the Bad End
triggers: the player is taken to a small prison cell, their worn gear
goes into the mapped chest, a single-use key is force-equipped to
their neck, they are buckled to the mapped pillory, revived to full
health, and four Baothan pleasure cultists jaunt in and tickle them
for five minutes. Then the cultists leave, the pillory can be resisted
out of (5 seconds), and the player unlocks the cell door with the key
(the key crumbles with a skeleton's laugh) and retrieves their gear.
Bad End state is runtime-only — nothing about it is saved.

- Toggle: prefs var `bad_end` (default FALSE) in
  `code/modules/client/preferences.dm`, saved/loaded in
  `code/modules/client/preferences_savefile.dm` (`S["bad_end"]`), listed
  in Content Toggles (`code/modules/client/preferences_toggles.dm`,
  id `"bad_end"`, verb `/client/verb/toggle_bad_end()`).
- Trigger: `badend_try_trigger()` in `code/modules/badend/badend.dm`,
  hooked from `/mob/living/carbon/human/update_stat()` in
  `code/modules/mob/living/carbon/human/life.dm` (one line — health
  updates already resolve critical state, so this fires on first entry
  into crit without polling). Guarded: only if the toggle is on, the
  player is in crit (not dead, not already buckled), no scene is already
  running for them, and the retrigger cooldown (10 minutes after a scene
  ends) has passed.
- Fail safe: the pillory, chest and a free tile around the pillory are
  all found BEFORE anything is touched. If any is missing, the scene
  does not trigger — the player stays in crit and no gear is moved.
  Gear is never deleted or dropped on the floor: items that refuse to
  come off (TRAIT_NODROP, e.g. a cursed collar) stay worn.
- Gear: everything worn (`get_equipped_items(TRUE)`, minus held items)
  plus underwear and legwear goes into the chest via
  `transferItemToLoc` (non-force). Held items stay held.
- Key: `/obj/item/roguekey/badend`, `lockid = "badend"`, force-equipped
  to the neck slot (`SLOT_NECK`; roguekeys natively allow the neck
  slot). If the neck is still occupied after stripping, the key goes
  into the victim's hands instead so it is never deleted by a failed
  equip. Single-use: when the key unlocks a door, mineral_door
  `trykeylock()` calls the key's `on_door_unlocked()` hook (a no-op
  proc on base `/obj/item/roguekey`, overridden by the badend key),
  and the key is deleted with
  `sound/vo/mobs/skel/skeleton_laugh.ogg`. `trykeylock()` is the
  single funnel for key unlocks (click, bump, right-click, keyring),
  so the key crumbles on every route, and the hook only fires on a
  locked-to-unlocked transition with a matching lockhash. The lockid
  is unique, so the key opens no other door. Note: bump-unlocking
  still needs the key in the active hand — a key worn on the neck
  cannot bump-unlock (the door's `Bumped()` only checks the held
  item).
- Pillory: `/obj/structure/bondage/x_pillory/badend`, with a
  `punishment_active` var. While TRUE, nobody can get the victim out
  (victim resisting or a bystander unstrapping). Once FALSE, the victim
  resists out in 5 seconds (base x-pillory: 10); someone else
  unstrapping them uses the base 3 seconds.
- Revival: `revive(full_heal = TRUE)` plus explicit unconscious/sleep
  clearing, before the cultists arrive.
- Cultists: plain `/mob/living/carbon/human` NPCs (`mode = NPC_AI_OFF`,
  so no AI and no wandering), given `TRAIT_DEPRAVED` (the Baothan
  regalia burns the unworthy) and `TRAIT_NOSLEEP` (clientless
  NPC_AI_OFF humans fall asleep after 90s idle; the scene lasts 5
  minutes). Dressed in the exact Baothan set from
  `/datum/outfit/job/roguetown/baothaarmor` — cuirass, straps,
  leg-plates, bracers, helm of desire, hip-links, bracelets, anklets,
  blacksteel collar (note the `boatha` typo in the collar typepath,
  copied as-is) — minus the whip and satchel. They arrive with the
  jaunt-in visual (`/obj/effect/temp_visual/wizard`) and leave with
  the jaunt-out (`/obj/effect/temp_visual/wizard/out`).
- Tickle: each cultist picks a random spot from Breasts, Armpits,
  Genitals, Belly, Feet (mapped through the shared
  `tickle_spot_for_zone()`), tickles it 10 times — one 2-second
  do_after + one `do_tickle()` per repetition, clothwipe sound — then
  picks a new random spot. Cultists tickle bare-handed with
  `bypass_checks = TRUE` (see `do_tickle()`): the victim is here by
  their own toggle, so the normal consent/exposure refusals do not
  apply to them; laughter, arousal, stamina drain and squirming still
  run. The normal click/sexcon routes never pass this flag.
- End: after 5 minutes (`BADEND_DURATION`) the punishment stops
  (`punishment_active = FALSE`); each cultist finishes its current
  10-rep loop, jaunt-outs, and is deleted. If the player disconnects,
  dies, is unbuckled, or the pillory is gone, the scene ends early at
  once (cultists stop immediately, victim unbuckled if still there).
  If every cultist is gone while the scene is still running, the scene
  also ends early rather than leaving the victim strapped with no way
  out. Retrigger cooldown after a scene ends: 10 minutes
  (`BADEND_COOLDOWN`).
- Known limitation: if the round ends mid-scene, the round-end
  character save captures the victim as a normal revived character —
  their gear is in the cell chest and is NOT part of the character
  save, so it is lost on reboot (the chest is a map object, not a
  character). The neck key, being worn at save time, may be saved as
  worn gear and restored on rejoin. Bad End state itself is never saved.

### Mapping contract (what Jon places in the map)

- **Cell pillory:** one `/obj/structure/bondage/x_pillory/badend`
  inside the cell. The code finds the nearest one to the victim by
  typepath (no landmark). Keep at least one free tile around it — the
  four cultists spawn on the free cardinal/diagonal tiles around it.
- **Gear chest:** one `/obj/structure/closet/crate/chest/badend`
  outside the cell. The code finds the nearest one **to the pillory**
  by typepath (no landmark). It is unlocked by default (`locked =
  FALSE`, no lockid).
- **Cell door:** a mineral door (e.g. `/obj/structure/mineral_door`)
  on the cell with `lockid = "badend"`. The badend key shares its
  lockhash through `GLOB.lockids`, so the key opens only this door.
  The door must start locked.
- **Wilderness portals:** mapped in by Jon — the code does not touch
  them; they are how the player leaves after retrieving their gear.

### Hooks into the rest of the code (Bad End, all marked in place)

- `code/modules/mob/living/carbon/human/life.dm` — one-line
  `badend_try_trigger(src)` call at the top of
  `/mob/living/carbon/human/update_stat()`.
- `code/modules/client/preferences.dm` — `bad_end` pref var plus
  `"bad_end"` in the content-toggles `boolean_settings` list.
- `code/modules/client/preferences_savefile.dm` — `S["bad_end"]`
  load/save.
- `code/modules/client/preferences_toggles.dm` — Content Toggles
  entry, Topic case, `/client/verb/toggle_bad_end()`.
- `code/modules/tickle/tickle.dm` — `do_tickle()` gained an optional
  `bypass_checks` param (Bad End cultists only); the normal routes
  are unchanged.
- `code/game/objects/items/rogueitems/keys.dm` — no-op
  `on_door_unlocked()` proc on `/obj/item/roguekey`, overridden by
  the badend key.
- `code/game/objects/structures/mineral_doors.dm` — `trykeylock()`
  calls `K.on_door_unlocked(src, user)` on a locked-to-unlocked
  transition (single-key and keyring branches).
