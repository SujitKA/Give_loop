-- 1. Create the Demo Users identification table
CREATE TABLE IF NOT EXISTS public.demo_users (
    profile_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ DEFAULT now()
);

-- Enable RLS
ALTER TABLE public.demo_users ENABLE ROW LEVEL SECURITY;

-- Public Read access (everyone needs to know who is a demo user to show badges)
DROP POLICY IF EXISTS "Demo users are readable by everyone" ON public.demo_users;
CREATE POLICY "Demo users are readable by everyone"
    ON public.demo_users FOR SELECT
    USING (true);

-- 2. Seed the table with your current demo user IDs
INSERT INTO public.demo_users (profile_id)
VALUES
    ('11111111-1111-1111-1111-111111111111'), -- Aravind
    ('22222222-2222-2222-2222-222222222222'), -- Priya
    ('33333333-3333-3333-3333-333333333333'), -- Rohan
    ('44444444-4444-4444-4444-444444444444')  -- Sneha
ON CONFLICT DO NOTHING;

-- 3. Update Item Requests Policy to reject requests on demo items
DROP POLICY IF EXISTS "Authenticated users can create requests" ON public.item_requests;

CREATE POLICY "Authenticated users can create requests"
    ON public.item_requests FOR INSERT
    TO authenticated
    WITH CHECK (
        -- Standard rules:
        auth.uid() = requester_id AND
        auth.uid() NOT IN (SELECT donor_id FROM public.items WHERE public.items.id = item_requests.item_id) AND
        -- NEW: Cannot request items owned by demo users
        (SELECT donor_id FROM public.items WHERE public.items.id = item_requests.item_id)
            NOT IN (SELECT profile_id FROM public.demo_users)
    );
