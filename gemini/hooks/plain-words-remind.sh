#!/bin/bash
# Antigravity PreInvocation hook: plain-words 상시 모드 (기본 켜짐)
#
# 끄기: touch ~/.gemini/config/.plain-words-off
# 켜기: rm ~/.gemini/config/.plain-words-off
#
# 턴의 첫 모델 호출(invocationNum == 1)에만 짧은 systemMessage를 주입해
# 도구 호출 루프마다 중복 주입되는 것을 방지한다.

INPUT=$(cat)

if [ -f "${GEMINI_CONFIG_DIR:-$HOME/.gemini/config}/.plain-words-off" ]; then
  printf '{}\n'
  exit 0
fi

if command -v jq >/dev/null 2>&1; then
  INV_NUM=$(printf '%s' "$INPUT" | jq -r '.invocationNum // 1' 2>/dev/null || echo 1)
  if [ "$INV_NUM" != "1" ]; then
    printf '{}\n'
    exit 0
  fi
fi

cat <<'EOF'
{"injectSteps":[{"systemMessage":{"systemMessage":"plain-words: 산문은 실무자가 말하는 표현으로 (유휴→idle, 축출→evict, 이질적→서로 다른, utilize→use). 정착된 용어는 그대로 (queue, TTFT, threshold, backpressure) — 억지 번역 금지. 기준: 회의에서 소리 내어 말하는 단어인가. 코드·에러·인용 제외."}}]}
EOF
exit 0
