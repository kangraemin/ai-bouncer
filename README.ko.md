# ai-bouncer

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

[English](README.md) | **한국어**

ai-bouncer는 AI 코딩 도구 [Claude Code](https://docs.anthropic.com/en/docs/claude-code)가 정해 둔 단계를 다 거치기 전에 작업이 끝났다고 하지 못하게 막아요. 단계는 계획, 구현, 검증, 커밋처럼 직접 정해요.

레포 안의 YAML 파일에 단계를 적어 두세요. Claude가 응답을 끝내려 하면 훅(그 순간 Claude Code가 자동으로 실행하는 스크립트)이 지금 단계를 검사해요. 통과하지 못하면 Claude가 검사 출력을 받아 보고 계속 일해요. 통과하면 다음 단계에서 할 일을 받아요.

## 예시

```yaml
workflows:
  simple:
    label: 구현하고 테스트
    stages: [implement, verify]

stages:
  implement:
    prompt: 요청받은 것을 구현한다.
  verify:
    items:
      test:
        prompt: "`bouncer record test npm test`로 테스트를 돌린다."
        run: bouncer passed test
```

- `prompt`는 그 단계에서 Claude에게 시킬 일이에요.
- `run`은 종료 코드 0(성공)으로 끝나야 그 단계를 마친 것으로 치는 명령이에요.

여기서 테스트는 Claude가 직접 돌리고, 훅은 저장된 결과가 최신이고 통과했는지만 확인해요. 항목은 이름을 기준으로 합쳐지기 때문에, 기본으로 들어 있는 변경 내용 리뷰 검사도 `test` 옆에 그대로 남아요. 이 예시는 [`examples/01-minimal.yaml`](examples/01-minimal.yaml)을 옮긴 거예요. [Next.js](examples/02-web-nextjs.yaml), [React Native](examples/03-app-react-native.yaml), [Python](examples/04-backend-python.yaml), [모노레포](examples/05-monorepo.yaml)용 예시도 네 개 더 있어요.

## 설치

`git`, `jq`, `python3`가 필요하고, `~/.local/bin`이 `PATH`에 있어야 해요.

```bash
curl -fsSL https://raw.githubusercontent.com/kangraemin/ai-bouncer/main/get.sh | bash
```

레포 안에서 실행하면 그 레포에서도 켤 수 있어요. 셋 중 하나를 고르라고 터미널에서 물어보고, 거기서 물을 수 없으면 다음 Claude Code 세션에서 물어봐요.

1. 대화로 설정하기. Claude가 레포의 테스트, 린트, 빌드 명령을 찾아보고 어떻게 일하고 싶은지 물어봐요.
2. 기본값 쓰기.
3. 이 레포에서는 끄기.

그다음 새 Claude Code 세션을 열고 평소처럼 수정을 부탁하세요. Claude가 `/dev-bounce` 스킬로 작업을 시작하고, 어떤 모드와 검사를 쓸지 물어봐요.

```bash
# 엔진과 이 도구를 쓰는 모든 레포를 업데이트 (설정은 그대로)
curl -fsSL https://raw.githubusercontent.com/kangraemin/ai-bouncer/main/get.sh | bash -s update

# 이 레포에서 끄기 (workflow.yaml은 남아요)
curl -fsSL https://raw.githubusercontent.com/kangraemin/ai-bouncer/main/get.sh | bash -s uninstall

# 전역 엔진, 훅, 스킬, bouncer 명령 제거
curl -fsSL https://raw.githubusercontent.com/kangraemin/ai-bouncer/main/get.sh | bash -s uninstall --global
```

## 동작 방식

```mermaid
flowchart TD
  A["/dev-bounce: 모드와 검사 고르기"] --> B["Claude가 지금 단계의 일을 해요"]
  B --> C["Claude가 끝내려 해요"]
  C --> D{"이 단계의 run 명령이 통과했나요?"}
  D -- "아니요" --> E["막고 출력의 마지막 부분을 보여줘요"] --> B
  D -- "예, 단계가 남음" --> F["막고 다음 단계의 할 일을 줘요"] --> B
  D -- "예, 마지막 단계" --> G["작업을 닫고 끝내게 해요"]
```

엔진은 `~/.claude/ai-bouncer`에 한 번만 설치되고, Claude Code 훅 네 개로 등록돼요. `workflow.yaml`이 없는 레포에서는 훅이 아무것도 강제하지 않아요.

## 눈여겨볼 점

**오래된 테스트 결과는 쳐주지 않아요.** `bouncer record test npm test`는 명령을 실행하고 출력과 종료 코드를 저장해요. `bouncer passed test`는 결과가 없거나, 종료 코드가 0이 아니거나, 이번 작업을 시작하기 전에 만들어졌거나, 그 뒤에 바뀐 파일보다 오래됐으면 실패해요. 그래서 코드를 다시 고친 뒤에는 "아까 테스트가 통과했다"는 말로 넘어갈 수 없어요. 코드는 [`engine/bouncer.sh`](engine/bouncer.sh)에 있어요.

**검사는 훅 밖에서 돌려요.** 훅에는 시간 제한이 있고, 이번 변경이 어떤 E2E 테스트에 영향을 주는지 훅이 판단할 수도 없어요. 그래서 검사는 Claude가 단계 안에서 돌리고, 훅은 결과만 읽어요. `run`에 적은 명령은 모두 합쳐 1,700초 안에 끝나야 해요.

**놓아줄 때를 알아요.** 무조건 막는 훅은 모델을 끝없는 반복에 가둘 수 있어요. 같은 이유로 두 번 막혔고 그사이 도구를 하나도 쓰지 않았다면, 훅은 Claude가 끝내게 둬요. 연속으로 10번 막으면 어떻게 할지 사용자에게 물어보라고 Claude에게 알려요. [`hooks/stop.sh`](hooks/stop.sh)에 있어요.

**Claude가 파일 도구로 자기 관문을 고칠 수 없어요.** 작업 중에는 작업 상태, 워크플로우 설정, `.claude/settings.json`을 고치려는 시도를 거절해요. macOS는 `.AI-BOUNCER/`와 `.ai-bouncer/`를 같은 폴더로 열기 때문에, 심볼릭 링크를 따라가 보고 대소문자도 구분하지 않아요. 설정이나 상태를 읽을 수 없으면 통과시키지 않고 막아요. [`engine/lib/guard.py`](engine/lib/guard.py)와 [`hooks/pre-tool.sh`](hooks/pre-tool.sh)에 있어요.

**다음 단계는 미리 보여주지 않아요.** 작업을 시작할 때 Claude는 첫 단계만 봐요. 그래서 뒤의 일을 앞당겨 시작하지 않아요.

**세션을 다시 열거나 대화가 압축돼도 작업이 이어져요.** Claude Code가 세션을 다시 시작하거나 긴 대화를 줄이면, [세션 시작 훅](hooks/session-start.sh)이 지금 단계의 할 일을 Claude에게 다시 알려줘요.

**설정의 오타는 오류로 잡아요.** `bouncer check`는 모르는 키와 중복된 키를 무시하지 않고 거절해요. PyYAML이 없는 컴퓨터를 위해 작은 YAML 파서도 직접 갖고 있어요. [`engine/compile.py`](engine/compile.py)에 있어요.

## 설정

설정은 `.claude/ai-bouncer/workflow.yaml`에 있고, 이 파일은 커밋해요. [기본값](config/default.yaml) 위에 덧씌우는 방식이에요. `workflows`를 적으면 기본 모드 목록을 통째로 대신하고, `stages`는 이름이 같은 단계를 덮어써요.

| 기본 모드 | 단계 |
|---|---|
| `plan` | plan → implement → verify → finalize |
| `simple` | implement → verify → finalize |

기본 `verify`에는 고를 수 있는 검사가 두 개(테스트 실행, 변경 내용 리뷰) 있고, `finalize`는 Claude에게 커밋하고 푸시하라고 해요.

`choosable`은 누가 고를지 정해요. 파일의 최상위에 적으면 모드를 고르는 방식(`ask` 또는 `auto`, 기본 `ask`)이고, 단계 안에 적으면 그 단계의 검사를 고르는 방식이에요.

| 값 | 뜻 |
|---|---|
| `ask` | Claude가 사용자에게 물어봐요 |
| `auto` | Claude가 골라요 |
| `all` | 모든 항목을 넣어요 (단계의 기본값) |

아무것도 고르지 않은 단계는 건너뛰어요. 전체 형식은 [docs/SCHEMA.md](docs/SCHEMA.md)에 있어요.

| 변수 | 기본값 | 뜻 |
|---|---|---|
| `BOUNCER_MAX_CONTINUE` | 10 | 사용자에게 넘기기 전까지 연속으로 막는 횟수 |
| `BOUNCER_RUN_BUDGET` | 1700 | 한 단계의 `run` 명령에 쓰는 전체 시간(초) |

## 명령어

| 명령 | 하는 일 |
|---|---|
| `bouncer scan` | 현재 작업, 모드, 선택지 보기 |
| `bouncer start <mode> <slug> [--pick stage=id,…]` | 작업 시작 |
| `bouncer cancel` | 작업 취소 |
| `bouncer check` | `workflow.yaml` 검사 |
| `bouncer record <name> <command>` | 검사를 실행하고 결과 저장 |
| `bouncer passed <name>` | 그 결과가 최신이고 통과한 것이 아니면 실패 |
| `bouncer init [--defaults\|--decline]` | 레포에서 켜기, 기본값 쓰기, 쓰지 않기 |
| `bouncer setup` | 대화로 레포를 설정하는 안내 |

## 한계

- **기본 검사는 지시일 뿐이에요.** 기본값은 어떤 테스트 명령을 쓰는지 알 수 없어요. 직접 넣기 전까지 `verify`에는 `run`이 없어요.
- **셸 명령은 검사하지 않아요.** 모델이 셸에서 일부러 상태 파일이나 결과 파일을 쓰면 막지 못해요. 단계 건너뛰기와 오래된 결과를 막는 도구이지, 일부러 망가뜨리는 행동을 막는 도구는 아니에요.
- **`/dev-bounce`로 시작해야 해요.** 작업을 시작하기 전에는 아무것도 강제하지 않아요.
- **실행할 때 `jq`가 필요해요.** 없으면 훅이 아무 일도 하지 않고 끝나요.
- **안내 문구, 기본 프롬프트, 문서는 한국어예요.**

## 폴더 구조

```
engine/     bouncer 명령, YAML 컴파일러, 설정, 경로 보호
hooks/      session-start, pre-tool, stop, session-end
config/     기본 워크플로우와 프롬프트
skills/     /dev-bounce 스킬
examples/   workflow.yaml 예시
tests/      셸 테스트
```

테스트는 `bash tests/run-all.sh`로 돌려요. 임시 홈 폴더를 써요.

## 라이선스

[MIT](LICENSE)
