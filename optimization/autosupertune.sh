#!/usr/bin/env bash
# Auto Supertune: detects the machine and applies every tweak that fits it, without asking.
# Same options as supertune.sh (--dry-run, --profile, --role, --only, --skip).
exec "$(dirname "$(readlink -f "$0")")/supertune.sh" --auto "$@"
