---
name: feature-team
description: "독립 피처를 Antigravity subagent에 나눠 구현하고 통합한다. 여러 피처 병렬 개발이나 모듈별 작업 분할 요청에 사용한다."
---

먼저 공유 인터페이스·타입·설정과 완료 기준을 정한다. 공유 파일은 메인 agent가 담당하고
각 피처의 쓰기 범위는 겹치지 않게 나눈다. 의존하는 작업은 순서대로 실행한다.

1. `git status`로 기존 변경과 untracked 파일을 확인한다. 피처별 담당 파일, 인터페이스,
   테스트 명령과 완료 기준을 명확히 한다.
2. 피처마다 `invoke_subagent`(`TypeName: "self"` 또는 `define_subagent`로 정의한 구현 역할)를 실행한다.
   격리가 필요한 clean checkout이면 `Workspace: "share"` 또는 `"branch"`를 쓰거나,
   명시적 `git worktree add --detach <임시경로> HEAD`로 피처별 checkout을 만든다.
   공유 인터페이스 변경이 필요하면 작업을 멈추고 메인 agent에 보고하도록 지시한다.
3. 모든 결과와 검사를 확인한다. 별도 worktree/workspace를 썼다면 tracked diff와 새 파일을 모두
   확인해 원래 checkout에 순서대로 반영한다. 충돌은 변경을 버리지 말고 해결한다.
4. 통합 테스트를 실행하고 피처별 결과, 통합 변경과 남은 제한을 보고한다.
   commit·merge·push는 사용자 요청이 있을 때만 한다.

subagent 도구가 없으면 같은 범위와 검사를 유지해 순서대로 작업한다.
임시 worktree를 직접 만들었다면 반영 확인 뒤 정리하되 `--force`는 쓰지 않고, 남은 경로는 보고한다.
