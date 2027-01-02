-- Migration 20270107_migrate_phone_numbers.sql
-- 1. Audit invalid phones
-- 2. Migrate to profile_contacts
-- 3. Add constraint
-- 4. Drop profiles.phone

-- List invalid numbers for manual review
DO $$
BEGIN
    RAISE NOTICE 'Invalid phone numbers found (need review):';
    FOR r IN SELECT id, phone FROM public.profiles WHERE phone IS NOT NULL AND phone != '' AND length(regexp_replace(phone, '\D', '', 'g')) < 7 LOOP
        RAISE NOTICE 'Profile ID: %, Phone: %', r.id, r.phone;
    END LOOP;
END $$;

-- Copy valid numbers
INSERT INTO public.profile_contacts (profile_id, phone)
SELECT id, phone
FROM public.profiles
WHERE phone IS NOT NULL AND phone != '' AND length(regexp_replace(phone, '\D', '', 'g')) >= 7
ON CONFLICT (profile_id) DO NOTHING;

-- Add format constraint
ALTER TABLE public.profile_contacts
ADD CONSTRAINT phone_format_check CHECK (phone ~ '^[0-9+\-\s()]{7,20}$');

-- Drop column (Careful: ensure data is safe first)
-- ALTER TABLE public.profiles DROP COLUMN phone;
