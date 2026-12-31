-- ==============================================================================
-- GiveLoop - Migration 1 of 2: Add 'Cancelled' to request_status enum
-- MUST run in its own migration/transaction before 20270105_cancel_accepted_request.sql
-- because PostgreSQL requires a new enum value to be committed before use.
-- ==============================================================================

ALTER TYPE public.request_status ADD VALUE IF NOT EXISTS 'Cancelled';
