---
name: guide
description: "사용자가 guide 또는 설치 기능 안내를 요청했을 때 Antigravity(Gemini) skills·hooks·MCP·vault 현황을 읽어서 보여준다."
---

읽기만 한다. 설정을 고치거나 vault sync·색인을 실행하지 않는다.
전역 경로는 설치 시 정해진 `{{GEMINI_CONFIG_DIR}}`와 `{{SKILLS_DIR}}`이고, 프로젝트의
`GEMINI.md`, `AGENTS.md`, `.agents/`도 함께 살펴본다. 현재 세션에서 보이는 skill 목록이 있으면 대조한다.

1. **Skills**: 각 `SKILL.md`의 frontmatter에서 name·description만 읽는다. 여러 줄 description도
   보존한다. 전역 `{{SKILLS_DIR}}`와 프로젝트 `.agents/skills/`를 구분해 표시한다.
2. **Hooks**: 전역 `{{GEMINI_CONFIG_DIR}}/hooks.json`과 프로젝트 `.agents/hooks.json`을 파싱한다.
   Antigravity `hooks.json`의 named hook 그룹별 바인딩은 다음처럼 추출할 수 있다. 파일이 없으면 건너뛴다.
   ```bash
   jq -r 'to_entries[] | .key as $group | .value as $spec | ($spec.enabled // true) as $en |
     ($spec | del(.enabled) | to_entries[]) | .key as $ev |
     if ($ev == "PreToolUse" or $ev == "PostToolUse") then
       (.value[] | (.matcher // "*") as $m | (.hooks // [])[] | "\($group)\t\($en)\t\($ev)\t\($m)\t\(.command)")
     else
       (.value[] | "\($group)\t\($en)\t\($ev)\t-\t\(.command)")
     end' "{{GEMINI_CONFIG_DIR}}/hooks.json"
   ```
   등록 그룹·활성 여부·이벤트·matcher·command를 보여주고, 실행 파일이 없는 끊긴 바인딩이 있으면 표시한다.
3. **MCP Servers**: `{{GEMINI_CONFIG_DIR}}/mcp_config.json`의 `.mcpServers` 키 이름과 transport(stdio/HTTP)만 확인한다.
   env 값·토큰·비밀 값은 절대 출력하지 않는다.
4. **Rules & Vault**: `{{GEMINI_CONFIG_DIR}}/GEMINI.md` 존재 및 symlink 대상을 확인하고,
   `${PIMP_MY_VAULT_DIR:-$HOME/Documents/vault}` 최상위 디렉토리만 확인한다.
   없으면 미설치로 표시한다. 노트 본문과 인증 정보는 읽지 않는다.

기능별로 이름, 설명, 사용법, 설치·활성화 확인 상태를 표로 보고한다.
