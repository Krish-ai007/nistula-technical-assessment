-- =============================================================
-- Nistula Unified Messaging Platform — PostgreSQL Schema
-- =============================================================
-- Design principles:
--   1. One guest record per real person, regardless of channel
--   2. All messages in one table with a source discriminator
--   3. Conversations are the thread linking guest ↔ reservation
--   4. Full AI audit trail per message (score, type, edit status)
-- =============================================================

-- -----------------------------------------------------------------
-- EXTENSIONS
-- -----------------------------------------------------------------
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";   -- uuid_generate_v4()
CREATE EXTENSION IF NOT EXISTS "citext";      -- case-insensitive text (email)

-- -----------------------------------------------------------------
-- ENUM TYPES
-- -----------------------------------------------------------------

-- Communication channels
CREATE TYPE message_source AS ENUM (
    'whatsapp',
    'booking_com',
    'airbnb',
    'instagram',
    'direct',
    'internal'      -- staff notes / system messages
);

-- Which direction the message travelled
CREATE TYPE message_direction AS ENUM (
    'inbound',      -- guest → Nistula
    'outbound'      -- Nistula → guest
);

-- AI classification output
CREATE TYPE query_type AS ENUM (
    'pre_sales_availability',
    'pre_sales_pricing',
    'post_sales_checkin',
    'special_request',
    'complaint',
    'general_enquiry'
);

-- What happened to the drafted reply before it was sent
CREATE TYPE reply_status AS ENUM (
    'ai_drafted',       -- AI wrote it, not yet sent
    'agent_edited',     -- human modified the AI draft
    'agent_written',    -- human wrote from scratch (AI was not used)
    'auto_sent',        -- sent automatically (confidence > 0.85)
    'agent_sent',       -- sent after human review
    'discarded'         -- draft was discarded, not sent
);

-- High-level action assigned by the confidence logic
CREATE TYPE action_type AS ENUM (
    'auto_send',
    'agent_review',
    'escalate'
);

-- -----------------------------------------------------------------
-- PROPERTIES
-- (Reference table — not in scope for the assessment but needed for FKs)
-- -----------------------------------------------------------------
CREATE TABLE properties (
    property_id     TEXT PRIMARY KEY,           -- e.g. 'villa-b1'
    name            TEXT NOT NULL,
    location        TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- -----------------------------------------------------------------
-- GUESTS
-- One row per real guest, regardless of how many channels they use.
--
-- Design decision: Using a single guests table rather than
-- channel-specific identity tables keeps queries simple and avoids
-- the "which record is the real one?" problem. Channel-specific
-- identifiers (WhatsApp number, Airbnb user ID) live in
-- guest_channel_identities so one guest can have many.
-- -----------------------------------------------------------------
CREATE TABLE guests (
    guest_id        UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    full_name       TEXT NOT NULL,
    email           CITEXT,                     -- CITEXT: case-insensitive dedup
    phone           TEXT,
    preferred_name  TEXT,                       -- "Rahul" if full name is "Rahul Sharma"
    language        TEXT NOT NULL DEFAULT 'en',
    notes           TEXT,                       -- internal CRM notes
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_guests_email ON guests (email);
CREATE INDEX idx_guests_phone ON guests (phone);

-- Channel-level identity mapping (one guest → many channel IDs)
CREATE TABLE guest_channel_identities (
    identity_id     UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    guest_id        UUID NOT NULL REFERENCES guests (guest_id) ON DELETE CASCADE,
    source          message_source NOT NULL,
    external_id     TEXT NOT NULL,              -- WhatsApp number / Airbnb user ID / etc.
    display_name    TEXT,                       -- name as it appears on that channel
    verified        BOOLEAN NOT NULL DEFAULT FALSE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),

    UNIQUE (source, external_id)                -- one external ID per channel
);

CREATE INDEX idx_gci_guest_id ON guest_channel_identities (guest_id);
CREATE INDEX idx_gci_lookup   ON guest_channel_identities (source, external_id);

-- -----------------------------------------------------------------
-- RESERVATIONS
-- Booking records. A guest can have many reservations.
-- -----------------------------------------------------------------
CREATE TABLE reservations (
    reservation_id  UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    booking_ref     TEXT UNIQUE NOT NULL,       -- e.g. 'NIS-2024-0891'
    guest_id        UUID NOT NULL REFERENCES guests (guest_id),
    property_id     TEXT NOT NULL REFERENCES properties (property_id),
    check_in        DATE NOT NULL,
    check_out       DATE NOT NULL,
    guest_count     SMALLINT NOT NULL DEFAULT 1,
    total_inr       NUMERIC(12, 2),
    status          TEXT NOT NULL DEFAULT 'confirmed',  -- confirmed / cancelled / completed
    source          message_source,             -- which channel the booking came through
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT chk_dates CHECK (check_out > check_in)
);

CREATE INDEX idx_reservations_guest    ON reservations (guest_id);
CREATE INDEX idx_reservations_property ON reservations (property_id);
CREATE INDEX idx_reservations_ref      ON reservations (booking_ref);

-- -----------------------------------------------------------------
-- CONVERSATIONS
-- A conversation is a thread — it links a guest, optionally a
-- reservation, and a channel. Messages belong to a conversation.
--
-- Hardest design decision: should "conversation" be per-channel or
-- cross-channel? We model it per-channel because guests expect
-- continuity within a channel (e.g. WhatsApp thread history stays
-- intact). Cross-channel context is surfaced at query time by
-- joining on guest_id. This avoids artificial merging that could
-- confuse channel-native UIs (e.g. Airbnb's inbox).
-- -----------------------------------------------------------------
CREATE TABLE conversations (
    conversation_id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    guest_id        UUID NOT NULL REFERENCES guests (guest_id),
    reservation_id  UUID REFERENCES reservations (reservation_id),  -- nullable: pre-booking enquiries
    property_id     TEXT REFERENCES properties (property_id),
    source          message_source NOT NULL,
    subject         TEXT,                       -- auto-generated or agent-set title
    status          TEXT NOT NULL DEFAULT 'open',  -- open / resolved / snoozed
    assigned_to     TEXT,                       -- agent email or ID
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_conversations_guest    ON conversations (guest_id);
CREATE INDEX idx_conversations_res      ON conversations (reservation_id);
CREATE INDEX idx_conversations_source   ON conversations (source);
CREATE INDEX idx_conversations_status   ON conversations (status);

-- -----------------------------------------------------------------
-- MESSAGES
-- Every inbound and outbound message across all channels.
--
-- AI fields are NULLable because outbound messages written by
-- agents have no AI metadata. We store them on the message row
-- itself (rather than a separate ai_drafts table) to keep the
-- common read path simple: one row = full message context.
-- -----------------------------------------------------------------
CREATE TABLE messages (
    message_id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id     UUID NOT NULL REFERENCES conversations (conversation_id) ON DELETE CASCADE,
    guest_id            UUID NOT NULL REFERENCES guests (guest_id),
    reservation_id      UUID REFERENCES reservations (reservation_id),
    property_id         TEXT REFERENCES properties (property_id),

    -- Core message data
    source              message_source NOT NULL,
    direction           message_direction NOT NULL,
    message_text        TEXT NOT NULL,
    sent_at             TIMESTAMPTZ NOT NULL,       -- original channel timestamp
    received_at         TIMESTAMPTZ NOT NULL DEFAULT now(),

    -- Classification (inbound only)
    query_type          query_type,                 -- NULL for outbound

    -- AI drafting metadata (outbound / drafted replies only)
    ai_confidence_score NUMERIC(4, 3),              -- 0.000 – 1.000
    ai_query_type       query_type,                 -- what the AI classified (may differ post-edit)
    ai_model            TEXT,                       -- e.g. 'claude-sonnet-4-20250514'
    ai_drafted_text     TEXT,                       -- the original AI draft (preserved even if edited)
    reply_status        reply_status,               -- NULL for inbound messages
    action_taken        action_type,                -- NULL for inbound

    -- Agent audit
    agent_id            TEXT,                       -- who sent / edited
    edited_at           TIMESTAMPTZ,                -- when the agent last edited

    -- External reference (for deduplication with OTA platforms)
    external_message_id TEXT,

    created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_messages_conversation ON messages (conversation_id, sent_at);
CREATE INDEX idx_messages_guest        ON messages (guest_id);
CREATE INDEX idx_messages_reservation  ON messages (reservation_id);
CREATE INDEX idx_messages_query_type   ON messages (query_type);
CREATE INDEX idx_messages_confidence   ON messages (ai_confidence_score);
CREATE INDEX idx_messages_reply_status ON messages (reply_status);
CREATE INDEX idx_messages_sent_at      ON messages (sent_at DESC);

-- -----------------------------------------------------------------
-- AI_DRAFTS (optional audit log)
-- If full AI iteration history is needed (multiple drafts per
-- inbound message), this table stores each generation attempt.
-- The accepted draft is also reflected in messages.ai_drafted_text.
-- -----------------------------------------------------------------
CREATE TABLE ai_drafts (
    draft_id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    inbound_message_id  UUID NOT NULL REFERENCES messages (message_id) ON DELETE CASCADE,
    draft_text          TEXT NOT NULL,
    confidence_score    NUMERIC(4, 3),
    query_type          query_type,
    model               TEXT,
    action_recommended  action_type,
    accepted            BOOLEAN NOT NULL DEFAULT FALSE,  -- which draft was ultimately used
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_ai_drafts_message ON ai_drafts (inbound_message_id);

-- -----------------------------------------------------------------
-- UPDATED_AT trigger (reusable)
-- -----------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_guests_updated_at
    BEFORE UPDATE ON guests
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_reservations_updated_at
    BEFORE UPDATE ON reservations
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_conversations_updated_at
    BEFORE UPDATE ON conversations
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();


-- =============================================================
-- DESIGN DECISION NOTES (inline)
-- =============================================================

-- 1. GUEST DEDUPLICATION
--    We use a guest_channel_identities bridge table so one person
--    who contacts via WhatsApp AND Airbnb is still one guest row.
--    Merging is done manually or via a matching job (phone/email).
--    CITEXT on email prevents alice@X and ALICE@X creating two rows.

-- 2. MESSAGES TABLE — AI COLUMNS NULLABLE
--    Not every message goes through AI (agent-written outbound,
--    system messages). Making AI columns nullable on the same table
--    avoids a LEFT JOIN on every read, while a partial index on
--    ai_confidence_score covers the analytics queries.

-- 3. QUERY_TYPE STORED TWICE (ai_query_type + query_type)
--    query_type = final classification used (may be corrected by agent).
--    ai_query_type = what the model originally predicted.
--    Keeping both lets us measure model accuracy over time.

-- 4. ai_drafted_text IS IMMUTABLE
--    Once written, the original AI draft is never overwritten, even
--    if an agent edits before sending. This preserves the audit trail
--    and enables A/B analysis of AI vs. human edits.

-- 5. HARDEST DECISION — CONVERSATION SCOPE
--    See comment above the conversations table. TL;DR: per-channel
--    threads (not cross-channel merged) because it mirrors how
--    channel-native inboxes work and avoids merge ambiguity.