#!/usr/bin/env bash
# Prints a session saved by claude-code-action, shortened. The action hides
# Claude's output; printed in a workflow step, secrets get masked.
set -euo pipefail

log=$1
[[ -f $log ]] || { echo "Claude did not start"; exit 0; }
jq -r '
  def cut(n): if length > n then .[:n] + " [...]" else . end;
  .[]
  | if .type == "assistant" then
      .message.content[]
      | if .type == "text" then "\nCLAUDE: " + .text
        elif .type == "tool_use" then "\n> " + .name + " " + (.input | tostring | cut(1500))
        else empty end
    elif .type == "user" then
      .message.content | arrays | .[] | select(.type == "tool_result")
      | "  = " + (.content | if type == "string" then . else tostring end | cut(500))
    elif .type == "result" then
      "\nRESULT: \(.subtype), \(.num_turns) turns, \(.duration_ms / 60000 | round) min"
    else empty end' "$log"
