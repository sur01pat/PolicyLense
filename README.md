# PolicyLens

PolicyLens helps people understand health-insurance policies by uploading a PDF, extracting its clauses, generating a structured analysis, and explaining an individual clause in plain language.

## Architecture

- **FastAPI backend**: document upload, PDF text extraction, policy analysis, clause explanation, CORS, and typed error responses.
- **Document storage**: uploaded PDFs are stored under a generated `document_id`; extracted page clauses are indexed by `document_id` and `clause_id` in SQLite for local development.
- **LLM integration**: an OpenAI-compatible provider builds evidence-bound prompts, retries transient failures, requires JSON output, and validates responses with Pydantic.
- **Flutter client**: Material 3 upload and dashboard screens use responsive layouts and repository abstractions for API access.

## Design decisions

- Clause text is the core domain object: every explanation is linked to a document, page, and clause identifier.
- Clause explanation retrieves only the selected clause. It never resends the entire policy and applies a deterministic input budget.
- The API uses asynchronous upload and analysis boundaries so mobile interactions remain responsive.
- Pydantic schemas validate both API contracts and LLM output, preventing unstructured model text from reaching the client.
- LLM prompts require citations and prohibit unsupported claims outside supplied policy material.

## GPT-5.6 contribution

GPT-5.6 reasoning informed the clean boundaries between ingestion, persistence, analysis, and clause explanation. It also shaped the evidence-first approach: structured output, bounded context, citation validation, and graceful handling of transient provider failures.

## Codex contribution

Codex accelerated development by incrementally generating and validating focused modules: dependency configuration, LLM integration, clause storage, FastAPI endpoints, and responsive Flutter screens. This kept the implementation reviewable and aligned with the one-file/screen-at-a-time workflow.

## Bugs fixed and refactoring

- Replaced brittle regular-expression JSON decoding in Flutter with `jsonDecode`.
- Added upload size/type validation and safe cleanup for failed PDF processing.
- Added explicit error mappings for missing documents, missing clauses, invalid PDFs, and unavailable LLM providers.
- Kept LLM transport, prompt construction, response parsing, and application services separate for testability.

## Production improvements

Before production deployment, replace local SQLite and filesystem storage with PostgreSQL and encrypted object storage. Add authenticated user/tenant authorization, malware scanning, OCR for scanned PDFs, background job queues, secret management, observability, evaluation datasets, rate limiting, audit logs, and retention/deletion controls. Use managed LLM credentials and data-processing settings appropriate to applicable privacy and insurance regulations.
# PolicyLense
