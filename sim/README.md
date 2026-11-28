# Simulation

`world.gd` advances the match in fixed 100 ms steps. It owns actors, factions, resource balances, training queues and events. It takes a terrain query for land and water navigation. Building placement, gate passage and rampart navigation use the same grid.

Combat and gathering run on simulation actors, with events for presentation. The Godot project loads this directory through `client/sim`. Run `godot --headless --path client --script res://tests/simulation_test.gd` after importing the client project.
