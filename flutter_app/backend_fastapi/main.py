import json
import os
from datetime import date
from typing import Any, Dict, List, Literal, Optional

import firebase_admin
from firebase_admin import auth as fb_auth
from fastapi import Depends, FastAPI, Header, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from google import genai
from google.genai import types
from pydantic import BaseModel, Field

if not firebase_admin._apps:
    project_id = os.environ.get("FIREBASE_PROJECT_ID", "accounting-4a3a1")
    firebase_admin.initialize_app(options={"projectId": project_id})


def get_ai_client() -> genai.Client:
    api_key = os.environ.get("GEMINI_API_KEY")
    if not api_key:
        raise HTTPException(status_code=500, detail="GEMINI_API_KEY is not configured.")
    return genai.Client(api_key=api_key)


async def verify_firebase_user(authorization: str = Header(...)) -> str:
    if not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Missing Bearer token")
    token = authorization.split(" ", 1)[1].strip()
    try:
        decoded = fb_auth.verify_id_token(token)
        return decoded["uid"]
    except Exception as exc:
        raise HTTPException(status_code=401, detail="Invalid Firebase ID token") from exc


app = FastAPI(title="LedgerFlow FastAPI", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)


class LedgerRef(BaseModel):
    id: str
    name: str
    currency: str


class CategoryRef(BaseModel):
    id: str
    ledgerId: str
    type: Literal["expense", "income"]
    name: str


class ParseTransactionRequest(BaseModel):
    text: str = Field(..., min_length=1, max_length=300)
    today: Optional[str] = None
    ledgers: List[LedgerRef] = Field(default_factory=list)
    categories: List[CategoryRef] = Field(default_factory=list)


class ParsedTransactionResponse(BaseModel):
    ledgerId: str
    type: Literal["expense", "income"]
    currency: Literal["CNY", "USD"] = "CNY"
    categoryId: str
    categoryName: str
    amount: float
    occurredAt: str
    note: str
    reason: str


class ReportInsightRequest(BaseModel):
    ledgerName: str
    currency: str
    periodLabel: str
    totalIncome: float
    totalExpense: float
    netBalance: float
    topExpenseCategories: List[Dict[str, Any]] = Field(default_factory=list)
    topIncomeCategories: List[Dict[str, Any]] = Field(default_factory=list)
    trendSeries: List[Dict[str, Any]] = Field(default_factory=list)


class ReportInsightResponse(BaseModel):
    summary: str
    highlights: List[str]
    suggestion: str


@app.get("/health")
def health() -> Dict[str, Any]:
    return {"ok": True, "service": "ledgerflow-fastapi"}


@app.post("/v1/ai/parse-transaction")
def parse_transaction(
    payload: ParseTransactionRequest,
    _uid: str = Depends(verify_firebase_user),
) -> Dict[str, Any]:
    safe_today = payload.today or date.today().isoformat()
    prompt = "\n".join(
        [
            f"你是一个专业的中文个人记账解析助手。今天日期是 {safe_today}。",
            f'用户输入的记账文本是: "{payload.text.strip()}"',
            f"用户的账本列表 (JSON): {json.dumps([l.model_dump() for l in payload.ledgers], ensure_ascii=False)}",
            f"用户的细分名目列表 (JSON): {json.dumps([c.model_dump() for c in payload.categories], ensure_ascii=False)}",
            '请提取出最匹配的 ledgerId、收支类型 type ("expense" 或 "income")、币种 currency ("CNY" 或 "USD"，如出现美元/美金/刀/$/USD 则为 "USD"，否则默认 "CNY")、categoryId、categoryName、正数金额 amount、日期 occurredAt (YYYY-MM-DD)、简短备注 note，以及匹配说明 reason。',
        ]
    )

    ai_client = get_ai_client()
    resp = ai_client.models.generate_content(
        model="gemini-4-hydrogen",
        contents=prompt,
        config=types.GenerateContentConfig(
            response_mime_type="application/json",
            response_schema=ParsedTransactionResponse,
        ),
    )
    parsed = ParsedTransactionResponse.model_validate_json(resp.text)
    return {"ok": True, "parsed": parsed.model_dump()}


@app.post("/v1/ai/report-insight")
def report_insight(
    payload: ReportInsightRequest,
    _uid: str = Depends(verify_firebase_user),
) -> Dict[str, Any]:
    prompt = "\n".join(
        [
            "你是一位务实克制的个人财务分析师。请严格基于以下真实记账聚合数据，用简洁中文给出分析报告：",
            f"账本范围: {payload.ledgerName}",
            f"币种: {payload.currency}",
            f"统计周期: {payload.periodLabel}",
            f"总收入: {payload.totalIncome}",
            f"总支出: {payload.totalExpense}",
            f"净结余: {payload.netBalance}",
            f"主要支出细分名目: {json.dumps(payload.topExpenseCategories, ensure_ascii=False)}",
            f"主要收入细分名目: {json.dumps(payload.topIncomeCategories, ensure_ascii=False)}",
            f"周期收支趋势序列: {json.dumps(payload.trendSeries, ensure_ascii=False)}",
        ]
    )

    ai_client = get_ai_client()
    resp = ai_client.models.generate_content(
        model="gemini-4-hydrogen",
        contents=prompt,
        config=types.GenerateContentConfig(
            response_mime_type="application/json",
            response_schema=ReportInsightResponse,
        ),
    )
    insight = ReportInsightResponse.model_validate_json(resp.text)
    return {"ok": True, "insight": insight.model_dump()}
