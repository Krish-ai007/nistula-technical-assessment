"""
Query classification via keyword heuristics + Claude fallback.

A lightweight keyword pass runs first (fast, deterministic, free).
If no clear match is found, the type is determined by the Claude API call
itself via the system prompt — so the Claude call does double duty.
"""

import re
from .models import QueryType

# Ordered from most specific to most general to avoid false positives
RULES: list[tuple[list[str], QueryType]] = [
    # Complaints — check first, high priority
    (
        ["not working", "broken", "unacceptable", "refund", "complaint",
         "no hot water", "no water", "no power", "no electricity", "smell",
         "dirty", "unhappy", "disappointed", "disgusting", "angry"],
        "complaint",
    ),
    # Post-sales check-in / in-stay info
    (
        ["wifi", "password", "check-in", "check in", "check-out", "check out",
         "arrival", "departure", "key", "access", "early check", "late check",
         "late checkout", "early checkout"],
        "post_sales_checkin",
    ),
    # Special requests
    (
        ["airport transfer", "pickup", "drop", "cab", "taxi", "extra bed",
         "baby cot", "cot", "decoration", "birthday", "anniversary",
         "surprise", "special request", "arrange", "arrange for"],
        "special_request",
    ),
    # Pricing
    (
        ["rate", "price", "cost", "how much", "tariff", "charge", "fee",
         "pricing", "per night", "per person", "total cost"],
        "pre_sales_pricing",
    ),
    # Availability
    (
        ["available", "availability", "book", "booking", "dates",
         "from", "to", "nights", "vacancy", "open", "free"],
        "pre_sales_availability",
    ),
]


def classify_query(message: str) -> QueryType:
    """
    Return a QueryType for the given message text.
    Falls back to 'general_enquiry' if no rule fires.
    """
    lower = message.lower()
    for keywords, query_type in RULES:
        if any(kw in lower for kw in keywords):
            return query_type
    return "general_enquiry"