extends SceneTree
## Ejecuta todas las suites de tests/ sin ventana:
##   godot --headless --path . --script res://tests/run_tests.gd
## Con nombres de archivo tras `--` solo ejecuta esas suites:
##   godot --headless --path . --script res://tests/run_tests.gd -- test_reputation.gd
## Termina con código 1 si algún test falla.

const SUITES: Array[String] = [
	"res://tests/test_edge.gd",
	"res://tests/test_grid_map.gd",
	"res://tests/test_floor_levels.gd",
	"res://tests/test_grid_furniture.gd",
	"res://tests/test_stairs.gd",
	"res://tests/test_elevator_catalog.gd",
	"res://tests/test_elevator_build.gd",
	"res://tests/test_build_commands.gd",
	"res://tests/test_grid_shapes.gd",
	"res://tests/test_doors.gd",
	"res://tests/test_min_heap.gd",
	"res://tests/test_grid_walkability.gd",
	"res://tests/test_pathfinder.gd",
	"res://tests/test_floor_links.gd",
	"res://tests/test_route_finder.gd",
	"res://tests/test_floor_performance.gd",
	"res://tests/test_agent_movement.gd",
	"res://tests/test_agents_between_levels.gd",
	"res://tests/test_elevator_system.gd",
	"res://tests/test_wander.gd",
	"res://tests/test_entrance_points.gd",
	"res://tests/test_guest_lifecycle.gd",
	"res://tests/test_room_assignment.gd",
	"res://tests/test_guests_between_levels.gd",
	"res://tests/test_room_cleanliness.gd",
	"res://tests/test_guest_spawner.gd",
	"res://tests/test_guest_texts.gd",
	"res://tests/test_staff_texts.gd",
	"res://tests/test_staff_panel.gd",
	"res://tests/test_economy_rules.gd",
	"res://tests/test_ledger.gd",
	"res://tests/test_inventory.gd",
	"res://tests/test_placed_pieces.gd",
	"res://tests/test_build_costs.gd",
	"res://tests/test_build_disposal.gd",
	"res://tests/test_build_history.gd",
	"res://tests/test_stay_payments.gd",
	"res://tests/test_daily_upkeep.gd",
	"res://tests/test_storage_capacity.gd",
	"res://tests/test_piece_piles.gd",
	"res://tests/test_save_game.gd",
	"res://tests/test_save_slots.gd",
	"res://tests/test_save_furniture.gd",
	"res://tests/test_save_floors.gd",
	"res://tests/test_terrain.gd",
	"res://tests/test_furniture_catalog.gd",
	"res://tests/test_piece_kinds.gd",
	"res://tests/test_furniture_build.gd",
	"res://tests/test_room_furniture.gd",
	"res://tests/test_comfort.gd",
	"res://tests/test_room_comfort.gd",
	"res://tests/test_star_levels.gd",
	"res://tests/test_star_progress.gd",
	"res://tests/test_star_texts.gd",
	"res://tests/test_street_arrivals.gd",
	"res://tests/test_terrain_view.gd",
	"res://tests/test_art_style.gd",
	"res://tests/test_money_texts.gd",
	"res://tests/test_room_type_catalog.gd",
	"res://tests/test_room_validator.gd",
	"res://tests/test_room_detector.gd",
	"res://tests/test_room_registry.gd",
	"res://tests/test_room_types_assignment.gd",
	"res://tests/test_room_overlay.gd",
	"res://tests/test_piles_layer.gd",
	"res://tests/test_furniture_layer.gd",
	"res://tests/test_furniture_recipe.gd",
	"res://tests/test_room_texts.gd",
	"res://tests/test_furniture_texts.gd",
	"res://tests/test_build_toolbar.gd",
	"res://tests/test_elevator_ui.gd",
	"res://tests/test_iso_projection.gd",
	"res://tests/test_wall_tileset.gd",
	"res://tests/test_wall_visibility.gd",
	"res://tests/test_level_view_walls.gd",
	"res://tests/test_level_view_floors.gd",
	"res://tests/test_level_stack.gd",
	"res://tests/test_iso_camera.gd",
	"res://tests/test_game_clock.gd",
	"res://tests/test_staff_rules.gd",
	"res://tests/test_staff_schedule.gd",
	"res://tests/test_job_board.gd",
	"res://tests/test_staff_registry.gd",
	"res://tests/test_staff_between_levels.gd",
	"res://tests/test_reception_staffing.gd",
	"res://tests/test_cleaning.gd",
	"res://tests/test_hauling.gd",
	"res://tests/test_guest_wait_reasons.gd",
	"res://tests/test_wages.gd",
	"res://tests/test_guest_rules.gd",
	"res://tests/test_bathroom_finder.gd",
	"res://tests/test_guest_review.gd",
	"res://tests/test_reputation.gd",
	"res://tests/test_guest_reviews.gd",
	"res://tests/test_guest_needs.gd",
	"res://tests/test_save_reviews.gd",
	"res://tests/test_review_texts.gd",
	"res://tests/test_sound_synth.gd",
	"res://tests/test_sound_style.gd",
	"res://tests/test_sound_limiter.gd",
	"res://tests/test_audio_settings.gd",
	"res://tests/test_game_audio.gd",
	"res://tests/test_music_player.gd",
	"res://tests/test_sound_settings_box.gd",
	"res://tests/test_playthrough_layout.gd",
	"res://tests/test_display_settings.gd",
	"res://tests/test_options_box.gd",
	"res://tests/test_refresh_throttle.gd",
	"res://tests/test_undo_texts.gd",
	"res://tests/test_help_texts.gd",
	"res://tests/test_shortcut_texts.gd",
]


func _init() -> void:
	var total_checks: int = 0
	var total_failures: int = 0
	var total_tests: int = 0
	var only: PackedStringArray = OS.get_cmdline_user_args()
	for path: String in SUITES:
		if not only.is_empty() and not only.has(path.get_file()):
			continue
		var script: GDScript = load(path) as GDScript
		var suite: TestCase = script.new() as TestCase
		print("== %s" % path.get_file())
		for method: Dictionary in suite.get_method_list():
			var method_name: String = method["name"]
			if not method_name.begins_with("test_"):
				continue
			suite.current_test = method_name
			suite.call(method_name)
			total_tests += 1
		total_checks += suite.checks
		total_failures += suite.failures
	print("")
	print("%d tests, %d comprobaciones, %d fallos" % [total_tests, total_checks, total_failures])
	quit(1 if total_failures > 0 else 0)
