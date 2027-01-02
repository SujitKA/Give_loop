-- Enforce profile_contacts existence for creating items and requests
-- This migration updates RLS policies to block users without a phone number.

-- ------------------------------------------------------------------------------
-- Update Items Policies to enforce profile_contacts existence
-- ------------------------------------------------------------------------------
DROP POLICY IF EXISTS "Authenticated users can create items" ON public.items;
CREATE POLICY "Authenticated users can create items"
    ON public.items FOR INSERT
    TO authenticated
    WITH CHECK (
        auth.uid() = donor_id AND
        EXISTS (SELECT 1 FROM public.profile_contacts WHERE profile_id = auth.uid())
    );

-- ------------------------------------------------------------------------------
-- Update Item Requests Policies to enforce profile_contacts existence
-- ------------------------------------------------------------------------------
DROP POLICY IF EXISTS "Authenticated users can create requests" ON public.item_requests;
CREATE POLICY "Authenticated users can create requests"
    ON public.item_requests FOR INSERT
    TO authenticated
    WITH CHECK (
        auth.uid() = requester_id AND
        auth.uid() NOT IN (SELECT donor_id FROM public.items WHERE public.items.id = item_requests.item_id) AND
        EXISTS (SELECT 1 FROM public.profile_contacts WHERE profile_id = auth.uid())
    );
