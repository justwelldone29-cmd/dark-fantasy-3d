extends "res://scripts/VeiraMagicPierceBase.gd"
## Restore the piercing segment advertised by Shock Lance. The first enemy
## hit still determines the aim direction; only the endpoint extends to the
## spell's existing reach. The original implementation still performs its
## solid-world ray, line-of-sight filter, damage and visuals.
func cast(spell: Dictionary, source: Vector3, direction: Vector3, aim: Vector3, multiplier: float) -> bool:
	if str(spell.get("action_id", spell.get("action", ""))) == "shock_lance":
		var line := direction.normalized() if not direction.is_zero_approx() else source.direction_to(aim)
		var reach := float(spell.get("reach", spell.get("range", 16.0)))
		if line.is_finite() and line.length_squared() > 0.99 and is_finite(reach) and reach > 0.0:
			aim = source + line * reach
	return super.cast(spell, source, direction, aim, multiplier)
