#!/usr/bin/env sh
set -eu

msg_file="${1:-}"
if [ -z "$msg_file" ] || [ ! -f "$msg_file" ]; then
  echo "Usage: $0 <commit-msg-file>" >&2
  exit 1
fi

clean_msg="$(sed '/^#/d' "$msg_file")"
first_line="$(printf '%s\n' "$clean_msg" | head -n 1)"

case "$first_line" in
  "Merge "*|"Revert "*)
    exit 0
    ;;
esac

if printf '%s\n' "$clean_msg" | grep -Eiq '^(co-authored-by:|generated (with|by)|signed-off-by:.*(claude|gpt|gemini|copilot|cursor|aider|antigravity))'; then
  echo "Error: commit message must not include Co-Authored-By or LLM attribution trailers." >&2
  exit 1
fi

subject_len="$(printf '%s' "$first_line" | wc -c | tr -d ' ')"
if [ "$subject_len" -gt 72 ]; then
  echo "Error: commit subject is too long ($subject_len > 72 chars). Keep it concise and direct." >&2
  exit 1
fi

if command -v cog >/dev/null 2>&1; then
  cog verify --file "$msg_file"
else
  if ! printf '%s\n' "$first_line" | grep -Eq '^(feat|fix|chore|docs|style|refactor|perf|test|build|ci|revert)(\([a-z0-9._/-]+\))?!?: .+'; then
    echo "Error: commit subject must follow Conventional Commits (e.g. 'feat(core): add engine downloader')." >&2
    exit 1
  fi
fi
