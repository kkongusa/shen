.PHONY: all run test

all:
	sh build_support/build-waves1.sh

run: all
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1"

test: all
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/prototype_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/audio_monitor_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/preferences_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/ocean_controls_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/water_visibility_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/menu_defaults_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/population_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/island_objects_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/asset_gallery_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/beach_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/landforms_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/clouds_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/cloud_figurine_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/cloud_rain_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/xylophone_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/piano_action_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/piano_keyboard_physics_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/piano_samples_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/piano_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/saxophone_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/drum_kit_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/cloud_instrument_fit_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/cloud_conductor_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/cloud_conductor_test.gd -- --canopy-only
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/ensemble_stage_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/instruments_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/emergence_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/concurrent_controls_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/midi_hail_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/recording_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/flight_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/signs_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/ensemble_flight_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/ensemble_flight_test.gd -- --epic-only
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/ensemble_flight_test.gd -- --epic-only --canopy
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/ripple_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/ripple_tiles_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/offline_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/score_export_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/performance_take_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/weather_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/weather_controls_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/weather_ocean_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/stars_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/moon_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/bonfire_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/windmill_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/torches_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/swarm_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/fireworks_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/swarm_midi_test.gd
	sh build_support/godot.sh --headless --path "$(CURDIR)/build/waves1" --script res://tests/show_chapters_test.gd
	sh build_support/godot.sh --headless --path "$(CURDIR)/build/waves1" --script res://tests/swarm_camera_tour_test.gd
	sh build_support/godot.sh --path "$(CURDIR)/build/waves1" --script res://tests/swarm_show_test.gd
