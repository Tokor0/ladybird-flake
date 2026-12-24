#!/usr/bin/env bash
# Succeeds if a session saved by claude-code-action ended because Claude
# rejected the login.
set -euo pipefail

log=$1
[[ -f $log ]] || exit 1
jq -e 'any(.[]; .error? == "authentication_failed"
  or (.type == "result" and .is_error and (.api_error_status == 401 or .api_error_status == 403)))' "$log" > /dev/null
