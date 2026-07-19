"""PolicyLens FastAPI application.

Set POLICYLENS_LLM_API_KEY and POLICYLENS_LLM_MODEL before enabling AI analysis.
The local SQLite/file storage adapter is suitable for development; replace both
with managed object storage and PostgreSQL before a multi-instance deployment.
"""

from __future__ import annotations

import os
from dotenv import load_dotenv

load_dotenv()
import uuid
from contextlib import asynccontextmanager
from pathlib import Path
from xml.parsers.expat import model

from fastapi import FastAPI, File, HTTPException, Request, UploadFile, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict, Field
from pypdf import PdfReader

from app.application.clause_explanation import (
    ClauseExplanationResponse,
    ClauseExplanationService,
    ClauseNotFoundError,
    DocumentNotFoundError,
    SqliteClauseRepository,
    StoredClause,
)
from app.infrastructure.llm import LLMError, LLMProvider, LLMSettings, PolicyPromptBuilder


MAX_UPLOAD_BYTES = 25 * 1024 * 1024
MAX_PDF_PAGES = 250
DATA_DIRECTORY = Path(os.getenv("POLICYLENS_DATA_DIR", "data"))
DOCUMENT_DIRECTORY = DATA_DIRECTORY / "documents"
DATABASE_PATH = DATA_DIRECTORY / "policylens.db"


class UploadResponse(BaseModel):
    document_id: str
    status: str = "uploaded"
    clause_count: int = Field(ge=1)


class AnalyzeRequest(BaseModel):
    document_id: str = Field(min_length=1, max_length=100)


class AnalysisResponse(BaseModel):
    model_config = ConfigDict(extra="forbid")

    document_id: str
    summary: str = Field(min_length=1, max_length=2_000)
    strengths: list[AnalysisFinding] = Field(default_factory=list, max_length=5)
    risks: list[AnalysisFinding] = Field(default_factory=list, max_length=5)
    questions: list[str] = Field(default_factory=list, max_length=5)


class AnalysisFinding(BaseModel):
    model_config = ConfigDict(extra="forbid")

    title: str = Field(min_length=1, max_length=200)
    summary: str = Field(min_length=1, max_length=800)
    cited_clause_ids: list[str] = Field(min_length=1, max_length=3)


class _AnalysisContent(BaseModel):
    model_config = ConfigDict(extra="forbid")

    summary: str = Field(min_length=1, max_length=2_000)
    strengths: list[AnalysisFinding] = Field(default_factory=list, max_length=8)
    risks: list[AnalysisFinding] = Field(default_factory=list, max_length=8)
    questions: list[str] = Field(default_factory=list, max_length=8)


class ExplainClauseRequest(BaseModel):
    document_id: str = Field(min_length=1, max_length=100)
    clause_id: str = Field(min_length=1, max_length=100)


class PolicyRepository(SqliteClauseRepository):
    """Adds document-scoped retrieval required only for the initial analysis."""

    def list_clauses(self, document_id: str) -> list[StoredClause]:
        with self._connect() as connection:
            rows = connection.execute(
                """
                SELECT document_id, clause_id, text, page_number, heading
                FROM policy_clauses WHERE document_id = ? ORDER BY page_number, clause_id
                """,
                (document_id,),
            ).fetchall()
        if not rows:
            raise DocumentNotFoundError(f"Document '{document_id}' was not found")
        return [StoredClause(*row) for row in rows]


def _llm_provider() -> LLMProvider:
    api_key = os.getenv("POLICYLENS_LLM_API_KEY")
    model = os.getenv("POLICYLENS_LLM_MODEL")
    print("API KEY:", repr(api_key))
    print("MODEL:", repr(model))
    if not api_key or not model:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="AI analysis is not configured.",
        )
    return LLMProvider(
        LLMSettings(
            api_key=api_key,
            model=model,
            base_url=os.getenv("POLICYLENS_LLM_BASE_URL", "https://api.openai.com/v1"),
        )
    )


@asynccontextmanager
async def _lifespan(_: FastAPI):
    DOCUMENT_DIRECTORY.mkdir(parents=True, exist_ok=True)
    yield


app = FastAPI(title="PolicyLens API", version="0.1.0", lifespan=_lifespan)
app.add_middleware(
    CORSMiddleware,
    allow_origins=os.getenv("POLICYLENS_CORS_ORIGINS", "http://localhost:3000").split(","),
    allow_credentials=True,
    allow_methods=["POST"],
    allow_headers=["Content-Type", "Authorization"],
)
_repository = PolicyRepository(DATABASE_PATH)


@app.exception_handler(DocumentNotFoundError)
@app.exception_handler(ClauseNotFoundError)
async def _not_found_handler(_: Request, error: LookupError) -> JSONResponse:
    return JSONResponse(status_code=404, content={"detail": str(error)})


# @app.exception_handler(LLMError)
# async def _llm_error_handler(_: Request, __: LLMError) -> JSONResponse:
#     # Do not leak model/provider details to a mobile client.
#     return JSONResponse(status_code=502, content={"detail": "AI analysis is temporarily unavailable."})
@app.exception_handler(LLMError)
async def _llm_error_handler(_: Request, error: LLMError):
    import traceback
    traceback.print_exc()

    return JSONResponse(
        status_code=502,
        content={"detail": str(error)},
    )
@app.post("/documents", response_model=UploadResponse, status_code=status.HTTP_201_CREATED)
async def upload_document(file: UploadFile = File(...)) -> UploadResponse:
    # ------------------------------------------------------------------
    # Debug information
    # ------------------------------------------------------------------
    print("=" * 60)
    print("Incoming Upload")
    print(f"Filename     : {file.filename}")
    print(f"Content-Type : {file.content_type}")
    print("=" * 60)

    # Flutter/iOS sometimes sends application/octet-stream instead of application/pdf
    allowed_content_types = {
        "application/pdf",
        "application/x-pdf",
        "application/octet-stream",
    }

    filename = (file.filename or "").lower()

    if (
        file.content_type not in allowed_content_types
        and not filename.endswith(".pdf")
    ):
        raise HTTPException(
            status_code=415,
            detail=(
                "Only PDF documents are supported. "
                f"Received Content-Type: {file.content_type}"
            ),
        )

    document_id = str(uuid.uuid4())
    destination = DOCUMENT_DIRECTORY / f"{document_id}.pdf"

    try:
        bytes_written = await _save_upload(file, destination)

        if bytes_written == 0:
            raise HTTPException(
                status_code=400,
                detail="The uploaded PDF is empty.",
            )

        if bytes_written > MAX_UPLOAD_BYTES:
            raise HTTPException(
                status_code=413,
                detail="PDF must be 25 MB or smaller.",
            )

        clauses = _extract_page_clauses(document_id, destination)

        if not clauses:
            raise HTTPException(
                status_code=422,
                detail="No readable text was found in this PDF.",
            )

        for clause in clauses:
            _repository.store_clause(clause)

        return UploadResponse(
            document_id=document_id,
            clause_count=len(clauses),
        )

    except HTTPException:
        destination.unlink(missing_ok=True)
        raise

    except Exception as error:
        import traceback

        traceback.print_exc()

        destination.unlink(missing_ok=True)

        raise HTTPException(
            status_code=422,
            detail=f"The PDF could not be processed. {type(error).__name__}: {error}",
        ) from error

    finally:
        await file.close()
# @app.post("/documents", response_model=UploadResponse, status_code=status.HTTP_201_CREATED)
# async def upload_document(file: UploadFile = File(...)) -> UploadResponse:
#     if file.content_type not in {"application/pdf", "application/x-pdf"}:
#         raise HTTPException(status_code=415, detail="Only PDF documents are supported.")

#     document_id = str(uuid.uuid4())
#     destination = DOCUMENT_DIRECTORY / f"{document_id}.pdf"
#     try:
#         bytes_written = await _save_upload(file, destination)
#         if bytes_written == 0:
#             raise HTTPException(status_code=400, detail="The uploaded PDF is empty.")
#         if bytes_written > MAX_UPLOAD_BYTES:
#             raise HTTPException(status_code=413, detail="PDF must be 25 MB or smaller.")
#         clauses = _extract_page_clauses(document_id, destination)
#         if not clauses:
#             raise HTTPException(status_code=422, detail="No readable text was found in this PDF.")
#         for clause in clauses:
#             _repository.store_clause(clause)
#         return UploadResponse(document_id=document_id, clause_count=len(clauses))
#     except HTTPException:
#         destination.unlink(missing_ok=True)
#         raise
#     except Exception as error:
#         destination.unlink(missing_ok=True)
#         raise HTTPException(status_code=422, detail="The PDF could not be processed.") from error
#     finally:
#         await file.close()


@app.post("/analyze", response_model=AnalysisResponse)
async def analyze_policy(request: AnalyzeRequest) -> AnalysisResponse:
    clauses = _repository.list_clauses(request.document_id)
    # Analysis uses compact, labelled excerpts. Clause explanation never uses this path.
    evidence = _analysis_evidence(clauses)
    messages = PolicyPromptBuilder().build_analysis_prompt(
        policy_id=request.document_id,
        policy_text=evidence,
        response_schema=_AnalysisContent.model_json_schema(),
    )
    analysis = await _llm_provider().complete_structured(
        messages=messages,
        response_model=_AnalysisContent,
        temperature=1,
    )
    valid_clause_ids = {clause.clause_id for clause in clauses}
    if any(
        not set(finding.cited_clause_ids).issubset(valid_clause_ids)
        for finding in [*analysis.strengths, *analysis.risks]
    ):
        raise HTTPException(status_code=502, detail="AI analysis returned invalid citations.")
    return AnalysisResponse(document_id=request.document_id, **analysis.model_dump())


@app.post("/explain-clause", response_model=ClauseExplanationResponse)
async def explain_clause(request: ExplainClauseRequest) -> ClauseExplanationResponse:
    service = ClauseExplanationService(repository=_repository, llm_provider=_llm_provider())
    return await service.explain(document_id=request.document_id, clause_id=request.clause_id)


async def _save_upload(file: UploadFile, destination: Path) -> int:
    bytes_written = 0
    with destination.open("wb") as target:
        while chunk := await file.read(1024 * 1024):
            bytes_written += len(chunk)
            if bytes_written > MAX_UPLOAD_BYTES:
                break
            target.write(chunk)
    return bytes_written


def _extract_page_clauses(document_id: str, path: Path) -> list[StoredClause]:
    reader = PdfReader(path)
    if reader.is_encrypted:
        raise HTTPException(status_code=422, detail="Password-protected PDFs are not supported.")
    if len(reader.pages) > MAX_PDF_PAGES:
        raise HTTPException(status_code=413, detail="PDF contains too many pages.")
    clauses: list[StoredClause] = []
    for page_number, page in enumerate(reader.pages, start=1):
        text = (page.extract_text() or "").strip()
        if text:
            clauses.append(
                StoredClause(
                    document_id=document_id,
                    clause_id=f"page-{page_number}",
                    text=text,
                    page_number=page_number,
                    heading=f"Page {page_number}",
                )
            )
    return clauses


def _analysis_evidence(clauses: list[StoredClause], max_characters: int = 48_000) -> str:
    """Bound initial-analysis cost while retaining source identifiers for citations."""
    excerpts: list[str] = []
    used = 0
    for clause in clauses:
        remaining = max_characters - used
        if remaining <= 0:
            break
        excerpt = clause.text[:remaining]
        labelled_excerpt = f"[CLAUSE {clause.clause_id}, PAGE {clause.page_number}]\n{excerpt}"
        excerpts.append(labelled_excerpt)
        used += len(labelled_excerpt)
    return "\n\n".join(excerpts)
