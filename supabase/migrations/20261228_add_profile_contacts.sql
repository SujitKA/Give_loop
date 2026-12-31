-- 1. Create the new, restricted table
CREATE TABLE IF NOT EXISTS public.profile_contacts (
    profile_id UUID PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
    phone TEXT NOT NULL
);

ALTER TABLE public.profile_contacts ENABLE ROW LEVEL SECURITY;

-- 2. Define strict RLS for contacts
-- Only owner can read, or the other party in an ACCEPTED request
CREATE POLICY "Contacts are readable by owner or accepted counterpart"
    ON public.profile_contacts FOR SELECT
    TO authenticated
    USING (
        auth.uid() = profile_id OR
        auth.uid() IN (
            SELECT r.requester_id FROM public.item_requests r JOIN public.items i ON r.item_id = i.id WHERE i.donor_id = profile_contacts.profile_id AND r.status = 'Accepted'
            UNION
            SELECT i.donor_id FROM public.item_requests r JOIN public.items i ON r.item_id = i.id WHERE r.requester_id = profile_contacts.profile_id AND r.status = 'Accepted'
        )
    );

-- Only owner can insert/update
CREATE POLICY "Users can manage their own contact"
    ON public.profile_contacts FOR ALL
    TO authenticated
    USING (auth.uid() = profile_id)
    WITH CHECK (auth.uid() = profile_id);

-- 3. Migrate existing phone numbers
INSERT INTO public.profile_contacts (profile_id, phone)
SELECT id, phone FROM public.profiles WHERE phone IS NOT NULL AND phone != ''
ON CONFLICT (profile_id) DO NOTHING;

-- 4. Update the user signup trigger
CREATE OR REPLACE FUNCTION public.handle_new_user_with_contact()
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO public.profiles (id, full_name, city, avatar_url)
    VALUES (
        new.id,
        COALESCE(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', split_part(new.email, '@', 1)),
        COALESCE(new.raw_user_meta_data->>'city', 'Bengaluru'),
        COALESCE(new.raw_user_meta_data->>'avatar_url', '')
    );

    IF new.raw_user_meta_data->>'phone' IS NOT NULL AND new.raw_user_meta_data->>'phone' != '' THEN
        INSERT INTO public.profile_contacts (profile_id, phone)
        VALUES (new.id, new.raw_user_meta_data->>'phone');
    END IF;
    RETURN new;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Recreate trigger
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user_with_contact();
