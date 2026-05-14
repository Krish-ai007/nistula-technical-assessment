"""
Orchestrates the full pipeline:
  InboundMessage → NormalisedMessage → Claude draft → WebhookResponse
"""

import logging
from .models import InboundMessage, NormalisedMessage, WebhookResponse, ActionType
from .classifier import classify_query
from .property import get_property_context, format_context_for_prompt
from .groq_client import draft_reply

logger = logging.getLogger(__name__)


def _determine_action(confidence: float, query_type: str) -> ActionType:
    """
    Action thresholds:
      auto_send    → confidence > 0.85  (and not a complaint)
      agent_review → 0.60 ≤ confidence ≤ 0.85
      escalate     → confidence < 0.60  OR query_type == 'complaint'
    """
    if query_type == "complaint":
        return "escalate"
    if confidence > 0.85:
        return "auto_send"
    if confidence >= 0.60:
        return "agent_review"
    return "escalate"


async def handle_message(payload: InboundMessage) -> WebhookResponse:
    # Step 1 — Classify
    query_type = classify_query(payload.message)
    logger.info(f"Classified as: {query_type}")

    # Step 2 — Normalise
    normalised = NormalisedMessage(
        source=payload.source,
        guest_name=payload.guest_name,
        message_text=payload.message,
        timestamp=payload.timestamp,
        booking_ref=payload.booking_ref,
        property_id=payload.property_id,
        query_type=query_type,
    )
    logger.info(f"Normalised message_id: {normalised.message_id}")

    # Step 3 — Fetch property context
    ctx = get_property_context(payload.property_id or "") if payload.property_id else None
    has_context = ctx is not None
    property_context_str = format_context_for_prompt(ctx) if ctx else (
        "No property context available. Reply helpfully but acknowledge you will "
        "follow up with specific details."
    )

    # Step 4 — Draft reply via Claude
    reply, confidence = await draft_reply(
        guest_name=payload.guest_name,
        message=payload.message,
        query_type=query_type,
        source=payload.source,
        property_context=property_context_str,
        has_property_context=has_context,
        booking_ref=payload.booking_ref,
    )

    # Step 5 — Determine action
    action = _determine_action(confidence, query_type)
    logger.info(f"Confidence: {confidence} → Action: {action}")

    return WebhookResponse(
        message_id=normalised.message_id,
        query_type=query_type,
        drafted_reply=reply,
        confidence_score=confidence,
        action=action,
    )