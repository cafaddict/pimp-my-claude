#!/bin/bash
# Antigravity Stop hook: 작업 완료 알림 (크로스 플랫폼)

INPUT=$(cat)

if command -v jq >/dev/null 2>&1; then
  REASON=$(printf '%s' "$INPUT" | jq -r '.terminationReason // ""' 2>/dev/null || true)
  CONT=$(printf '%s' "$INPUT" | jq -r '.continuationActive // false' 2>/dev/null || true)
  if [ "$REASON" = "USER_CANCELED" ] || [ "$CONT" = "true" ]; then
    printf '{}\n'
    exit 0
  fi
fi

case "$(uname -s)" in
  Darwin)
    osascript -e 'display notification "Antigravity 작업 완료" with title "Antigravity" sound name "Glass"' >/dev/null 2>&1 || true
    ;;
  Linux)
    if command -v notify-send &>/dev/null; then
      notify-send "Antigravity" "Antigravity 작업 완료" >/dev/null 2>&1 || true
    elif command -v zenity &>/dev/null; then
      zenity --notification --text="Antigravity 작업 완료" 2>/dev/null || true
    fi
    printf '\a' >&2
    ;;
  MINGW*|MSYS*|CYGWIN*)
    if command -v powershell.exe &>/dev/null; then
      powershell.exe -Command "[System.Reflection.Assembly]::LoadWithPartialName('System.Windows.Forms'); [System.Windows.Forms.MessageBox]::Show('Antigravity 작업 완료','Antigravity')" &>/dev/null &
    fi
    ;;
esac

printf '{}\n'
exit 0
