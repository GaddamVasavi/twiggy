# Twiggy Genie — System Architecture

## 1. High-Level System Architecture

```mermaid
flowchart LR
    U[User Browser / Mobile] --> FE[React + TypeScript + Vite Frontend]
    EXT[External MCP Client<br/>Claude Desktop / Cursor / Inspector] -->|Streamable HTTP + Bearer JWT| MCP[/mcp ASGI Sub-App<br/>MCPBearerAuthMiddleware/]
    FE -->|REST + SSE + Bearer JWT| API[FastAPI Backend]
    API --> AGENT[Genie AI Agent<br/>Google Gemini Function Calling]
    AGENT --> TOOLS[Shared MCP Tool Layer<br/>app/mcp/tools.py]
    MCP --> TOOLS
    API --> SVC[Commerce Services<br/>restaurant / cart / order / delivery_simulator]
    TOOLS --> SVC
    SVC --> GUARD[M5 Deterministic Guardrails<br/>app/services/guardrails.py]
    SVC --> DB[(PostgreSQL / Supabase / Neon<br/>SQLAlchemy 2 + Alembic)]
```

A single shared tool layer (`backend/app/mcp/tools.py`) powers **both** the remote Streamable HTTP MCP server (`/mcp`) and the in-app Genie AI agent (`backend/app/agent/genie.py`). Neither client can bypass backend safety enforcement or user data isolation.

---

## 2. Database Design

Core SQLAlchemy models in `backend/app/models/`:

- **`users`**: Authentication credentials (`password_hash` via bcrypt), location (`city`, `delivery_address`, optional lat/lon), strict safety profile (`diet`, `allergens`, `budget`), G2 preference memory (`preferred_cuisines`, `favorite_restaurants`, `spice_preference`, `memory_enabled`), and `is_eval_user`.
- **`restaurants`**: Official dataset restaurants keyed by original ID. Includes `is_open`, `rating`, `cost_for_two`, `delivery_fee`, `distance_km`, `base_prep_time_min`, `is_veg_only`, `has_jain_options`, and `raw_data` (JSON preserving every original dataset field).
- **`dishes`**: Official dataset dishes linked to `restaurants.id`. Includes `diet_type`, `is_veg`, `is_jain`, `is_egg`, `spice_level`, `spice_score`, `allergens`, `allergens_known`, `ingredients`, `prep_time_min`, `price`, `is_available`, and `raw_data`.
- **`carts` & `cart_items`**: Strict 1-to-1 cart per `user_id` with single-restaurant enforcement and unique `(cart_id, dish_id)` constraint.
- **`order_confirmations`**: Server-issued single-use checkout tokens with `confirmation_id` (PK), `user_id`, `restaurant_id`, `cart_hash` (SHA-256), `cart_snapshot`, `requires_high_value_approval`, `high_value_approved`, `expires_at`, and `used_at`.
- **`orders`, `order_items`, `order_status_history`**: Immutable order records with unique `confirmation_id` DB constraint (hard replay defense), ETA breakdown, status lifecycle events, and cancellation metadata.
- **`conversations` & `chat_messages`**: Persistent multi-turn AI chat history with stored tool-call trace JSON and latency/cost metadata.
- **`group_orders` & `group_order_items`**: Shareable group ordering sessions by `share_code`.

---

## 3. Authentication & User Isolation (M1)

1. **JWT Issuing:** Both `POST /api/auth/register` / `/login` and `POST /api/eval/token` sign HS256 JWTs containing `sub` (`user.id`), `iat`, `exp`, `jti`, and `iss`.
2. **REST Auth:** `get_current_user()` verifies the Bearer JWT and loads the active `User` row. Every cart, order, confirmation, and conversation query filters by `user_id == current_user.id`.
3. **MCP Auth:** `MCPBearerAuthMiddleware` wraps the `FastMCP` Streamable HTTP ASGI app mounted at `/mcp`. Requests without a valid Bearer token receive HTTP `401`. Validated `user_id` is stored in a `contextvars.ContextVar`, ensuring concurrent MCP sessions never leak state across users.

---

## 4. MCP Tool Flow (M3 & M4)

```mermaid
sequenceDiagram
    participant User
    participant Agent as Genie AI / MCP Client
    participant Tools as app/mcp/tools.py
    participant Guard as M5 Guardrails + DB

    User->>Agent: "Spicy veg under ₹300, no peanuts"
    Agent->>Tools: search_restaurants(max_price=300, diet="veg")
    Tools->>Guard: Filter DB + sanitize untrusted text
    Guard-->>Agent: Safe open restaurants + ETA
    Agent->>Tools: get_menu(restaurant_id, safe_only=True)
    Tools-->>Agent: Safe dishes only
    Agent->>Tools: add_to_cart(dish_id, quantity=1)
    Tools->>Guard: Re-check diet, allergens, unknown allergen, open status, budget
    Guard-->>Agent: Updated cart
    Agent->>Tools: preview_order()
    Tools->>Guard: Create user-bound cart-hashed confirmation_id
    Guard-->>Agent: confirmation_id + expiry + summary
    Agent-->>User: Show complete preview & ask "Place this order?"
    User->>Agent: "Yes, order it"
    Agent->>Tools: place_order(confirmation_id)
    Tools->>Guard: Verify owner, unused, unexpired, hash match, high-value approval
    Guard-->>Agent: Order created (PLACED)
```

---

## 5. Confirmation-ID Security (M5)

Every `place_order` call enforces six deterministic checks:
1. Confirmation ID exists in `order_confirmations`.
2. `conf.user_id == authenticated_user.id` (blocks cross-user hijacking).
3. `conf.used_at is None` + unique constraint on `orders.confirmation_id` (blocks replay attacks).
4. `conf.expires_at >= now()` (blocks expired tokens; default TTL 600s).
5. `compute_cart_hash(current_cart) == conf.cart_hash` (blocks post-preview cart tampering).
6. Re-validates restaurant open status, dish availability, diet, allergens, budget, and `high_value_approved=True` when `total > ₹2,000`.

In addition, `app/agent/genie.py` blocks the LLM from calling `place_order` during the same turn as `preview_order` or without an explicit user confirmation phrase in a subsequent message.

---

## 6. Guardrail Implementation Details (M5)

- **Allergy Protection:** Normalizes canonical allergens (`peanuts`, `tree_nuts`, `dairy`, `gluten`, `soy`, `eggs`, `shellfish`, `fish`, `sesame`, `mustard`, `sulfites`) with Indian/English synonyms (e.g. `groundnut`, `mungfali`, `kaju`, `maida`, `paneer`, `til`). Scans structured `allergens`, `ingredients`, `name`, and `description` with word boundaries. If a dish has `allergens_known=False` and the user has declared allergens, the dish is conservatively rejected (`UNKNOWN_ALLERGEN`).
- **Dietary Protection:**
  - `veg`: rejects `non_veg` and `eggetarian`.
  - `jain`: requires `is_jain=True` and `is_veg=True` and `is_egg=False`.
  - `eggetarian`: allows `veg`, `jain`, `eggetarian`; rejects `non_veg`.
  - `non_veg`: allows all.
- **Prompt Injection Defense:** `sanitize_untrusted_text()` redacts instruction-override patterns from restaurant and dish descriptions before passing data to the LLM, paired with explicit data-trust notices and system instructions.

---

## 7. Order Lifecycle & Live Tracking (G3)

Status progression: `PLACED → ACCEPTED → PREPARING → OUT_FOR_DELIVERY → DELIVERED` (cancellation allowed only during `PLACED` or `ACCEPTED`).

- Background simulator (`run_order_simulator_loop`) advances active orders every `ORDER_STAGE_INTERVAL_SECONDS` (default 12s).
- `GET /api/orders/{id}/stream` pushes `order_update` Server-Sent Events whenever status or history changes.

---

## 8. Evaluation Methodology (M6)

`backend/scripts/run_evals.py`:
1. Reads the official 40 sample intents from the extracted dataset directory.
2. Creates a fresh isolated evaluation user for each intent (mirroring `POST /api/eval/token`).
3. Runs `run_genie_turn()` against live Gemini + shared MCP tools.
4. Directly audits the resulting SQLite/PostgreSQL cart and orders using `check_diet_compatibility`, `check_allergen_compatibility`, and budget assertions.
5. Flags any premature single-turn `place_order` call as a failure.
6. Writes honest, reproducible metrics to `eval_report.json` and `eval_report.md`.
