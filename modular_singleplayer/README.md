# modular_singleplayer — character persistence (Prototype 1)

Character persistence only. No world persistence. No kink-adventure
content yet.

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
