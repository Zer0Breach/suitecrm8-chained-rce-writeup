#!/usr/bin/env bash
# Run every chain in order and print a summary.
#
# 1. Chain C: low-priv -> admin -> install -> unauthenticated RCE
# 2. Chain A: low-priv -> scheduler -> OS command (needs the module from chain C)
# 3. Chain B: re-check the unauthenticated entryPoint
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
DIR="$(dirname "$0")"

banner() { echo; echo "========== $* =========="; }

banner "CHAIN C — low-priv -> admin -> install -> unauth RCE"
bash "$DIR/chain-c-full.sh"

banner "CHAIN A — low-priv -> scheduler -> OS command"
bash "$DIR/chain-a-scheduler.sh"

banner "CHAIN B — unauthenticated entryPoint (already installed)"
bash "$DIR/step-3-unauth-trigger.sh"

banner "DONE"
echo "Reminder: the install step always needs an admin action or a pre-installed"
echo "malicious package. This is a lab demonstration, not a zero-precondition exploit."
