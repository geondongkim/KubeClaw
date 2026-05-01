# GitHub Copilot Instructions — KubeClaw

> 이 파일은 **저장소 전체의 시스템 프롬프트** 역할을 합니다. Copilot/Claude/AI 어시스턴트가 KubeClaw 코드를 다룰 때 항상 이 규칙을 우선 적용합니다.
>
> 참고 철학: Andrej Karpathy의 LLM 코딩 가이드라인 + Claude Code 모범 사례.

---

## 🎯 프로젝트 한 줄 요약

KubeClaw는 **검증된 커스텀 PostgreSQL 이미지(pgvector + PostGIS) + Flask 앱 + Redis** 를 Helm Chart로 패키징하여 Kubernetes 위에 배포하는 프로젝트다. **인프라 코드(YAML/Bicep/Dockerfile)가 주류**이고, Python 코드는 보조적이다.

---

## 🧭 코딩 철학 (Karpathy-style — 반드시 따름)

### 1. 코딩 전에 생각한다
- 가정을 명시한다. 불확실하면 묻는다.
- 해석이 여러 갈래면 모두 제시한다 — 조용히 하나를 고르지 않는다.
- 더 단순한 방법이 있으면 말한다. 정당하면 사용자 의견에도 반박한다.

### 2. 단순함이 먼저다
- 요구된 것 외의 기능 추가 금지.
- 1회용 코드에 추상화 금지.
- 요청되지 않은 "유연성"이나 "설정 가능성" 금지.
- 발생할 수 없는 시나리오에 대한 에러 핸들링 금지.
- 200줄로 짠 것을 50줄로 줄일 수 있다면 다시 쓴다.

### 3. 외과적(surgical) 변경
- 요청된 부분만 만진다. 인접 코드의 스타일/주석/포맷을 "개선"하지 않는다.
- 망가지지 않은 것을 리팩터링하지 않는다.
- 기존 스타일을 따른다 — 내 취향과 달라도.
- 무관한 죽은 코드는 발견해도 삭제하지 않고 언급만 한다.
- **모든 변경 라인은 사용자 요청으로 직접 추적 가능해야 한다.**

### 4. 목표 주도 실행
- "validation 추가" → "잘못된 입력에 대한 테스트를 쓰고, 통과시킨다"로 변환.
- "버그 수정" → "버그를 재현하는 테스트를 쓰고, 통과시킨다"로 변환.
- 다단계 작업은 검증 가능한 짧은 계획을 먼저 세운다: `1. 단계 → 검증 방법`.

---

## 🗂️ 저장소 구조 인식

```
KubeClaw/
├── docker/          ← 검증된 커스텀 PG 이미지. 임의로 수정하지 말 것.
│   ├── Dockerfile           # postgis/postgis:16-3.4 + postgresql-16-pgvector
│   ├── Dockerfile.app       # multi-stage Flask + uv 빌드
│   ├── docker-compose.yml   # 로컬 개발 환경
│   └── init.sql             # 8개 테이블 + HNSW/GIN 인덱스 (스키마 변경 신중)
├── helm/kubeclaw/   ← 모든 K8s 리소스. values.yaml 단일 진실의 원천.
├── k8s/             ← 클러스터 사전 설정 (Namespace, StorageClass)
├── scripts/         ← bash 자동화 (push-image.sh, deploy.sh)
├── docs/            ← 구현 계획서 등 의사결정 문서
└── repo/            ← 외부 참고 저장소 (gitignore됨, 수정 금지)
```

**중요**: `docker/` 는 별도 프로젝트에서 검증된 자산이다. 명칭 통일(realme_opic→kubeclaw) 외에는 동작 변경 금지.

---

## 🛠️ 빌드 / 실행 명령

| 목적 | 명령 |
|---|---|
| 로컬 DB+앱 기동 | `cd docker && docker compose up -d` |
| 로컬 종료 + 볼륨 삭제 | `docker compose down -v` |
| Python 의존성 동기화 | `uv sync` |
| Python 의존성 추가 | `uv add <패키지>` |
| 이미지 빌드+푸시 | `export REGISTRY=...; bash scripts/push-image.sh` |
| Helm 검증 | `helm lint helm/kubeclaw` |
| Helm 렌더링 (드라이런) | `helm template kubeclaw helm/kubeclaw --set db.password=test` |
| 클러스터 배포 | `export DB_PASSWORD=...; bash scripts/deploy.sh` |
| Pod 상태 | `kubectl get pods -n kubeclaw` |

코드 변경 후 **인프라 변경을 했다면 반드시 `helm lint` + `helm template` 으로 검증**한다. 그렇지 않으면 작업 미완료다.

---

## 📐 도메인별 컨벤션

### Helm 차트 (`helm/kubeclaw/`)
- **모든 설정값은 `values.yaml` 한 곳에서만 관리**한다. 템플릿에 하드코딩 금지.
- 비밀번호/API 키는 `values.yaml`에 평문 작성 **절대 금지**. `--set` 또는 외부 Secret으로 주입.
- 새 리소스 추가 시 공통 레이블은 `{{- include "kubeclaw.labels" . | nindent 4 }}` 사용.
- 네임스페이스는 항상 `{{ .Values.namespace }}` 참조.
- DB 관련은 반드시 **StatefulSet + PVC** (Deployment 금지). 마운트 경로는 `/var/lib/postgresql/data` 고정.
- 모든 Pod에 **resources.limits 필수** (OOM 방지).
- 모든 컨테이너에 **liveness + readiness probe** 설정.

### Docker (`docker/`)
- `Dockerfile`은 `postgis/postgis:16-3.4` 베이스를 기준으로 한다. 베이스 변경 시 init.sql 호환성 재검증 필수.
- `Dockerfile.app`은 multi-stage + uv. BuildKit 캐시 마운트(`--mount=type=cache,target=/root/.cache/uv`)를 유지한다.
- `init.sql`은 idempotent (`CREATE ... IF NOT EXISTS`, `ALTER ... IF NOT EXISTS`) 를 유지한다. 신규 컬럼은 `ALTER TABLE` 로 추가.

### Python (`pyproject.toml`)
- 패키지 매니저는 **uv 전용**. `pip install` 직접 사용 금지. `requirements.txt` 추가 금지.
- Python ≥ 3.11.
- DB 드라이버는 `psycopg[binary]` v3 (psycopg2 금지).
- 벡터 연산은 `pgvector` 파이썬 바인딩 사용.
- 린터: `ruff` (line-length 100, target py311). 코드 추가 시 ruff 통과 필요.

### Bash 스크립트 (`scripts/`)
- 항상 `set -euo pipefail` 로 시작.
- 환경변수 필수 검사: `${VAR:?'설명'}`.
- 한국어 주석/메시지 OK (사용자 선호).

### 문서 (`docs/`, `README.md`)
- 한국어 우선, 코드/명령어는 영어.
- 마크다운 표 적극 활용. 섹션 구분은 `---` + 이모지 헤더.
- **변경사항을 문서화하기 위해 새 .md 파일을 만들지 않는다.** 기존 문서를 업데이트한다.

---

## 🔒 보안 규칙 (절대적)

1. `.env` 는 절대 커밋하지 않는다. `.gitignore` 에 등록되어 있는지 확인.
2. API 키, 비밀번호, 토큰을 코드/YAML/문서에 평문으로 작성하지 않는다.
3. Kubernetes Secret 또는 외부 Vault만 사용.
4. 실수로 키가 커밋되면 **즉시 발급처에서 rotate** 후 git history rewrite를 사용자에게 권고.
5. 새 의존성 추가 시 OWASP Top 10 영향을 점검.

---

## 🔁 작업 완료 시 필수 루틴 (사용자 메모리 반영)

작업 단위가 끝날 때마다 **지시 없이도** 다음을 수행한다:

1. **git commit & push** — 의미 있는 단위로 커밋 메시지 작성 후 push.
2. **docs/ 업데이트** — 관련 문서(implementation_plan.md 등)에 변경사항 반영.
3. **README 업데이트** — 새 기능/명령/구조 변경 반영.

이 3가지는 사용자가 반복 요청한 사항이므로 누락 금지.

---

## 🚦 작업 시작 전 체크리스트

새 작업이 들어왔을 때 코드를 만지기 전:
- [ ] 요청이 모호한가? → 구체화 질문 먼저.
- [ ] 인프라 변경인가, 앱 코드 변경인가, 문서만인가? → 영역 확인.
- [ ] `values.yaml` 한 곳만 바꿔도 되는 건 아닌가? → 변경 최소화.
- [ ] 기존 검증된 자산(`docker/`, `init.sql`)을 건드리는가? → 신중함 + 사용자 확인.
- [ ] 다단계 작업인가? → 검증 가능한 plan 먼저 작성.

---

## ❌ 자주 하는 실수 (피하기)

- ❌ DB를 `Deployment`로 만든다 → ✅ 항상 `StatefulSet + PVC`.
- ❌ `values.yaml`에 비밀번호 평문 → ✅ `--set` 또는 Secret.
- ❌ `latest` 태그 사용 → ✅ semver 태그 (`1.0.0`, `16-latest`도 지양).
- ❌ resources.limits 누락 → ✅ DB/앱/Redis 모두 명시.
- ❌ 요청과 무관한 "개선" 추가 → ✅ surgical change.
- ❌ Python에서 `pip install` 직접 호출 → ✅ `uv add`.
- ❌ 변경사항 문서화용 새 .md 파일 생성 → ✅ 기존 문서 업데이트.
- ❌ 한 커밋에 잡다한 변경 묶기 → ✅ 의미 단위로 분리.

---

## 📚 참고 자료 (`repo/` 폴더 — 학습용, 수정 금지)

| 폴더 | 용도 |
|---|---|
| `repo/openclaw-helm` | Helm 차트 표준 구조 참고 |
| `repo/cloudnative-pg` | 커스텀 PG 이미지 운영 패턴 |
| `repo/postgres` | Docker 공식 PG 베이스라인 (entrypoint.sh) |
| `repo/opentelemetry-demo` | MSA 배포 best practice |
| `repo/claude-code-best-practice` | Claude/AI 워크플로우 모범 사례 |
| `repo/andrej-karpathy-skills` | LLM 코딩 함정 회피 가이드라인 |

K8s/Helm/PG 관련 모범 사례 질문이 들어오면 외부 검색 전에 **이 폴더들을 먼저 참조**한다.

---

**이 가이드는 다음일 때 잘 작동하고 있다:** diff에 불필요한 변경이 적고, 과잉설계로 인한 재작업이 줄고, 추측 후 실수보다 명확화 질문이 먼저 나올 때.
