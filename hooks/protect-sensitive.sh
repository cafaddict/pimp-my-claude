#!/bin/bash
# PreToolUse hook: 민감 파일 수정 차단
# .env, credentials, secrets, 키 파일 등

INPUT=$(cat)
FILE_PATHS=$(printf '%s\n' "$INPUT" | jq -r '
  if .tool_name == "apply_patch" then
    (.tool_input.command // "") | split("\n")[] |
      capture("^\\*\\*\\* (?:Add File|Update File|Delete File|Move to): (?<path>.+)")? | .path | sub("\r$"; "")
  else
    .tool_input.file_path // .tool_input.path // empty
  end
')

while IFS= read -r FILE_PATH; do
  BASENAME=${FILE_PATH##*/}
  if printf '%s\n' "$BASENAME" | grep -iE '^\.env($|\.)|^credentials\.|^secrets?\.|\.pem$|\.key$|^id_rsa|^id_ed25519' >/dev/null; then
    echo "민감 파일 수정 차단: $FILE_PATH" >&2
    exit 2
  fi
done <<< "$FILE_PATHS"
exit 0
