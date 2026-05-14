"""
Groq API integration (drop-in replacement for claude_client.py)

Uses llama-3.3-70b-versatile — fast, free, and highly capable.

Confidence Scoring Logic
------------------------
Same weighted composite as before, fully local (not asking the LLM to self-rate):

1. query_type_clarity   (0.35) — how reliably we can answer this query type
2. context_coverage     (0.30) — did we find property context for this request?
3. reply_specificity    (0.20) — does the reply contain real data (numbers, times)?
4. source_reliability   (0.15) — how clean is the inbound channel typically?
"""

import os
import re
import logging
from groq import Groq
from .models import QueryType, SourceType

logger = logging.getLogger(__name__)

MODEL = "llama-3.3-70b-versatile"

SOURCE_RELIABILITY: dict[str, float] = {
    "direct": 1.0,
    "whatsapp": 0.95,
    "booking_com": 0.85,
    "airbnb": 0.85,
    "instagram": 0.75,
}

QUERY_TYPE_CLARITY: dict[str, float] = {
    "post_sales_checkin": 1.0,
    "pre_sales_availability": 0.95,
    "pre_sales_pricing": 0.90,
    "general_enquiry": 0.80,
    "special_request": 0.70,
    "complaint": 0.50,
}

SYSTEM_PROMPT = """You are a warm, professional guest relations assistant for Nistula, 
a luxury villa rental company in Goa, India. Your job is to draft replies to guest messages.

Guidelines:
- Be warm, personal, and use the guest's first name
- Be concise but complete — answer exactly what was asked
- Use property details from the context provided
- For availability/pricing: give specific accurate answers
- For complaints: empathise first, then offer immediate action steps
- For special requests: confirm what you can, and flag what needs confirmation
- Sign off as "The Nistula Team"
- Never make up information not in the provided context
- Keep replies under 150 words unless the query genuinely requires more
"""


def _build_user_prompt(
    guest_name: str,
    message: str,
    query_type: QueryType,
    property_context: str,
    source: str,
    booking_ref: str | None,
) -> str:
    booking_line = f"Booking reference: {booking_ref}" if booking_ref else "No booking reference provided"
    return f"""Guest name: {guest_name}
Channel: {source}
{booking_line}
Query type: {query_type}

Guest message:
\"\"\"{message}\"\"\"

{property_context}

Please draft a helpful, accurate reply to this guest message."""


def _score_reply_specificity(reply: str) -> float:
    specificity_signals = [
        r"\d+",
        r"\d{1,2}(am|pm)",
        r"inr|₹",
        r"nistula@",
        r"2pm|11am|2:00|11:00",
        r"18,000|18000|2,000|2000",
        r"april|may|june",
    ]
    hits = sum(1 for p in specificity_signals if re.search(p, reply.lower()))
    return min(1.0, 0.4 + (hits * 0.2))


def _compute_confidence(
    query_type: QueryType,
    source: SourceType,
    reply: str,
    has_property_context: bool,
) -> float:
    w1, w2, w3, w4 = 0.35, 0.30, 0.20, 0.15
    clarity     = QUERY_TYPE_CLARITY.get(query_type, 0.75)
    coverage    = 0.90 if has_property_context else 0.40
    specificity = _score_reply_specificity(reply)
    reliability = SOURCE_RELIABILITY.get(source, 0.80)
    score = (w1 * clarity) + (w2 * coverage) + (w3 * specificity) + (w4 * reliability)
    return round(min(1.0, max(0.0, score)), 2)


async def draft_reply(
    guest_name: str,
    message: str,
    query_type: QueryType,
    source: SourceType,
    property_context: str,
    has_property_context: bool,
    booking_ref: str | None = None,
) -> tuple[str, float]:
    """
    Call Groq API and return (drafted_reply, confidence_score).
    """
    api_key = os.getenv("GROQ_API_KEY")
    if not api_key:
        raise ValueError("GROQ_API_KEY is not set in environment variables")

    user_prompt = _build_user_prompt(
        guest_name=guest_name,
        message=message,
        query_type=query_type,
        property_context=property_context,
        source=source,
        booking_ref=booking_ref,
    )

    client = Groq(api_key=api_key)

    response = client.chat.completions.create(
        model=MODEL,
        max_tokens=500,
        messages=[
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user",   "content": user_prompt},
        ],
    )

    reply_text = response.choices[0].message.content.strip()
    logger.info(f"Groq reply generated — tokens used: {response.usage.total_tokens}")

    confidence = _compute_confidence(
        query_type=query_type,
        source=source,
        reply=reply_text,
        has_property_context=has_property_context,
    )

    return reply_text, confidence