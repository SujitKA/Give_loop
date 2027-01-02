-- Test script for GiveLoop RLS policies and phone verification
-- This script uses a scratch database approach.
-- To run this, you need a local Postgres instance or a scratch Supabase project.

-- 1. Setup Mock Authentication Environment (for testing locally)
-- Since I cannot run SQL on your live database, I am providing this script
-- to simulate the environment.
-- IMPORTANT: Run this inside your scratch SQL Editor.

BEGIN;

-- Helper to simulate auth.uid()
CREATE OR REPLACE FUNCTION auth.uid() RETURNS UUID AS $$
    SELECT current_setting('app.current_user_id', true)::UUID;
$$ LANGUAGE SQL;

-- Mock Users (donors, requesters, and without phone)
INSERT INTO public.profiles (id, full_name) VALUES
('a0000000-0000-0000-0000-000000000000', 'Donor'),
('b0000000-0000-0000-0000-000000000000', 'Requester (With Phone)'),
('c0000000-0000-0000-0000-000000000000', 'Requester (No Phone)');

INSERT INTO public.profile_contacts (profile_id, phone) VALUES
('b0000000-0000-0000-0000-000000000000', '9876543210');

-- Mock Item
INSERT INTO public.items (id, donor_id, title, description, category, condition, status) VALUES
('d0000000-0000-0000-0000-000000000000', 'a0000000-0000-0000-0000-000000000000', 'Test Item', 'Desc', 'Clothes', 'Good', 'Available');

-- 2. Run Tests

-- Test 1: Normal request (SUCCESS)
SET LOCAL app.current_user_id = 'b0000000-0000-0000-0000-000000000000';
INSERT INTO public.item_requests (item_id, requester_id, message) VALUES
('d0000000-0000-0000-0000-000000000000', 'b0000000-0000-0000-0000-000000000000', 'Please!');
RAISE NOTICE 'Test 1 (Normal Request): Success';

-- Test 2: Request without phone (FAILURE)
SET LOCAL app.current_user_id = 'c0000000-0000-0000-0000-000000000000';
BEGIN;
    INSERT INTO public.item_requests (item_id, requester_id, message) VALUES
    ('d0000000-0000-0000-0000-000000000000', 'c0000000-0000-0000-0000-000000000000', 'No Phone');
    EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'Test 2 (No Phone): Failed as expected';
END;
ROLLBACK;

-- Rollback setup
ROLLBACK;
