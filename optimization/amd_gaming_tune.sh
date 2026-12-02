#!/usr/bin/env bash
# AMD gaming / low-latency mode. Kept for compatibility: it is now supertune's opt-in "amd"
# module (Supertune asks about it). Only bare-metal AMD desktops, game servers and hosting
# nodes; laptops, Pis and VMs are refused. It asks before applying unless --force/--yes.
#   --revert, -r   turn it off again
#   --force, -f    don't ask (same as supertune --yes)
dir="$(dirname "$(readlink -f "$0")")"
args=()
for a in "$@"; do
    case $a in
    --revert | -r) exec "$dir/supertune.sh" --undo-amd ;;
    --force | -f) args+=(--yes) ;;
    *) args+=("$a") ;;
    esac
done
exec "$dir/supertune.sh" --only amd "${args[@]}"
