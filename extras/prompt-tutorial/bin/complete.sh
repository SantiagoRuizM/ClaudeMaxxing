#!/usr/bin/env bash
# One completion for Anthropic's prompt engineering tutorial (its get_completion), on the Claude plan instead
# of an API key: claude -p with Haiku, no tools, no settings (hooks, plugins, CLAUDE.md) and no ClaudeMaxxing
# plugins, from an empty folder, so the answer is the model's alone.
# Usage: complete.sh [-s system_prompt] [-p prefill] < prompt
system="You are Claude, an AI assistant made by Anthropic."
prefill=""
while getopts "s:p:" opt; do
  case $opt in
    s) system=$OPTARG ;;
    p) prefill=$OPTARG ;;
    *) echo "usage: complete.sh [-s system_prompt] [-p prefill] < prompt" >&2; exit 2 ;;
  esac
done
prompt=$(cat)
if [ -z "$prompt" ]; then echo "complete.sh: the prompt goes on stdin" >&2; exit 2; fi
# The CLI has no prefill: the reply is asked to start with it, as the API's assistant turn would.
if [ -n "$prefill" ]; then
  prompt="$prompt

(Begin your reply with exactly this text and continue from it: $prefill)"
fi
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
cd "$work" || exit 1
CLAUDE_CODE_PLUGIN_DIRS= CLAUDEVOICE=off claude -p --model haiku --tools "" --setting-sources "" \
  --no-session-persistence --system-prompt "$system" <<<"$prompt"
