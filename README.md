# 2vs0 statusline-kr

Claude Code 터미널 하단에 **컨텍스트·계정 한도·구동중 서브에이전트·원화 비용**을 한눈에 보여주는 statusline입니다.
레이아웃 엔진(바 렌더링·반응형 골격)은 [jojo-dan/claude-code-statusline](https://github.com/jojo-dan/claude-code-statusline)(MIT)의 것을 사용했고,
기능 행들 — **⚒ 서브에이전트 · 한도/리셋 · 원화 비용 · effort 배지** — 은 자체 설계·구현입니다.

A Claude Code statusline with Korean flavor — context bar, 5H/7D/Fable quota with reset countdown,
**running-subagents (⚒) row**, session cost in KRW, and a reasoning-effort badge. English notes below.

![2vs0 statusline-kr 실사용 화면 — ⚒ 행에 구동중 서브에이전트 2개가 표시된 모습](docs/screenshot.png)

> 실사용 스크린샷. 둘째 줄 ⚒ 행이 구동중 서브에이전트(유형·모델·작업명)입니다.
> 가운데 `오늘/누적`·`Codex` 열은 개인 대시보드 연동 예시로 이 저장소에는 포함되지 않습니다
> (공개판은 아래 샘플처럼 Claude 단독 한도 표시).

```
📂 my-project  fable5 ⚡xhi 200k
⚒ 2 Explore·opus4.8·api-server DB 마이그레이션 점검 ┊ general·sonnet5 관리자 UI 개편
CTX ███████░░░░░░░░  50%  100k/200k
5H  ██░░░░░░░░░░░░░  14%  ↻ 3h12m
7D  █████░░░░░░░░░░  37%  ↻ 4d2h
FB  █░░░░░░░░░░░░░░   8%  ↻ 6d12h
💰 ₩4,812 ($3.14 · 1532원)
main
```

## 기능

| 행 | 내용 |
|---|---|
| 📂 헤더 | 프로젝트명 · 모델(축약) · ⚡effort 배지(lo/md/hi/xhi/max, `↯fast`) · 컨텍스트 크기 |
| ⚒ 서브에이전트 | **구동중인 하위 에이전트의 유형 · 실제 모델 · 작업 폴더 · 작업명** (최대 3개+N, 없으면 행 숨김) |
| CTX | 컨텍스트 사용률 바 (70%↑ 노랑, 90%↑ 빨강) |
| 5H / 7D | 계정 한도(5시간/7일) + 리셋 카운트다운, 만료 캐시는 `⚠ stale` |
| FB | Fable 모델 주간 한도 (해당 한도가 없는 계정에선 자동 숨김) |
| 💰 | 세션 비용 원화 환산 (환율 1일 캐시, [open.er-api.com](https://open.er-api.com)) |
| 브랜치 | git 브랜치 + `.phase` 파일이 있으면 단계 표시 |

- **반응형**: 터미널 폭에 따라 L(60+)/M(40+)/S 3단 레이아웃.
- **⚒ 행의 원리**: 세션의 `subagents/*.meta.json`과 에이전트 트랜스크립트를 읽어
  실제 구동 모델까지 표시합니다. 동기/비동기 발사 모두 완료를 감지해 행이 자동으로 사라집니다.

## 설치

요구사항: `bash`, `jq`, `curl` (macOS / Linux / WSL)

```bash
git clone https://github.com/Moonlighter99/2vs0-statusline-kr.git ~/.claude/statusline-kr
```

`~/.claude/settings.json`에 추가:

```json
{
  "statusLine": {
    "type": "command",
    "command": "bash ~/.claude/statusline-kr/scripts/statusline.sh",
    "padding": 1,
    "refreshInterval": 30
  }
}
```

Claude Code를 재시작하면 적용됩니다.

## 설정 (행 토글)

`~/.claude/settings.json`의 `statusline` 객체로 행별 on/off (생략 시 전부 `true`):

```json
{ "statusline": { "5h": false, "agents": true } }
```

| 키 | 행 |
|---|---|
| `statusline.ctx` | CTX 바 |
| `statusline.5h` / `statusline.7d` | 계정 한도 |
| `statusline.fb` | Fable 주간 한도 |
| `statusline.agents` | ⚒ 서브에이전트 행 |
| `statusline.branch` | 브랜치/phase |

기타: `CLAUDE_STATUSLINE_OFF=1`로 전체 비활성, `CLAUDE_SL_ULTRACODE=1`(또는 `~/.claude/.sl-ultracode` 파일)로 xhigh를 `⚡ultra`로 배지.

## 동작에 대한 정직한 안내

- `fetch-usage.sh`는 **본인 계정의 한도 조회**를 위해 로컬에 저장된 Claude Code OAuth 자격증명을 읽어
  Anthropic usage API를 호출합니다. 자격증명이 외부로 전송되는 일은 없으며, 결과는 `/tmp`에 캐시됩니다.
- 환율은 open.er-api.com에서 1일 1회 가져옵니다 (실패 시 고정 폴백값).

## English notes

The layout engine (bar rendering, responsive skeleton) comes from
jojo-dan/claude-code-statusline (MIT). The feature rows are original work by Moonlighter99:
running-subagents (⚒) row (agent type · actual model · working dir · task, sync and async spawns),
Fable weekly-limit row, session cost in KRW with a daily-cached FX rate, reasoning-effort badge,
and per-row toggles. Install: clone + wire `statusLine` in `~/.claude/settings.json` as above.

## Credits & License

- 레이아웃 엔진 / Layout engine: [jojo-dan/claude-code-statusline](https://github.com/jojo-dan/claude-code-statusline) (MIT)
- 기능 설계·구현 / Feature design & implementation: [Moonlighter99](https://github.com/Moonlighter99) — MIT. See [LICENSE](LICENSE).
