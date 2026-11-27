#!/bin/bash
# Once per machine: switch to our theme, unless it is already active. Later
# theme changes are left alone (run_once never runs again).
command -v omarchy-theme-set >/dev/null || exit 0
[[ $(cat "$HOME/.local/state/omarchy/current/theme.name" 2>/dev/null) == zelda-ocarina-of-time ]] && exit 0
omarchy-theme-set zelda-ocarina-of-time || true
