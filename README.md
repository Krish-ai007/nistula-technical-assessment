# Nistula Guest Message Handler

A backend system that receives guest messages from multiple channels, classifies them, drafts AI-powered replies, and returns a confidence score.

---

## Tech Stack
- Python + FastAPI
- Groq API (llama-3.3-70b-versatile)
- Pydantic v2

---

## Setup

### 1. Clone the repo
```bash
git clone https://github.com/Krish-ai007/nistula-technical-assessment.git
cd nistula-technical-assessment
```

### 2. Create virtual environment
```bash
python -m venv venv
venv\Scripts\activate
pip install -r requirements.txt
```

### 3. Add your API key
```bash
cp .env.example .env
# Edit .env and add your GROQ_API_KEY
```

### 4. Run the server
```bash
uvicorn src.main:app --reload
```

### 5. Open the frontend
Open `index.html` in your browser while the server is running.

### 6. API Docs

---

## Endpoint

`POST /webhook/message`

**Request:**
```json
{
  "source": "whatsapp",
  "guest_name": "Rahul Sharma",
  "message": "Is the villa available from April 20 to 24?",
  "timestamp": "2026-05-05T10:30:00Z",
  "booking_ref": "NIS-2024-0891",
  "property_id": "villa-b1"
}
```

**Response:**
```json
{
  "message_id": "uuid",
  "query_type": "pre_sales_availability",
  "drafted_reply": "Hi Rahul! Great news...",
  "confidence_score": 0.91,
  "action": "auto_send"
}
```

---

## Confidence Scoring Logic

The score (0–1) is a weighted composite of four signals:

| Signal | Weight | Description |
|--------|--------|-------------|
| Query type clarity | 35% | How reliably we can answer this type. Complaints score low (0.50), factual check-in queries score high (1.0) |
| Context coverage | 30% | Whether property context was found for the request. No context = 0.40 |
| Reply specificity | 20% | Does the reply contain real data — rates, times, WiFi password? Measured by regex |
| Source reliability | 15% | Direct/WhatsApp messages are cleaner than Instagram DMs |

**Action thresholds:**
- `auto_send` → confidence > 0.85
- `agent_review` → 0.60 to 0.85
- `escalate` → below 0.60 OR complaint

---

## Query Types
- `pre_sales_availability` — Is the villa available on these dates?
- `pre_sales_pricing` — What is the rate?
- `post_sales_checkin` — WiFi password, check-in time
- `special_request` — Airport transfer, early check-in
- `complaint` — AC not working, refund request
- `general_enquiry` — Pets, parking, amenities

---

## Project Structure

├── src/
│   ├── main.py           # FastAPI app
│   ├── models.py         # Pydantic schemas
│   ├── handler.py        # Pipeline orchestrator
│   ├── classifier.py     # Query classification
│   ├── groq_client.py    # Groq API + confidence scoring
│   └── property.py       # Mock property context
├── index.html            # Frontend UI
├── schema.sql            # Part 2: PostgreSQL schema
├── thinking.md           # Part 3: Written answers
├── test_webhook.py       # 5 test cases
└── .env.example