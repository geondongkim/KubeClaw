# KubeClaw 구현 계획서

> KubeClaw — Flask App + 커스텀 PostgreSQL(pgvector + PostGIS) + Redis 스택을 Kubernetes 위에서 안정적으로 운영하기 위한 실전형 배포 아키텍처 구현 계획

---

## 📌 프로젝트 개요

| 항목 | 내용 |
|---|---|
| 프로젝트명 | KubeClaw |
| 목적 | KubeClaw 앱 스택(Flask + 커스텀 PG + Redis)을 Kubernetes 환경에 Best Practice로 배포 |
| 베이스 이미지 | `postgis/postgis:16-3.4` + `postgresql-16-pgvector` (커스텀 빌드) |
| 앱 프레임워크 | Flask (Python 3.11, uv 패키지 매니저) |
| 패키징 도구 | Helm |

---

## 🗂️ 최종 디렉토리 구조

```
KubeClaw/
├── README.md
├── pyproject.toml              # uv 프로젝트 메타데이터
├── .github/
│   └── copilot-instructions.md # AI 어시스턴트 시스템 프롬프트 (Karpathy + Claude best practice)
├── docs/
│   └── implementation_plan.md  # 본 문서
├── docker/                     # (기존) 검증된 컨테이너 이미지 정의
│   ├── Dockerfile              # 커스텀 PostgreSQL (pgvector + PostGIS)
│   ├── Dockerfile.app          # Flask 앱 (multi-stage, uv 빌드)
│   ├── docker-compose.yml      # 로컬 개발용
│   └── init.sql                # DB 스키마 초기화
├── helm/
│   └── kubeclaw/               # Helm Chart (전체 스택 패키징)
│       ├── Chart.yaml
│       ├── values.yaml         # 모든 설정값 중앙 관리
│       └── templates/
│           ├── _helpers.tpl
│           ├── namespace.yaml
│           ├── db-secret.yaml          # DB 자격증명 (Secret)
│           ├── db-configmap.yaml       # DB 설정 (ConfigMap)
│           ├── db-statefulset.yaml     # PostgreSQL StatefulSet (핵심)
│           ├── db-service.yaml         # DB 내부 서비스
│           ├── redis-deployment.yaml   # Redis 캐시
│           ├── redis-service.yaml
│           ├── app-deployment.yaml     # Flask 앱 Deployment
│           ├── app-service.yaml        # 앱 외부 노출 서비스
│           └── backup-cronjob.yaml     # pg_dump 정기 백업
├── k8s/
│   ├── namespace.yaml          # 네임스페이스 정의
│   └── storage-class.yaml      # StorageClass (로컬/클라우드 SSD)
└── scripts/
    ├── push-image.sh           # 커스텀 DB 이미지 → 레지스트리 푸시
    └── deploy.sh               # Helm 배포 자동화
```

---

## 🏗️ 단계별 구현 계획

### Phase 1 — 이미지 빌드 & 레지스트리 등록
- [ ] 로컬에서 `docker/Dockerfile` 로 커스텀 PostgreSQL 이미지 빌드 검증
- [ ] `scripts/push-image.sh` 를 통해 레지스트리(Docker Hub / ECR / GCR)에 푸시
- [ ] `docker/Dockerfile.app` 으로 Flask 앱 이미지 빌드 및 푸시

### Phase 2 — Helm Chart 작성 (핵심)
- [ ] `helm/kubeclaw/Chart.yaml` — 차트 메타데이터 정의
- [ ] `helm/kubeclaw/values.yaml` — 이미지 태그, 리소스 제한, 비밀번호 등 중앙화
- [ ] `db-statefulset.yaml` — PVC 마운트(`/var/lib/postgresql/data`), 리소스 Quota 설정
- [ ] `db-secret.yaml` — DB 자격증명 (base64 인코딩, 평문 YAML 금지)
- [ ] `backup-cronjob.yaml` — 매일 새벽 2시 `pg_dump` 실행 CronJob

### Phase 3 — 클러스터 기반 환경 설정
- [ ] `k8s/namespace.yaml` — `kubeclaw` 네임스페이스 생성
- [ ] `k8s/storage-class.yaml` — 고성능 스토리지 클래스 설정

### Phase 4 — 배포 및 검증
- [ ] `scripts/deploy.sh` 로 `helm upgrade --install` 실행
- [ ] `kubectl get pods -n kubeclaw` 로 상태 확인
- [ ] DB HealthCheck 통과 후 앱 Pod 기동 순서 확인 (initContainer 활용)

---

## ⚠️ Best Practice 체크리스트

| 항목 | 내용 | 상태 |
|---|---|---|
| StatefulSet | DB는 반드시 StatefulSet + PVC 사용 | ✅ 계획됨 |
| ResourceQuota | DB/앱 모두 CPU/Memory limits 설정 | ✅ 계획됨 |
| Secret | 비밀번호·API 키 Secret 오브젝트 사용 | ✅ 계획됨 |
| HealthCheck | LivenessProbe / ReadinessProbe 설정 | ✅ 계획됨 |
| Backup | CronJob으로 pg_dump 정기 백업 | ✅ 계획됨 |
| 이미지 태그 | latest 사용 금지, semver 태그 사용 | ✅ 계획됨 |

---

## 📚 참고 레포지토리

| 목적 | 링크 |
|---|---|
| Helm 차트 구조 참고 | [serhanekicii/openclaw-helm](https://github.com/serhanekicii/openclaw-helm) |
| 커스텀 PG 운영 | [cloudnative-pg/cloudnative-pg](https://github.com/cloudnative-pg/cloudnative-pg) |
| MSA Best Practice | [open-telemetry/opentelemetry-demo](https://github.com/open-telemetry/opentelemetry-demo) |

---

## 📅 변경 이력

| 날짜 | 내용 |
|---|---|
| 2026-05-01 | 초기 계획서 작성, 디렉토리 구조 및 Helm 차트 뼈대 생성 || 2026-05-01 | realme_opic → kubeclaw 명칭 일괄 통일, .gitignore 보안 강화, GH public repo 발행 |
| 2026-05-01 | .github/copilot-instructions.md 추가 (Karpathy 스타일 LLM 코딩 가이드라인 + Claude best practice 반영) |