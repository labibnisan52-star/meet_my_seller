"""Search by photo: Gemini looks at the buyer's photo and says what product it
shows, as short search terms the name search can match."""

import base64
import json
import re

import httpx

from app.core.config import settings

_API = "https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
_http = httpx.Client(timeout=httpx.Timeout(45.0, connect=10.0))

MAX_TERMS = 6

_PROMPT = """You help shoppers on a B2B wholesale marketplace in Bangladesh find products from a photo.
Look at the main product in the photo and answer with JSON:
- "label": what the product is, 1-4 words in English (e.g. "Men's leather wallet").
- "keywords": up to {max_terms} search terms that a seller would likely use in the product
  name, each 1-2 words, most specific first and ending with the plain product noun
  (e.g. ["leather wallet", "wallet"]). Sellers also write names in Bangla, so add the plain
  product noun in Bangla as the last term (e.g. "মানিব্যাগ"). No brand names unless clearly
  printed on the product.
- "category": the best matching category from this list, copied exactly, or null if none fits:
{categories}
If the photo shows no recognisable product, return an empty "keywords" list."""

_SCHEMA = {
    "type": "OBJECT",
    "properties": {
        "label": {"type": "STRING"},
        "keywords": {"type": "ARRAY", "items": {"type": "STRING"}},
        "category": {"type": "STRING", "nullable": True},
    },
    "required": ["label", "keywords"],
}


class ImageSearchError(Exception):
    """Gemini failed or isn't configured. The message is safe to show."""


# Characters with a meaning in a PostgREST or=() filter or an ILIKE pattern.
_RESERVED = str.maketrans({c: " " for c in ',.:()"\\*%_|[]{}<>;=!?&#+/@$^~`'})


def clean_term(term: str) -> str:
    """A search term safe to put in a PostgREST or=() filter. Letters of any
    script (Bangla vowel signs included) are kept."""
    cleaned = term.replace("'", "").replace("\u2019", "").translate(_RESERVED)
    return " ".join(cleaned.split())[:40]


def describe_photo(data: bytes, mime_type: str, categories: list[str]) -> dict:
    """{"label": str, "keywords": [str, ...], "category": str | None}"""
    if not settings.gemini_api_key:
        raise ImageSearchError("Image search isn't available right now.")

    prompt = _PROMPT.format(
        max_terms=MAX_TERMS,
        categories="\n".join(f"- {c}" for c in categories) or "- (none)",
    )
    body = {
        "contents": [{
            "parts": [
                {"inline_data": {"mime_type": mime_type, "data": base64.b64encode(data).decode()}},
                {"text": prompt},
            ],
        }],
        "generationConfig": {
            "temperature": 0,
            "responseMimeType": "application/json",
            "responseSchema": _SCHEMA,
        },
    }
    try:
        res = _http.post(
            _API.format(model=settings.gemini_model),
            headers={"x-goog-api-key": settings.gemini_api_key},
            json=body,
        )
    except httpx.HTTPError:
        raise ImageSearchError("Couldn't analyse the photo. Please try again.")
    if res.status_code == 429:
        raise ImageSearchError("Too many photo searches right now. Please try again in a minute.")
    if res.status_code != 200:
        raise ImageSearchError("Couldn't analyse the photo. Please try again.")

    try:
        text = res.json()["candidates"][0]["content"]["parts"][0]["text"]
        result = json.loads(text)
    except (KeyError, IndexError, TypeError, ValueError):
        raise ImageSearchError("Couldn't recognise a product in this photo.")

    keywords: list[str] = []
    for raw in result.get("keywords") or []:
        term = clean_term(str(raw))
        if len(term) >= 2 and term.lower() not in (k.lower() for k in keywords):
            keywords.append(term)
    keywords = keywords[:MAX_TERMS]

    by_lower = {c.lower(): c for c in categories}
    category = by_lower.get(str(result.get("category") or "").strip().lower())
    label = " ".join(str(result.get("label") or "").split())[:60] or (keywords[0] if keywords else "")
    return {"label": label, "keywords": keywords, "category": category}
