#!/usr/bin/env bash
# bouncer setup — 이 레포의 workflow.yaml 을 사용자와 대화로 정하라는 안내를 낸다 (아무것도 쓰지 않는다).
# 레포에서 검사 명령을 찾아 추천 근거로 함께 보여 준다. 모델이 이 안내대로 묻고, 답을 받아 yaml 을 쓴다.

set -uo pipefail
_D="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$_D/lib/common.sh"

ROOT="$(cd "$(bouncer_project_root "$PWD")" && pwd -P)"
YAML="$(bouncer_workflow_yaml "$PWD")"
[ -f "$YAML" ] || { printf 'ai-bouncer: 이 레포에는 아직 설정이 없다 — 먼저 bouncer init\n' >&2; exit 1; }

# 안내를 냈으면 예약은 끝난 것이다. 세션 시작 때 다시 띄우지 않는다.
REG="$(bouncer_registry_dir)/setup-pending"
if [ -f "$REG" ]; then grep -vxF "$ROOT" "$REG" > "$REG.tmp"; mv "$REG.tmp" "$REG"; fi

# ── 레포에서 검사 명령 찾기 ──────────────────────────────────
found=()
add() { found+=("$1	$2	$3"); }   # id, 명령, 근거
cd "$ROOT" || exit 1
if [ -f package.json ] && command -v jq >/dev/null 2>&1; then
  pm="npm run"
  [ -f pnpm-lock.yaml ] && pm="pnpm"; [ -f yarn.lock ] && pm="yarn"; { [ -f bun.lockb ] || [ -f bun.lock ]; } && pm="bun run"
  for k in test lint typecheck type-check build e2e test:e2e; do
    jq -e --arg k "$k" '.scripts[$k]' package.json >/dev/null 2>&1 || continue
    id="${k//:/-}"; [ "$id" = type-check ] && id=typecheck; [ "$id" = test-e2e ] && id=e2e
    add "$id" "$pm $k" "package.json scripts.$k"
  done
fi
if [ -f Makefile ]; then
  for k in test lint check build; do
    grep -Eq "^$k:" Makefile && add "$k" "make $k" "Makefile"
  done
fi
if [ -f pyproject.toml ] || [ -f pytest.ini ] || [ -f setup.cfg ] || ls tests/test_*.py >/dev/null 2>&1; then
  { grep -qs pytest pyproject.toml pytest.ini setup.cfg requirements*.txt || ls tests/test_*.py >/dev/null 2>&1; } \
    && add test "pytest" "pytest 설정/tests"
  grep -qs ruff pyproject.toml && add lint "ruff check ." "pyproject.toml ruff"
fi
[ -f go.mod ]      && { add test "go test ./..." "go.mod"; add lint "go vet ./..." "go.mod"; }
[ -f Cargo.toml ]  && { add test "cargo test" "Cargo.toml"; add lint "cargo clippy -- -D warnings" "Cargo.toml"; }
[ -x gradlew ]     && add test "./gradlew test" "gradlew"
[ -f tests/run-all.sh ] && add test "bash tests/run-all.sh" "tests/run-all.sh"

HAS_STAGES=0; grep -Eq '^(workflows|stages):' "$YAML" && HAS_STAGES=1

cat <<EOF
[ai-bouncer setup] 이 레포($ROOT)의 워크플로우를 사용자와 대화로 정한다.
설정 파일: $YAML
EOF
[ "$HAS_STAGES" = 1 ] && printf '이미 단계 설정이 있다. 먼저 현재 내용을 보여 주고 바꿀 부분만 묻는다.\n'
printf '\n레포에서 찾은 검사 명령:\n'
if [ ${#found[@]} -eq 0 ]; then
  printf '  (찾지 못했다 — 무엇으로 테스트·린트·빌드하는지 사용자에게 묻는다)\n'
else
  printf '%s\n' "${found[@]}" | awk -F'\t' '!seen[$2]++ {printf "  - %-10s %-28s (근거: %s)\n", $1, $2, $3}'
fi
cat <<'EOF'

진행 순서
1. AskUserQuestion 한 번에 아래를 묻는다. 각 질문의 첫 선택지가 추천안이고, 라벨 끝에 "(Recommended)"를 붙인다.
   추천에는 왜 그런지 레포 근거를 한 줄 붙인다.
   ① 모드 구성
      - plan + simple (Recommended) — 큰 작업은 계획부터, 작은 작업은 바로
      - simple 만 — 계획 단계 없이
      - plan + simple + quick — quick 은 검증 항목을 AI 가 고른다
      - 기본값 그대로 — 고르면 `bouncer init --defaults` 하고 끝낸다
   ② 검증 항목 (multiSelect) — 위에서 찾은 명령을 항목으로 낸다. 1분 넘게 걸릴 것(e2e 등)은 그렇다고 적는다.
   ③ 고르는 방식 — 모드는 최상위 choosable, 검증 항목은 stages.verify.choosable 에 쓴다 (값은 ask / auto)
      - 모드도 검증 항목도 묻는다 (Recommended) — 작업을 시작할 때마다 사용자가 고른다
      - 모드는 AI 가, 검증 항목은 묻는다 — choosable: auto
      - 둘 다 AI 가 고른다 — choosable: auto, stages.verify.choosable: auto
      검증 항목을 모드마다 다르게 하려면 workflows.<모드>.choosable: {verify: auto}
   ④ 마무리
      - 커밋하고 push (Recommended) / 커밋만 / 마무리 단계 없음
2. 답이 애매하거나 사용자가 덧붙이면 이어서 묻는다. 정할 것이 다 정해질 때까지 주고받는다.
3. 정해지면 설정 파일을 쓴다. 엔진 기본값과 다른 것만 적는다.
   - 적지 않은 단계·prompt 는 엔진 기본값이 들어간다(기본 단계: plan, implement, verify, finalize).
   - 검사는 전부 stages.verify.items.<id> 로 둔다. stages.verify.run 에는 넣지 않는다 —
     거기 넣으면 고를 수 없고 매번 강제로 돈다. verify 는 choosable: all 로 두지 않는다.
     기본 항목 test·review 는 지울 수 없다. test 는 덮어쓰고, review 가 필요 없으면 고르지 않으면 된다.
   - 검사는 hook(run)에서 돌리지 않는다. 모델이 prompt 대로 `bouncer record <id> <명령>` 으로 직접 돌리고,
     run 은 `bouncer passed <id>` 로 결과(최신인지·exit 0 인지)만 본다. hook 에서 돌리면 시간 초과로 끊긴다.
     e2e 처럼 범위를 고를 수 있는 것은 **이번 수정에 영향받는 것만** 돌리게 적는다:
       e2e:
         label: e2e (영향받는 spec 만)
         prompt: "바꾼 화면에 영향을 주는 spec 만 골라 `bouncer record e2e npx playwright test <spec...>` 로 돌린다. 전체를 돌리지 않는다."
         run: bouncer passed e2e
   - "커밋만"이면 stages.finalize.prompt 를 바꾸고, "마무리 없음"이면 모드의 stages 에서 finalize 를 뺀다.

   예:
     workflows:
       plan:   {label: 계획을 세우고 승인받은 뒤 구현, stages: [plan, implement, verify, finalize]}
       simple: {label: 계획 없이 바로 구현, stages: [implement, verify, finalize]}
     stages:
       verify:
         choosable: ask
         items:
           test: {label: 유닛 테스트 (npm test), prompt: "`bouncer record test npm test` 로 돌린다.", run: bouncer passed test}
           lint: {label: 린트 (npm run lint), prompt: "`bouncer record lint npm run lint` 로 돌린다.", run: bouncer passed lint}
4. `bouncer check` 가 OK 인지 확인한다. 쓴 내용을 사용자에게 보여 주고, 커밋해야 한다고 알린다.

AskUserQuestion 을 쓸 수 없는 세션이면 묻지 말고 `bouncer init --defaults` 로 기본값을 쓴다.
EOF
