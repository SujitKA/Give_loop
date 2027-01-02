-- 1. Tighten Item Creation: Must have profile_contact
DROP POLICY IF EXISTS "Authenticated users can create items" ON public.items;
CREATE POLICY "Authenticated users can create items"
    ON public.items FOR INSERT
    TO authenticated
    WITH CHECK (
        auth.uid() = donor_id AND
        EXISTS (SELECT 1 FROM public.profile_contacts WHERE profile_id = auth.uid())
    );

-- 2. Tighten Request Creation: Must have profile_contact AND not be a demo item
DROP POLICY IF EXISTS "Authenticated users can create requests" ON public.item_requests;
CREATE POLICY "Authenticated users can create requests"
    ON public.item_requests FOR INSERT
    TO authenticated
    WITH CHECK (
        auth.uid() = requester_id AND
        EXISTS (SELECT 1 FROM public.profile_contacts WHERE profile_id = auth.uid()) AND
        auth.uid() NOT IN (SELECT donor_id FROM public.items WHERE public.items.id = item_requests.item_id) AND
        (SELECT donor_id FROM public.items WHERE public.items.id = item_requests.item_id)
            NOT IN (SELECT profile_id FROM public.demo_users)
    );
