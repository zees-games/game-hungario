#!/usr/bin/env bash
# Frames of the in-game map editor (F9) on the real client: gs-game's tool, see its docs/qa.md. gpu.sh only runs tools/*.sh.
exec bash "$(dirname "$0")/../addons/gs_game/tools/gs_game_map_edit_shot.sh" "$@"
