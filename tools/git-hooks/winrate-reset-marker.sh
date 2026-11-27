#!/bin/sh
# FacilityBound: every applied update resets the training win rate to 50/50 on the next launch.
# Installed as post-merge / post-applypatch / post-rewrite / post-checkout (see tools/git-hooks/install.ps1).
# post-checkout: only on branch checkouts ($3 = 1) that actually change HEAD.
if [ "$HOOK" = "post-checkout" ] && { [ "$3" != "1" ] || [ "$1" = "$2" ]; }; then exit 0; fi
top=$(git rev-parse --show-toplevel) || exit 0
echo "$(git rev-parse --short HEAD) $(date '+%Y-%m-%d %H:%M') via $HOOK" > "$top/winrate_reset_pending"
exit 0
