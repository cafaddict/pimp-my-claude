---
name: herdr-spawn
description: "herdr-core(hc)로 대화형 에이전트(Claude, Codex, Gemini/agy)나 워커를 현재 부모($HC_TERMINAL_ID) 아래에 띄우되, 부모가 닫혀도 자식이 계속 실행되게(--outlive-parent) 관리한다. hc로 에이전트 띄우기, herdr-spawn, 백그라운드 워커 실행 요청에 사용한다."
---

`hc`(herdr-core)로 자식 에이전트를 띄울 때 **부모-자식 계층은 유지**하면서 **부모가 닫혀도 자식이 살아 남게**(`--outlive-parent`) 실행·관리하는 절차다.

## 1. 기본 실행 규칙

- **항상 `--bg`와 `--outlive-parent`를 함께 붙인다.**
  - `--parent`를 생략하면 현재 터미널(`$HC_TERMINAL_ID`)이 자동으로 부모가 되어 Herdr 사이드바에서 부모 아래로 묶인다.
  - 특정 부모 아래에 붙여야 하면 `--parent <id>`를 명시한다. `--no-parent`는 쓰지 않는다.
  - `--outlive-parent` 덕분에 부모 패인이나 부모 에이전트가 종료되어도 자식 에이전트는 중단되지 않고 계속 실행된다.
- **항상 대화형으로 실행한다.** `-p` 같은 일회성 print 모드는 쓰지 않아야 사람이 `hc attach`나 Herdr UI로 바로 개입할 수 있다.
- **이름(`--name`)과 작업 디렉터리(`--cwd`)를 명시한다.** 이름은 `a-z 0-9 - _` 1~32자이며 실행 중인 터미널 간 유일해야 한다.
- 작업 지시에는 수정 허용 범위, 무단 서브에이전트 생성 금지, 완료/막힘 시 보고 명령(`hc send $HC_TERMINAL_ID "<요약>"`)을 넣는다.

## 2. 에이전트별 실행 명령

먼저 `hc templates`로 적합한 템플릿이 있는지 확인하고, 없으면 아래 명령으로 직접 실행한다.

```bash
# Claude Code
hc run --bg --outlive-parent --name <이름> --cwd <경로> \
  claude "<작업 지시>. 완료하거나 막히면 hc send $HC_TERMINAL_ID 로 보고해."

# Codex CLI (--no-daemon 필수: 생략 시 공유 데몬 때문에 첫 터미널에 종속됨)
hc run --bg --outlive-parent --name <이름> --cwd <경로> \
  codex --no-daemon "<작업 지시>. 완료하거나 막히면 hc send $HC_TERMINAL_ID 로 보고해."

# Gemini / Antigravity CLI (agy)
hc run --bg --outlive-parent --name <이름> --cwd <경로> \
  agy -i "<작업 지시>. 완료하거나 막히면 hc send $HC_TERMINAL_ID 로 보고해."
```

초기 메시지가 안정적으로 안 들어가는 프로그램이면 빈 실행 뒤 준비를 기다렸다가 보낸다:

```bash
hc run --bg --outlive-parent --name <이름> --cwd <경로> <프로그램>
hc wait <이름>
hc send <이름> "<작업 지시>"
```

## 3. 시작 확인 · 대기 · 수집

- `first_message.sent`가 `false`면 무조건 재전송하지 말고 `hc read <이름>`으로 화면(trust 다이얼로그 등)을 먼저 확인한 뒤 `hc keys <이름> ...`로 해제하고 `hc send`한다.
- **`sleep`으로 폴링하지 않는다.** 대기에는 `hc wait`만 쓴다:
  - 단일 자식: `hc wait <이름>`
  - 여러 자식: `hc wait --children any` 또는 `hc wait --children all`
- 상태·화면 확인: `hc ls`, `hc get <이름>`, `hc read --lines 100 <이름>`
- 추가 지시·중단: `hc send <이름> "<지시>"`, `hc interrupt <이름>`
- 사용자가 화면에서 직접 보고 싶어 하면 Herdr 창에 띄운다:
  - 잠깐 엿보기: `herdr-app do terminal.peek --terminal <id>`
  - 탭/패인으로 고정: `herdr-app do terminal.keep --terminal <id>`

## 4. 정리

`--outlive-parent`로 띄운 자식은 부모가 닫혀도 자동으로 사라지지 않는다.
작업이 끝나고 결과를 확인한 뒤 더 이상 살려 둘 필요가 없을 때만 `hc kill <이름> && hc rm <이름>`으로 정리한다.
`hc server stop`이나 `hc server restart`는 사용자가 명시적으로 요청하지 않는 한 실행하지 않는다.
