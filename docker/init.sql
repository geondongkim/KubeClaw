-- =============================================================================
-- KubeClaw: Database Schema Initialization
-- PostgreSQL 16 + pgvector (HNSW 인덱스) + PostGIS
-- 요구 버전: pgvector >= 0.5.0 (HNSW 지원)
--
-- 이 파일은 Docker Compose 초기 실행 시 자동으로 적용됩니다.
-- (볼륨에 기존 데이터가 있으면 실행되지 않습니다 — 새 볼륨에서만 실행)
-- 재실행이 필요할 경우: docker-compose down -v && docker-compose up -d
-- =============================================================================

-- 1. pgvector 익스텐션 활성화
CREATE EXTENSION IF NOT EXISTS vector;

-- =============================================================================
-- TABLE 1: users
-- Multi-tenant 루트 테이블. 모든 user_background_facts 와 logs 의 FK 기준.
-- =============================================================================
CREATE TABLE IF NOT EXISTS users (
    user_id       VARCHAR(50)  PRIMARY KEY,
    email         VARCHAR(255) UNIQUE NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    created_at    TIMESTAMPTZ  DEFAULT NOW()
);

-- =============================================================================
-- TABLE 2: user_background_facts
-- 사용자별 개인 배경지식(Fact) 데이터.
--
-- fact_vector : OpenAI text-embedding-3-small (1536차원) — pgvector 검색용
-- fts_vector  : PostgreSQL GENERATED 컬럼 — Full-Text Search 용
--               'simple' 딕셔너리 사용 (한국어/영어 혼용 데이터에 적합)
-- PRIMARY KEY : (fact_id, user_id) 복합키 — 사용자별 독립 fact_id 공간 허용
-- =============================================================================
CREATE TABLE IF NOT EXISTS user_background_facts (
    fact_id          VARCHAR(10)  NOT NULL,
    user_id          VARCHAR(50)  NOT NULL
                         REFERENCES users(user_id) ON DELETE CASCADE,
    part_category    VARCHAR(100),
    question_topic   VARCHAR(255),
    my_actual_answer TEXT,
    search_keywords  TEXT,
    metadata         JSONB DEFAULT '{}'::jsonb,
    fact_vector      vector(1536),
    fts_vector       tsvector GENERATED ALWAYS AS (
                         to_tsvector('simple',
                             COALESCE(question_topic,    '') || ' ' ||
                             COALESCE(my_actual_answer,  '') || ' ' ||
                             COALESCE(search_keywords,   '')
                         )
                     ) STORED,
    PRIMARY KEY (fact_id, user_id)
);

-- HNSW 벡터 인덱스 (cosine 거리, 동적 삽입 성능 우수)
CREATE INDEX IF NOT EXISTS idx_ubf_hnsw
    ON user_background_facts
    USING hnsw (fact_vector vector_cosine_ops);

-- GIN 인덱스 for FTS
CREATE INDEX IF NOT EXISTS idx_ubf_fts
    ON user_background_facts
    USING GIN (fts_vector);

-- user_id 단독 인덱스 (사용자별 데이터 필터링 최적화)
CREATE INDEX IF NOT EXISTS idx_ubf_user_id
    ON user_background_facts (user_id);

-- 기존 DB 호환: metadata 컬럼이 없다면 추가
ALTER TABLE user_background_facts
    ADD COLUMN IF NOT EXISTS metadata JSONB DEFAULT '{}'::jsonb;

-- =============================================================================
-- TABLE 3: opic_question_templates
-- OPIc 기출 질문 프롬프트 + 답변 논리 전개 뼈대(answer_structure).
--
-- answer_structure : JSONB
--   예) {"step_1": "좋아하는 공원 소개", "step_2": "상세 묘사", "step_3": "특별한 이유"}
--
-- prompt_vector : opic_prompt 임베딩 → Phase 3 이중 검색에서
--                사용자 질문과 가장 유사한 템플릿을 찾는 데 사용
-- =============================================================================
CREATE TABLE IF NOT EXISTS opic_question_templates (
    template_id      VARCHAR(20)  PRIMARY KEY,
    category         VARCHAR(20)  NOT NULL,   -- 설문 / 돌발 / 롤플레이
    sub_category     VARCHAR(100),
    question_summary VARCHAR(255),
    opic_prompt      TEXT,
    answer_structure JSONB,
    prompt_vector    vector(1536)
);

-- HNSW 인덱스 for 템플릿 의미 검색
CREATE INDEX IF NOT EXISTS idx_oqt_hnsw
    ON opic_question_templates
    USING hnsw (prompt_vector vector_cosine_ops);

CREATE INDEX IF NOT EXISTS idx_oqt_category
    ON opic_question_templates (category);

-- =============================================================================
-- TABLE 4: opic_generation_logs
-- 생성된 OPIc 답변 이력 저장.
-- ① 훈련 품질 관리 및 피드백
-- ② DB-backed Conversation Memory:
--    load_memory_from_db(user_id) 가 최근 N개를 로드하여 LangChain 체인에 주입
--    → 세션 재시작 후에도 콤보 질문 문맥 유지
-- =============================================================================
CREATE TABLE IF NOT EXISTS opic_generation_logs (
    log_id             SERIAL       PRIMARY KEY,
    user_id            VARCHAR(50)  NOT NULL
                           REFERENCES users(user_id) ON DELETE CASCADE,
    opic_question      TEXT         NOT NULL,
    retrieved_fact_ids JSONB,        -- [{"fact_id": "F001", "score": 0.92}, ...]
    used_template_id   VARCHAR(20),  -- opic_question_templates.template_id FK (soft)
    generated_answer   TEXT,
    created_at         TIMESTAMPTZ  DEFAULT NOW()
);

-- 사용자별 최신 대화 기록 조회 최적화 (load_memory_from_db 쿼리)
CREATE INDEX IF NOT EXISTS idx_ogl_user_created
    ON opic_generation_logs (user_id, created_at DESC);

-- =============================================================================
-- TABLE 5: background_fact_templates
-- 200가지 배경지식 질문 마스터 테이블 (공유 레퍼런스, per-user 가 아님).
-- ingest.py 가 docs/ 마크다운을 파싱하여 INSERT.
-- api_tree 프롬프트 컨텍스트 주입에 사용 (PART_TOPICS dict 대체).
-- =============================================================================
CREATE TABLE IF NOT EXISTS background_fact_templates (
    bt_id           VARCHAR(10)  PRIMARY KEY,
    part_category   VARCHAR(100),
    question_topic  VARCHAR(255),
    sample_answer   TEXT,
    search_keywords TEXT
);

CREATE INDEX IF NOT EXISTS idx_bft_part_category
    ON background_fact_templates (part_category);

-- =============================================================================
-- TABLE 6: user_style_profiles
-- 사용자 영어 발화 스타일 프로필 — Dual RAG 에서 LLM 에 주입.
-- =============================================================================
CREATE TABLE IF NOT EXISTS user_style_profiles (
    user_id          VARCHAR(50)  PRIMARY KEY
                         REFERENCES users(user_id) ON DELETE CASCADE,
    gender           VARCHAR(10),
    birth_year       INTEGER,
    formality_level  VARCHAR(20)  DEFAULT 'casual',
    favorite_fillers TEXT,
    speaking_style   TEXT,
    created_at       TIMESTAMPTZ  DEFAULT NOW(),
    updated_at       TIMESTAMPTZ  DEFAULT NOW()
);

-- =============================================================================
-- TABLE 7: practice_feedback_logs
-- Track B (Ava 면접 연습) 사용자 답변 & AI 피드백 저장.
-- ai_feedback 컬럼: JSON 문자열 {"grammar":..., "flow":..., "ideal_snippet":..., "score":...}
-- =============================================================================
CREATE TABLE IF NOT EXISTS practice_feedback_logs (
    log_id        SERIAL       PRIMARY KEY,
    user_id       VARCHAR(50)  NOT NULL
                      REFERENCES users(user_id) ON DELETE CASCADE,
    opic_question TEXT         NOT NULL,
    user_answer   TEXT,
    ai_feedback   TEXT,
    created_at    TIMESTAMPTZ  DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_pfl_user_created
    ON practice_feedback_logs (user_id, created_at DESC);

-- =============================================================================
-- TABLE 1 ALTER: users — OPIc 등급 컬럼 추가
-- (Docker 신규 볼륨 초기화 시 적용. 기존 DB는 Alembic 또는 psql로 수동 ALTER 필요)
-- =============================================================================
ALTER TABLE users ADD COLUMN IF NOT EXISTS current_grade   VARCHAR(10);
ALTER TABLE users ADD COLUMN IF NOT EXISTS target_grade    VARCHAR(10);
ALTER TABLE users ADD COLUMN IF NOT EXISTS survey_choices  JSONB;

-- =============================================================================
-- TABLE 8: pre_generated_answers
-- 배경지식 설정 완료 후 백그라운드에서 사전 생성된 OPIc 스크립트 저장.
-- vocabulary_list JSONB: [{"word": ..., "meaning": ..., "example": ...}]
-- =============================================================================
CREATE TABLE IF NOT EXISTS pre_generated_answers (
    id               SERIAL        PRIMARY KEY,
    user_id          VARCHAR(50)   NOT NULL
                         REFERENCES users(user_id) ON DELETE CASCADE,
    template_id      VARCHAR(20)
                         REFERENCES opic_question_templates(template_id) ON DELETE SET NULL,
    generated_script TEXT,
    vocabulary_list  JSONB,
    is_reviewed      BOOLEAN       NOT NULL DEFAULT FALSE,
    created_at       TIMESTAMPTZ   DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_pga_user_id
    ON pre_generated_answers (user_id);
CREATE INDEX IF NOT EXISTS idx_pga_user_reviewed
    ON pre_generated_answers (user_id, is_reviewed);

-- =============================================================================
-- TABLE 14-17: mock exam
-- AI OPIc practice exam sessions, questions, answers, and unofficial evaluations.
-- =============================================================================
CREATE TABLE IF NOT EXISTS mock_exam_sessions (
    session_id             SERIAL       PRIMARY KEY,
    user_id                VARCHAR(50)  NOT NULL
                                REFERENCES users(user_id) ON DELETE CASCADE,
    difficulty_level       INTEGER      NOT NULL,
    status                 VARCHAR(20)  NOT NULL DEFAULT 'created',
    estimated_level        VARCHAR(10),
    overall_score          JSONB        DEFAULT '{}'::jsonb,
    started_at             TIMESTAMPTZ  DEFAULT NOW(),
    completed_at           TIMESTAMPTZ,
    total_duration_seconds INTEGER,
    created_at             TIMESTAMPTZ  DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_mock_exam_sessions_user_created
    ON mock_exam_sessions (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS mock_exam_questions (
    question_id   SERIAL       PRIMARY KEY,
    session_id    INTEGER      NOT NULL
                           REFERENCES mock_exam_sessions(session_id) ON DELETE CASCADE,
    order_index   INTEGER      NOT NULL,
    question_text TEXT         NOT NULL,
    question_type VARCHAR(40)  NOT NULL,
    topic         VARCHAR(120),
    source        VARCHAR(40)  NOT NULL DEFAULT 'generated',
    tts_metadata  JSONB        DEFAULT '{}'::jsonb,
    created_at    TIMESTAMPTZ  DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_mock_exam_questions_order
    ON mock_exam_questions (session_id, order_index);

CREATE TABLE IF NOT EXISTS mock_exam_answers (
    answer_id        SERIAL      PRIMARY KEY,
    session_id       INTEGER     NOT NULL
                              REFERENCES mock_exam_sessions(session_id) ON DELETE CASCADE,
    question_id      INTEGER     NOT NULL
                              REFERENCES mock_exam_questions(question_id) ON DELETE CASCADE,
    transcript       TEXT,
    audio_path       TEXT,
    duration_seconds INTEGER,
    word_count       INTEGER,
    wpm              INTEGER,
    started_at       TIMESTAMPTZ,
    ended_at         TIMESTAMPTZ DEFAULT NOW(),
    created_at       TIMESTAMPTZ DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_mock_exam_answers_question
    ON mock_exam_answers (session_id, question_id);

CREATE TABLE IF NOT EXISTS mock_exam_evaluations (
    evaluation_id      SERIAL      PRIMARY KEY,
    session_id         INTEGER     NOT NULL
                                REFERENCES mock_exam_sessions(session_id) ON DELETE CASCADE,
    question_id        INTEGER
                                REFERENCES mock_exam_questions(question_id) ON DELETE CASCADE,
    estimated_level    VARCHAR(10),
    grammar_feedback   TEXT,
    vocab_feedback     TEXT,
    fluency_feedback   TEXT,
    structure_feedback TEXT,
    improved_answer    TEXT,
    rubric             JSONB       DEFAULT '{}'::jsonb,
    created_at         TIMESTAMPTZ DEFAULT NOW()
);
