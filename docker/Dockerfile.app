# =============================================================================
# RealMe_OPIc — Flask App Container
# uv native 빌드: pyproject.toml 기반 의존성 레이어 캐싱
# =============================================================================

# ── Stage 1: 의존성 설치 ──────────────────────────────────────────────────
FROM python:3.11-slim AS builder

# uv 공식 바이너리 복사 (pip 없이 최고속 패키지 설치)
COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

ENV UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

# 의존성 파일만 먼저 복사 → 코드 변경 시 이 레이어 재사용
COPY pyproject.toml uv.lock* ./

# BuildKit 캐시 마운트로 uv 캐시 보존 (--no-dev: 개발 의존성 제외)
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen --no-dev --no-install-project

# 앱 소스 복사 후 프로젝트 자체도 설치
COPY . /app
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen --no-dev

# ── Stage 2: 실행 이미지 ─────────────────────────────────────────────────
FROM python:3.11-slim

# curl: 헬스체크용
RUN apt-get update \
    && apt-get install -y --no-install-recommends curl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# builder 스테이지에서 가상환경만 복사
COPY --from=builder /app/.venv /app/.venv
COPY --from=builder /app /app

# .venv/bin을 PATH 앞에 추가
ENV PATH="/app/.venv/bin:$PATH" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

EXPOSE 5000

HEALTHCHECK --interval=20s --timeout=5s --retries=5 \
  CMD curl -fsS http://127.0.0.1:5000/ || exit 1

# uv run을 통해 실행 (가상환경 활성화 불필요)
CMD ["python", "run.py"]
