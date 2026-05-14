
from dotenv import load_dotenv
load_dotenv()

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
import uvicorn
import logging

from .models import InboundMessage, WebhookResponse
from .handler import handle_message

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = FastAPI(
    title="Nistula Guest Message Handler",
    description="Unified guest messaging backend with AI-drafted replies",
    version="1.0.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.post("/webhook/message", response_model=WebhookResponse)
async def receive_message(payload: InboundMessage):
    """
    Receive an inbound guest message, normalise it, classify it,
    draft an AI reply via Claude, and return the result.
    """
    logger.info(f"Received message from {payload.source} — guest: {payload.guest_name}")
    try:
        response = await handle_message(payload)
        return response
    except Exception as e:
        logger.error(f"Error processing message: {e}")
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/health")
async def health():
    return {"status": "ok", "service": "nistula-message-handler"}


if __name__ == "__main__":
    uvicorn.run("src.main:app", host="0.0.0.0", port=8000, reload=True)