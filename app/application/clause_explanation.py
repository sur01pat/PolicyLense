"""Document-scoped, token-efficient clause explanation service.

The upload/extraction workflow should call ``store_clause`` once per extracted
clause.  The explain endpoint then calls ``explain`` with a document ID and a
clause ID; this service intentionally has no API for reading an entire policy.
"""

from __future__ import annotations

import sqlite3
from dataclasses import dataclass
from pathlib import Path
from typing import Protocol

from pydantic import BaseModel, ConfigDict, Field

from app.infrastructure.llm import LLMProvider, PolicyPromptBuilder


class DocumentNotFoundError(LookupError):
    """Raised when the caller cannot access an uploaded document."""


class ClauseNotFoundError(LookupError):
    """Raised when the requested clause is not part of the uploaded document."""


@dataclass(frozen=True, slots=True)
class StoredClause:
    document_id: str
    clause_id: str
    text: str
    page_number: int
    heading: str | None = None


class ClauseRepository(Protocol):
    """Persistence boundary for clauses extracted at upload time."""

    def store_clause(self, clause: StoredClause) -> None: ...

    def get_clause(self, *, document_id: str, clause_id: str) -> StoredClause: ...


class SqliteClauseRepository:
    """SQLite implementation suitable for a single-node deployment or local development.

    Production deployments can implement ``ClauseRepository`` with PostgreSQL;
    the document_id + clause_id composite primary key must remain intact.
    """

    def __init__(self, database_path: Path) -> None:
        self._database_path = database_path
        self._database_path.parent.mkdir(parents=True, exist_ok=True)
        self._initialize()

    def store_clause(self, clause: StoredClause) -> None:
        if not clause.document_id or not clause.clause_id or not clause.text.strip():
            raise ValueError("document_id, clause_id, and text are required")
        with self._connect() as connection:
            connection.execute(
                """
                INSERT INTO policy_clauses (document_id, clause_id, text, page_number, heading)
                VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(document_id, clause_id) DO UPDATE SET
                    text = excluded.text,
                    page_number = excluded.page_number,
                    heading = excluded.heading
                """,
                (clause.document_id, clause.clause_id, clause.text, clause.page_number, clause.heading),
            )

    def get_clause(self, *, document_id: str, clause_id: str) -> StoredClause:
        with self._connect() as connection:
            row = connection.execute(
                """
                SELECT document_id, clause_id, text, page_number, heading
                FROM policy_clauses
                WHERE document_id = ? AND clause_id = ?
                """,
                (document_id, clause_id),
            ).fetchone()
            if row is not None:
                return StoredClause(*row)

            document_exists = connection.execute(
                "SELECT 1 FROM policy_clauses WHERE document_id = ? LIMIT 1", (document_id,)
            ).fetchone()

        if document_exists is None:
            raise DocumentNotFoundError(f"Document '{document_id}' was not found")
        raise ClauseNotFoundError(f"Clause '{clause_id}' was not found in this document")

    def _initialize(self) -> None:
        with self._connect() as connection:
            connection.execute(
                """
                CREATE TABLE IF NOT EXISTS policy_clauses (
                    document_id TEXT NOT NULL,
                    clause_id TEXT NOT NULL,
                    text TEXT NOT NULL,
                    page_number INTEGER NOT NULL CHECK(page_number > 0),
                    heading TEXT,
                    PRIMARY KEY (document_id, clause_id)
                )
                """
            )

    def _connect(self) -> sqlite3.Connection:
        connection = sqlite3.connect(self._database_path)
        connection.row_factory = sqlite3.Row
        return connection


class ClauseExplanationContent(BaseModel):
    """The schema returned by the LLM; it deliberately excludes outside knowledge."""

    model_config = ConfigDict(extra="forbid")

    plain_language: str = Field(min_length=1, max_length=1_500)
    practical_effect: str = Field(min_length=1, max_length=1_000)
    conditions: list[str] = Field(default_factory=list, max_length=10)
    exceptions: list[str] = Field(default_factory=list, max_length=10)
    uncertainty: str | None = Field(default=None, max_length=750)
    cited_clause_ids: list[str] = Field(min_length=1, max_length=1)


class ClauseExplanationResponse(ClauseExplanationContent):
    document_id: str
    clause_id: str
    page_number: int = Field(gt=0)
    heading: str | None = None


class ClauseExplanationService:
    """Explains exactly one stored clause with a bounded LLM input payload."""

    def __init__(
        self,
        *,
        repository: ClauseRepository,
        llm_provider: LLMProvider,
        max_clause_characters: int = 12_000,
    ) -> None:
        if max_clause_characters < 500:
            raise ValueError("max_clause_characters must be at least 500")
        self._repository = repository
        self._llm_provider = llm_provider
        self._max_clause_characters = max_clause_characters
        self._prompt_builder = PolicyPromptBuilder()

    async def explain(self, *, document_id: str, clause_id: str) -> ClauseExplanationResponse:
        """Retrieve and send only the selected clause; never policy-level text."""
        clause = self._repository.get_clause(document_id=document_id, clause_id=clause_id)
        clause_text = _within_budget(clause.text, self._max_clause_characters)
        messages = self._prompt_builder.build_clause_explanation_prompt(
            clause_id=clause.clause_id,
            clause_text=clause_text,
            surrounding_context="",
            response_schema=ClauseExplanationContent.model_json_schema(),
        )
        explanation = await self._llm_provider.complete_structured(
            messages=messages,
            response_model=ClauseExplanationContent,
            temperature=1,
        )
        if explanation.cited_clause_ids != [clause_id]:
            raise ValueError("LLM response cited a clause other than the selected clause")

        return ClauseExplanationResponse(
            document_id=clause.document_id,
            clause_id=clause.clause_id,
            page_number=clause.page_number,
            heading=clause.heading,
            **explanation.model_dump(),
        )


def _within_budget(text: str, max_characters: int) -> str:
    """Apply a deterministic ~3K token ceiling without sending other clauses."""
    normalized = " ".join(text.split())
    if len(normalized) <= max_characters:
        return normalized
    # Preserve both the operative start and qualifications commonly found at the end.
    first_part_size = max_characters * 2 // 3
    last_part_size = max_characters - first_part_size
    return (
        f"{normalized[:first_part_size]}\n[Selected clause shortened for token budget]\n"
        f"{normalized[-last_part_size:]}"
    )
