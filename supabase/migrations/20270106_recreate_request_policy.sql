-- Migration 20270106_recreate_request_policy.sql
-- Create non-recursive SECURITY DEFINER helper and update request policy.

CREATE OR REPLACE FUNCTION public.can_request_item(p_item_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_item_data RECORD;
    v_caller UUID := auth.uid();
BEGIN
    IF v_caller IS NULL THEN RETURN FALSE; END IF;

    -- Check if user has phone number in profile_contacts
    IF NOT EXISTS (SELECT 1 FROM public.profile_contacts WHERE profile_id = v_caller) THEN
        RETURN FALSE;
    END IF;

    SELECT donor_id, status INTO v_item_data
    FROM public.items WHERE id = p_item_id;

    IF NOT FOUND THEN RETURN FALSE; END IF;

    -- Check business rules
    IF v_item_data.status <> 'Available' THEN RETURN FALSE; END IF;
    IF v_item_data.donor_id = v_caller THEN RETURN FALSE; END IF;

    -- Check if item belongs to a demo user
    IF v_item_data.donor_id IN (
        '11111111-1111-1111-1111-111111111111',
        '22222222-2222-2222-2222-222222222222',
        '33333333-3333-3333-3333-333333333333',
        '44444444-4444-4444-4444-444444444444'
    ) THEN RETURN FALSE; END IF;

    RETURN TRUE;
END;
$$;

-- Drop and recreate the policy
DROP POLICY IF EXISTS "Authenticated users can create requests" ON public.item_requests;
CREATE POLICY "Authenticated users can create requests"
    ON public.item_requests FOR INSERT
    TO authenticated
    WITH CHECK (
        auth.uid() = requester_id AND
        public.can_request_item(item_id) AND
        status = 'Pending' AND
        auto_declined_by_request_id IS NULL
    );
