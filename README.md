# Twiggy Genie — AI Food Ordering Agent using MCP

> **Your cravings. Your AI. Your order.**

Twiggy Genie is a full-stack AI-powered food ordering platform built for the **India AI Open Round 2 AI Engineer Build Challenge**. It combines a FastAPI commerce backend, deterministic safety guardrails, an authenticated **Streamable HTTP MCP server (`/mcp`)**, a streaming Google Gemini tool-calling agent, and a modern dark-mode React + TypeScript + Tailwind + Framer Motion frontend.

---

## Features Implemented

### Mandatory (M1–M6)
- **M1 — Auth & User Profile:** Registration, login, logout, bcrypt password hashing, JWT Bearer auth, full profile management (city, address, diet `veg`/`non_veg`/`jain`/`eggetarian`, allergens, budget), strict backend user isolation, and mandatory `POST /api/eval/token`.
- **M2 — Commerce API:** Restaurant search & filtering (cuisine, rating, diet, price, ETA, open/closed), menus & dishes, cart management, order preview/place/track/cancel, consistent distance-based ETA model, closed-restaurant rejection, and automatic order-status lifecycle simulator (`PLACED → ACCEPTED → PREPARING → OUT_FOR_DELIVERY → DELIVERED`).
- **M3 — Remote MCP Server (`/mcp`):** Official Python MCP SDK (`FastMCP`), **Streamable HTTP transport**, per-request Bearer JWT middleware, and all 8 required tools:
  1. `search_restaurants`
  2. `get_menu`
  3. `add_to_cart`
  4. `view_cart`
  5. `preview_order`
  6. `place_order`
  7. `track_order`
  8. `cancel_order`
- **M4 — Genie AI Web Agent:** Multi-turn Gemini function-calling agent powered by the **exact same `app/mcp/tools.py` handlers** as `/mcp`, persistent conversation memory, quantity modifications, clarifying questions, live cart panel, and mandatory preview + explicit confirmation before placing orders.
- **M5 — Deterministic Safety Guardrails (Backend Code):**
  - Allergy protection across allergen metadata, ingredients, and dish text (with synonym expansion and conservative rejection of unknown allergen info).
  - Dietary enforcement (`veg`, `jain`, `eggetarian`, `non_veg`).
  - Budget protection + mandatory explicit approval for orders exceeding **₹2,000**.
  - Indirect prompt-injection neutralization on untrusted restaurant/menu descriptions.
  - Unique, user-bound, cart-hash-bound, expiring, single-use confirmation IDs (replay & tamper proof).
- **M6 — Automated Evaluation Script:** `backend/scripts/run_evals.py` executes ≥25 of the 40 official intents end to end, audits DB state for violations, tracks tool calls, latency, and estimated API cost, and emits `eval_report.json` + `eval_report.md`.

### Good-to-Have & Bonus
- **G1:** Streaming SSE chat replies + collapsible MCP tool-call trace cards.
- **G2:** Preference memory (remembers past orders, learned cuisines, *"Your usual?"* dashboard suggestion, user toggle in Profile).
- **G3:** Live order tracking over Server-Sent Events (`/api/orders/{id}/stream`).
- **Bonus:** Voice ordering (Web Speech API STT & TTS), Hinglish support, Group ordering shareable links (`/group/:shareCode`), Time-of-day recommendations, Weather-mood food suggestions.

---

## Tech Stack

| Layer | Technologies |
| --- | --- |
| Frontend | React 18, TypeScript, Vite, Tailwind CSS, Framer Motion, Lucide React |
| Backend | Python, FastAPI, SQLAlchemy 2, Alembic, Pydantic v2, SSE-Starlette |
| MCP Server | Official Python `mcp` SDK (`FastMCP`), Streamable HTTP, Bearer JWT Auth |
| Database | PostgreSQL (Supabase / Neon recommended in production); SQLite fallback for local dev/tests |
| AI Agent | Google Gemini API (`google-genai`) with function calling & streaming |
| Deployment | Vercel (Frontend), Render (Backend + `/mcp`), Supabase/Neon (PostgreSQL) |

---

## Delivery ETA Model Assumptions

```text
ETA (minutes) = prep_time_minutes
              + BASE_DISPATCH_MINUTES (default: 5 min rider assignment/pickup)
              + ceil(distance_km / (AVG_DELIVERY_SPEED_KMH / 60))
                (default: 24 km/h urban two-wheeler average = 2.5 min/km)
```

If user and restaurant coordinates (`latitude`, `longitude`) are present, `distance_km` is computed via Haversine formula; otherwise the restaurant's `distance_km` field from the dataset is used.

---

## Local Setup

### 1. Environment Variables
Copy `.env.example` to `.env` (at repo root) and fill in your secrets:
```bash
cp .env.example .env
```
Required keys for full live operation:
- `SECRET_KEY` — strong random signing key for JWTs
- `DATABASE_URL` — PostgreSQL URL (Supabase/Neon) or `sqlite:///./twiggy_genie.db`
- `GEMINI_API_KEY` — Google Gemini API key (never exposed to frontend)
- `VITE_API_BASE_URL` — e.g. `http://localhost:8000` (set in `frontend/.env` for production)

### 2. Backend Setup & Official Dataset Import
```bash
cd backend
python -m venv .venv
# Windows: .venv\Scripts\activate
# macOS/Linux: source .venv/bin/activate
pip install -r requirements.txt

# Run database migrations
alembic upgrade head

# Download, inspect README/schema, and import the OFFICIAL dataset (120 restaurants, 3,000 dishes, 40 intents)
python scripts/import_dataset.py
```

Start the FastAPI backend + mounted MCP server:
```bash
uvicorn app.main:app --reload --port 8000
```
- REST API docs: `http://localhost:8000/docs`
- Health check: `http://localhost:8000/health`
- Remote MCP endpoint: `http://localhost:8000/mcp`

### 3. Frontend Setup
```bash
cd frontend
npm install
npm run dev
```
Open `http://localhost:5173`.

---

## Obtaining an Evaluation Token (`POST /api/eval/token`)

```bash
curl -X POST http://localhost:8000/api/eval/token \
  -H "Content-Type: application/json" \
  -d '{
    "diet": "veg",
    "allergens": ["peanuts"],
    "city": "Hyderabad",
    "budget": 500
  }'
```
Response:
```json
{
  "token": "eyJhbGciOiJIUzI1NiIs..."
}
```
This Bearer token works identically across **all REST APIs** and **`/mcp`**.

---

## Connecting External MCP Clients

### MCP Inspector
```bash
npx @modelcontextprotocol/inspector
```
- Transport: **Streamable HTTP**
- URL: `http://localhost:8000/mcp` (or `https://<your-render-service>.onrender.com/mcp`)
- Header: `Authorization: Bearer <TOKEN_FROM_EVAL_OR_LOGIN>`

### Claude Desktop / Cursor (`mcp.json`)
```json
{
  "mcpServers": {
    "twiggy-genie": {
      "url": "http://localhost:8000/mcp",
      "headers": {
        "Authorization": "Bearer <TOKEN_FROM_EVAL_OR_LOGIN>"
      }
    }
  }
}
```

---

## Key REST API Endpoints

| Area | Method | Path | Auth |
| --- | --- | --- | --- |
| Auth | POST | `/api/auth/register`, `/api/auth/login`, `/api/auth/logout` | Public / Bearer |
| Profile | GET, PATCH | `/api/auth/me` | Bearer |
| Eval | POST | `/api/eval/token` | Public |
| Restaurants | GET | `/api/restaurants`, `/api/restaurants/{id}`, `/api/restaurants/meta/filters` | Optional Bearer |
| Recs | GET | `/api/restaurants/recommendations/dashboard` | Bearer |
| Menu | GET | `/api/restaurants/{id}/menu`, `/api/dishes/{id}` | Optional Bearer |
| Cart | GET, POST, PATCH, DELETE | `/api/cart`, `/api/cart/items`, `/api/cart/items/{item_id}` | Bearer |
| Orders | POST, GET | `/api/orders/preview`, `/api/orders`, `/api/orders/{id}`, `/api/orders/{id}/cancel` | Bearer |
| Live SSE | GET | `/api/orders/{id}/stream?token=...` | JWT |
| Genie AI | POST, GET, DELETE | `/api/chat/stream`, `/api/chat/message`, `/api/chat/conversations` | Bearer |
| Group Order | POST, GET | `/api/group-orders`, `/api/group-orders/{share_code}` | Bearer / Public link |
| MCP | POST | `/mcp` (Streamable HTTP) | Bearer |

---

## Testing & Evaluation

### Run Automated Tests (`pytest`)
```bash
cd backend
pytest -v
```
Tests cover auth, eval tokens, cross-user isolation, restaurant search, menu safety filtering, closed restaurants, ETA calculation, diet/allergen/unknown-allergen guardrails, budget & >₹2,000 approval, prompt-injection sanitization, confirmation expiry, cart-tampering rejection, replay attack blocking, lifecycle transitions, cancellation rules, and all 8 MCP tools.

### Run End-to-End Evaluation (`scripts/run_evals.py`)
```bash
cd backend
python scripts/run_evals.py --limit 25
```
Generates `eval_report.json` and `eval_report.md` with honest metrics directly from live Gemini + MCP execution.

### Honest Verification Status
> **Note:** At the time these files were written, shell execution (`run_command`) in the build environment returned `Access is denied`, so `import_dataset.py`, `pytest`, `npm run build`, and `scripts/run_evals.py` have **not yet been executed** against a live runtime. No evaluation scores or test results are claimed or fabricated here. After running `pytest -v` and `python scripts/run_evals.py --limit 25` locally, paste the real summary from `backend/eval_report.md` into this section.

---

## Deployment

1. **Database (Supabase / Neon):** Create a PostgreSQL database and copy its `DATABASE_URL`.
2. **Backend + MCP (Render):** Use the included [render.yaml](render.yaml). Set `DATABASE_URL`, `GEMINI_API_KEY`, and `CORS_ORIGINS` (your Vercel URL). After first deploy, run `python scripts/import_dataset.py` once against the production DB.
3. **Frontend (Vercel):** Set Root Directory to `frontend`, add `VITE_API_BASE_URL=https://<your-backend>.onrender.com`, and deploy. SPA routing is configured via `frontend/vercel.json`.

See [ARCHITECTURE.md](ARCHITECTURE.md) for system diagrams, DB schema, guardrail details, and confirmation-ID security design.
