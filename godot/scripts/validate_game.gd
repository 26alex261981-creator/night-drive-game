	if race.get_node_or_null("Rival_AI") == null or race.get_node_or_null("RaceHUD") == null:
		_fail("Subaru selection did not create the rival driver and race HUD.")
		return

	# Exercise the opposite menu selection in a clean race state. The first
	# selection has already created checkpoint Areas; remove those nodes and
	# clear the typed route arrays before rebuilding the second vehicle pairing.
	for race_child in race.get_children():
		if race_child.name.begins_with("Checkpoint_") or race_child.name == "FinishLine":
			race_child.free()
	var previous_checkpoint_positions: Array = race.get("_checkpoint_positions")
	var previous_checkpoint_forwards: Array = race.get("_checkpoint_forwards")
	previous_checkpoint_positions.clear()
	previous_checkpoint_forwards.clear()
	race.set("_next_checkpoint", 0)
	race.set("_race_finished", false)
	race.get_node("Levorg_Player").free()
	race.get_node("Honda_CRZ_Rival").free()
	race.get_node("Rival_AI").free()
	race.get_node("RaceHUD").free()
	race.set("_race_setup_complete", false)
	race.call("_start_race", true)
	await process_frame
	var honda_player := race.get_node_or_null("Honda_CRZ_Player") as VehicleController
	var honda_rival := race.get_node_or_null("Levorg_Rival") as VehicleController
	if honda_player == null or honda_rival == null:r race.get_node_or_null("RaceHUD") == null:
		_fail("Subaru selection did not create the rival driver and race HUD.")
		return

	# Exercise the opposite menu selection and check its GEVP drivetrain configuration.
	race.get_node("Levorg_Player").free()
	race.get_node("Honda_CRZ_Rival").free()
	race.get_node("Rival_AI").free()
	race.get_node("RaceHUD").free()
	race.set("_checkpoint_positions", [])
	race.set("_checkpoint_forwards", [])
	race.set("_race_setup_complete", false)
	race.call("_start_race", true)