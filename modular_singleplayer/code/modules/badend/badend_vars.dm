// Vars added to existing types by the Bad End, kept in one file so the
// footprint on the rest of the codebase is easy to see. Follows the
// pattern of persistence_vars_and_verb.dm.

// The Bad End scene currently running for this character, or null.
// While set, the Bad End cannot trigger again for this character.
/mob/living/carbon/human/var/datum/badend_scene/badend_scene = null

// world.time before which the Bad End cannot trigger again for this
// character (set when a scene ends). Stops an immediate re-trigger
// after the revival, or a chain-trigger if the player re-enters crit.
/mob/living/carbon/human/var/badend_cooldown_until = 0
