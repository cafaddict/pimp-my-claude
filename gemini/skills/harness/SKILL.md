---
name: harness
description: "Antigravity(Gemini) skill·hook·설정을 소스 저장소에서 개발하고 임시 환경에서 검증한다. harness, hook 만들기, skill 추가 요청에 사용한다."
---

소스 checkout은 `{{SOURCE_DIR}}`다. 설치본만 고치지 않는다. checkout이 없으면
현재 작업 중인 소스 저장소를 찾고, 소스 위치를 확정할 수 없는 경우에만 사용자에게 확인한다.

1. 요청한 컴포넌트와 변경 범위를 정한다. 이 저장소의 Antigravity(Gemini) 전용 파일은
   `gemini/skills/<name>/SKILL.md`, `gemini/hooks/*.sh`, `gemini/hooks.json`, `gemini/GEMINI.md`에 둔다.
   공통 skill은 `skills/`에 두되 Claude·Codex 동작도 함께 검증한다.
2. 여러 파일이나 비명확한 의존성이 있으면 짧은 계획을 제시한다. 기존 승인 범위는 그대로 진행하고
   새 동작·배포 결정만 확인한다.
3. 소스에서 최소 변경을 구현한다. skill은 name·description과 필요한 리소스를 포함한다.
   Antigravity hook은 camelCase JSON stdin/stdout 계약을 따른다(`PreToolUse` 차단은 exit 0 + `{"decision":"deny","reason":"..."}`,
   통과는 exit 0 + `{"decision":"allow"}`). 자동 context 주입·메모리 기록·파일 수정 hook은 기본값으로 추가하지 않는다.
4. 별도 subagent(`define_subagent` 또는 `invoke_subagent`)에 변경 범위와 기대 동작을 주고
   임시 `HOME`·`GEMINI_CONFIG_HOME`·`PIMP_MY_VAULT_DIR` 환경에서 installer/hook 계약을 검증한다.
   subagent 도구가 없으면 직접 검증하고 그 제한을 보고한다.
   실패 피드백을 고쳐 기본 최대 3회까지 검증하고 남은 실패는 숨기지 않는다.
5. `setup-gemini.sh`의 설치 대상·리소스 처리, `tests/test-gemini-port.sh`, `AGENTS.md`, `README.md`를 함께 갱신한다.
   `bash -n`, `jq empty`, installer·hook 테스트와 `git diff --check`를 실행한다.
6. 사용자가 실제 설치를 요청한 경우에만 `setup-gemini.sh`로 배포한다.
   hook 갱신은 `--upgrade-hooks --dry-run` 결과를 검토한 뒤 승인된 범위에서 실행한다.
   사용자 수정본과 기존 `hooks.json`·`mcp_config.json` 항목을 보존한다.

완료 시 변경 내용, 검사 결과, 설치 여부와 남은 제한을 보고한다. commit·push는 요청받은 경우에만 한다.
