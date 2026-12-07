#!/bin/bash
# Antigravity PreToolUse hook (matcher: run_command): 위험 명령 차단.
# 좁은 guardrail이며 Antigravity sandbox/승인 정책을 대신하지 않는다.
#
# Antigravity 계약:
#   차단: exit 0 + stdout '{"decision":"deny","reason":"..."}'
#   통과: exit 0 + stdout '{"decision":"allow"}' (decision 누락 시 빈 사유로 deny 처리됨)

INPUT=$(cat)
if COMMAND=$(printf '%s' "$INPUT" | jq -er '.toolCall.args.CommandLine // ""' 2>/dev/null); then
  if [ -z "$COMMAND" ]; then
    printf '{"decision":"allow"}\n'
    exit 0
  fi
else
  # jq가 없거나 JSON 파싱 실패 시 원시 입력에서 CommandLine 추출
  EXTRACTED=$(printf '%s' "$INPUT" \
    | sed -nE 's/.*"CommandLine"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)".*/\1/p' \
    | sed -e 's/\\"/"/g')
  EXTRACTED="${EXTRACTED//\\n/$'\n'}"
  COMMAND="$EXTRACTED
$(printf '%s' "$INPUT" | tr '{}[],:"' '\n\n\n\n\n\n\n')"
fi

block() {
  local reason="위험 명령 차단됨 ($1): $2"
  if command -v jq >/dev/null 2>&1; then
    jq -nc --arg reason "$reason" '{"decision":"deny","reason":$reason}'
  else
    local esc
    esc=$(printf '%s' "$reason" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr '\n' ' ')
    printf '{"decision":"deny","reason":"%s"}\n' "$esc"
  fi
  exit 0
}

strip_quotes() { printf '%s' "$1" | tr -d "\"'"; }

# rm -rf 대상: 루트, 홈, 현재 디렉터리 자체만. ~/.gemini/config/skills/foo, ./build 등은 허용.
is_root_target() {
  # shellcheck disable=SC2088  # literal ~ and $HOME as typed in the command
  case "$(strip_quotes "$1")" in
    /|/\*|'~'|'~/'|'~/*'|'$HOME'|'$HOME/'|'$HOME/*'|'${HOME}'|'${HOME}/'|'${HOME}/*'|.|./) return 0 ;;
  esac
  return 1
}

cmd_name() { local w; w="$(strip_quotes "$1")"; w="${w#\\}"; printf '%s' "${w##*/}"; }

check_segment() {
  local seg="$1" words w i n sub short="" long="" target_hit=false wrapper=""
  read -r -a words <<< "$seg"
  n=${#words[@]}
  i=0
  while [ "$i" -lt "$n" ]; do
    w="$(strip_quotes "${words[$i]}")"
    if [[ "$w" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then i=$((i + 1)); continue; fi
    case "$(cmd_name "$w")" in
      sudo|command|exec|nohup|time|env|xargs|eval|nice|timeout|'{'|'!'|then|do|else)
        wrapper="$(cmd_name "$w")"; i=$((i + 1)) ;;
      bash|sh|zsh|dash)
        if [ "$((i + 1))" -lt "$n" ] && [[ "${words[$((i + 1))]}" =~ ^-[a-z]*c$ ]]; then
          i=$((i + 2))
        else
          return 0
        fi
        ;;
      -*)
        [ "$i" -gt 0 ] || return 0
        case "$wrapper:$w" in
          sudo:-[ughpCUrtD]|nice:-n|timeout:-[sk]|env:-[uSC]|xargs:-[IinLPsdEa]) i=$((i + 2)) ;;
          *) i=$((i + 1)) ;;
        esac
        ;;
      [0-9]*)
        if [ "$wrapper" = timeout ]; then wrapper=""; i=$((i + 1)); else break; fi
        ;;
      *) break ;;
    esac
  done
  [ "$i" -lt "$n" ] || return 0
  w="$(cmd_name "${words[$i]}")"
  case "$w" in
    rm)
      for ((i = i + 1; i < n; i++)); do
        w="$(strip_quotes "${words[$i]}")"
        case "$w" in
          --) ;;
          --*) long="$long $w" ;;
          -*) short="$short${w#-}" ;;
          *) is_root_target "$w" && target_hit=true ;;
        esac
      done
      if [ "$target_hit" = true ] \
        && { [[ "$short" == *[rR]* ]] || [[ "$long" == *" --recursive"* ]]; } \
        && { [[ "$short" == *f* ]] || [[ "$long" == *" --force"* ]]; }; then
        block "시스템 경로 삭제" "$seg"
      fi
      ;;
    git)
      for ((i = i + 1; i < n; i++)); do
        w="$(strip_quotes "${words[$i]}")"
        case "$w" in
          -C|-c) i=$((i + 1)) ;;
          -*) ;;
          *) sub="${w#\\}"; break ;;
        esac
      done
      for ((i = i + 1; i < n; i++)); do
        w="$(strip_quotes "${words[$i]}")"
        case "$w" in
          --) break ;;
          --*) long="$long $w" ;;
          -*) short="$short${w#-}" ;;
        esac
      done
      case "$sub" in
        push)
          if [[ "$short" == *f* ]] || [[ "$long" == *" --force"* ]]; then
            block "git push --force" "$seg"
          fi
          ;;
        reset)
          [[ "$long" == *" --hard"* ]] && block "git reset --hard" "$seg"
          ;;
        clean)
          if { [[ "$short" == *f* ]] || [[ "$long" == *" --force"* ]]; } && [[ "$short" == *d* ]]; then
            block "git clean -fd" "$seg"
          fi
          ;;
      esac
      ;;
  esac
  return 0
}

while IFS= read -r segment; do
  check_segment "$segment"
done < <(printf '%s\n' "$COMMAND" | tr ';&|()`' '\n\n\n\n\n\n')

# SQL 위험 명령은 따옴표 안(psql -c "...")에 있어도 막는다.
if printf '%s\n' "$COMMAND" | grep -qiE 'DROP[[:space:]]+(TABLE|DATABASE)'; then
  block "SQL" "$(printf '%s' "$COMMAND" | head -1)"
fi

printf '{"decision":"allow"}\n'
exit 0
