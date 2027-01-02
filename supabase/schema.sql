-- ==============================================================================
-- GiveLoop - Database Schema & Row Level Security (RLS) Policies
-- PostgreSQL / Supabase
-- Fully Idempotent (Safe to run multiple times)
-- ==============================================================================

-- 1. Enable UUID Extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ==============================================================================
-- 2. Custom Types & ENUMs
-- ==============================================================================
DO $$ BEGIN
    CREATE TYPE item_category AS ENUM ('Clothes', 'Furniture', 'Textbooks', 'Laptops', 'Other');
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

DO $$ BEGIN
    CREATE TYPE item_condition AS ENUM ('Like new', 'Good', 'Fair');
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

DO $$ BEGIN
    CREATE TYPE item_status AS ENUM ('Available', 'Reserved', 'Given');
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

DO $$ BEGIN
    CREATE TYPE request_status AS ENUM ('Pending', 'Accepted', 'Declined', 'Cancelled');
EXCEPTION
    WHEN duplicate_object THEN null;
END $$;

-- ==============================================================================
-- 3. Profiles Table (Linked to Supabase Auth)
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    full_name TEXT NOT NULL DEFAULT '',
    city TEXT NOT NULL DEFAULT 'Bengaluru',
    avatar_url TEXT DEFAULT '',
    phone TEXT DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

-- ==============================================================================
-- 4. Items Table (Donated listings)
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    donor_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    description TEXT NOT NULL,
    category item_category NOT NULL,
    condition item_condition NOT NULL,
    city TEXT NOT NULL DEFAULT 'Bengaluru',
    images TEXT[] NOT NULL DEFAULT '{}',
    status item_status NOT NULL DEFAULT 'Available',
    accepted_cancellation_count INTEGER NOT NULL DEFAULT 0,
    is_reported BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    CONSTRAINT max_images_check CHECK (cardinality(images) <= 4),
    CONSTRAINT items_accepted_cancellation_count_range CHECK (accepted_cancellation_count BETWEEN 0 AND 2)
);

-- Indexes for performance (search, filters, sort)
CREATE INDEX IF NOT EXISTS idx_items_created_at ON public.items(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_items_category ON public.items(category);
CREATE INDEX IF NOT EXISTS idx_items_condition ON public.items(condition);
CREATE INDEX IF NOT EXISTS idx_items_city ON public.items(city);
CREATE INDEX IF NOT EXISTS idx_items_status ON public.items(status);
CREATE INDEX IF NOT EXISTS idx_items_donor_id ON public.items(donor_id);
-- Full-text search index for fast keyword matching
CREATE INDEX IF NOT EXISTS idx_items_search ON public.items USING gin(to_tsvector('english', coalesce(title, '') || ' ' || coalesce(description, '')));

-- ==============================================================================
-- 5. Item Requests Table
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.item_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    item_id UUID NOT NULL REFERENCES public.items(id) ON DELETE CASCADE,
    requester_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    message TEXT NOT NULL,
    status request_status NOT NULL DEFAULT 'Pending',
    auto_declined_by_request_id UUID NULL REFERENCES public.item_requests(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    -- One request per user per item to prevent spamming
    CONSTRAINT unique_item_requester UNIQUE(item_id, requester_id)
);

CREATE INDEX IF NOT EXISTS idx_requests_item_id ON public.item_requests(item_id);
CREATE INDEX IF NOT EXISTS idx_requests_requester_id ON public.item_requests(requester_id);
CREATE INDEX IF NOT EXISTS idx_requests_status ON public.item_requests(status);
CREATE INDEX IF NOT EXISTS idx_requests_auto_declined_by ON public.item_requests(auto_declined_by_request_id) WHERE auto_declined_by_request_id IS NOT NULL;

-- ==============================================================================
-- 6. Reports Table (Anti-spam / Inappropriate listing flag)
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    item_id UUID NOT NULL REFERENCES public.items(id) ON DELETE CASCADE,
    reporter_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    reason TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    CONSTRAINT unique_item_reporter UNIQUE(item_id, reporter_id)
);

CREATE INDEX IF NOT EXISTS idx_reports_item_id ON public.reports(item_id);

-- ==============================================================================
-- 7. Automated Profile Creation Trigger on Auth Signup
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO public.profiles (id, full_name, city, avatar_url, phone)
    VALUES (
        new.id,
        COALESCE(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', split_part(new.email, '@', 1)),
        COALESCE(new.raw_user_meta_data->>'city', 'Bengaluru'),
        COALESCE(new.raw_user_meta_data->>'avatar_url', ''),
        COALESCE(new.raw_user_meta_data->>'phone', '')
    )
    ON CONFLICT (id) DO NOTHING;
    RETURN new;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- Trigger to automatically update updated_at timestamps
CREATE OR REPLACE FUNCTION public.handle_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = timezone('utc'::text, now());
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS set_items_updated_at ON public.items;
CREATE TRIGGER set_items_updated_at
    BEFORE UPDATE ON public.items
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

-- Trigger to enforce item edit rules: immutable owner/identity, read-only Given items,
-- and valid status transitions only.
CREATE OR REPLACE FUNCTION public.prevent_invalid_item_updates()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
    v_content_changed BOOLEAN;
    v_in_cancel_fn BOOLEAN;
BEGIN
    v_in_cancel_fn :=
        current_user NOT IN ('authenticated', 'anon')
        AND current_setting('giveloop.in_cancel_accepted_request', true) = 'true';

    IF NEW.donor_id IS DISTINCT FROM OLD.donor_id THEN
        RAISE EXCEPTION 'Forbidden: Cannot change the owner of an item.'
            USING ERRCODE = '42501';
    END IF;

    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Forbidden: Cannot modify item identity or created_at.'
            USING ERRCODE = '42501';
    END IF;

    v_content_changed :=
        NEW.title IS DISTINCT FROM OLD.title
        OR NEW.description IS DISTINCT FROM OLD.description
        OR NEW.category IS DISTINCT FROM OLD.category
        OR NEW.condition IS DISTINCT FROM OLD.condition
        OR NEW.city IS DISTINCT FROM OLD.city
        OR NEW.images IS DISTINCT FROM OLD.images;

    IF NEW.accepted_cancellation_count IS DISTINCT FROM OLD.accepted_cancellation_count THEN
        IF NOT (
            v_in_cancel_fn
            AND OLD.status = 'Reserved'
            AND NEW.status = 'Available'
            AND NOT v_content_changed
            AND NEW.accepted_cancellation_count = OLD.accepted_cancellation_count + 1
            AND NEW.accepted_cancellation_count <= 2
        ) THEN
            RAISE EXCEPTION 'Forbidden: accepted_cancellation_count cannot be modified or reset directly.'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    IF pg_trigger_depth() > 1
       AND NEW.is_reported = true
       AND NOT v_content_changed
       AND NEW.status IS NOT DISTINCT FROM OLD.status
       AND NEW.accepted_cancellation_count IS NOT DISTINCT FROM OLD.accepted_cancellation_count THEN
        RETURN NEW;
    END IF;

    IF NEW.is_reported IS DISTINCT FROM OLD.is_reported THEN
        RAISE EXCEPTION 'Forbidden: Cannot modify is_reported directly.'
            USING ERRCODE = '42501';
    END IF;

    IF OLD.status = 'Given' THEN
        RAISE EXCEPTION 'Forbidden: Given items are read-only and cannot be modified.'
            USING ERRCODE = '42501';
    END IF;

    IF OLD.status = 'Reserved' THEN
        IF NEW.status = 'Given'
           AND NOT v_content_changed
           AND NEW.accepted_cancellation_count IS NOT DISTINCT FROM OLD.accepted_cancellation_count THEN
            RETURN NEW;
        END IF;

        IF NEW.status = 'Available'
           AND NOT v_content_changed
           AND v_in_cancel_fn
           AND NEW.accepted_cancellation_count = OLD.accepted_cancellation_count + 1
           AND NEW.accepted_cancellation_count <= 2 THEN
            RETURN NEW;
        END IF;

        RAISE EXCEPTION 'Forbidden: Reserved items cannot be edited or reverted directly.'
            USING ERRCODE = '42501';
    END IF;

    IF OLD.status = 'Available' THEN
        IF NEW.status = 'Available' THEN
            RETURN NEW;
        END IF;
        IF NEW.status = 'Reserved' AND NOT v_content_changed THEN
            RETURN NEW;
        END IF;
        IF NEW.status = 'Given' THEN
            RAISE EXCEPTION 'Forbidden: Cannot change an Available item directly to Given.'
                USING ERRCODE = '42501';
        END IF;
        RAISE EXCEPTION 'Forbidden: Cannot change item status while editing item details.'
            USING ERRCODE = '42501';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS prevent_invalid_item_updates ON public.items;
CREATE TRIGGER prevent_invalid_item_updates
    BEFORE UPDATE ON public.items
    FOR EACH ROW EXECUTE FUNCTION public.prevent_invalid_item_updates();

CREATE OR REPLACE FUNCTION public.prevent_invalid_request_updates()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
    v_item_status public.item_status;
    v_in_cancel_fn BOOLEAN;
BEGIN
    v_in_cancel_fn :=
        current_user NOT IN ('authenticated', 'anon')
        AND current_setting('giveloop.in_cancel_accepted_request', true) = 'true';

    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.item_id IS DISTINCT FROM OLD.item_id
       OR NEW.requester_id IS DISTINCT FROM OLD.requester_id
       OR NEW.message IS DISTINCT FROM OLD.message
       OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Forbidden: Cannot modify immutable request fields.'
            USING ERRCODE = '42501';
    END IF;

    SELECT status INTO v_item_status
    FROM public.items
    WHERE id = OLD.item_id;

    IF v_in_cancel_fn THEN
        IF OLD.status = 'Accepted'
           AND NEW.status = 'Cancelled'
           AND NEW.auto_declined_by_request_id IS NULL
           AND v_item_status = 'Reserved' THEN
            RETURN NEW;
        END IF;

        IF OLD.status = 'Declined'
           AND OLD.auto_declined_by_request_id IS NOT NULL
           AND NEW.status = 'Pending'
           AND NEW.auto_declined_by_request_id IS NULL
           AND v_item_status = 'Reserved' THEN
            RETURN NEW;
        END IF;

        RAISE EXCEPTION 'Forbidden: Invalid request transition inside cancel_accepted_request.'
            USING ERRCODE = '42501';
    END IF;

    IF v_item_status = 'Given' THEN
        IF current_user NOT IN ('authenticated', 'anon')
           AND OLD.status = 'Pending'
           AND NEW.status = 'Declined'
           AND NEW.auto_declined_by_request_id IS NULL THEN
            RETURN NEW;
        END IF;

        RAISE EXCEPTION 'Forbidden: Requests for a Given item cannot be modified.'
            USING ERRCODE = '42501';
    END IF;

    IF OLD.status = 'Cancelled' THEN
        RAISE EXCEPTION 'Forbidden: Cancelled requests cannot be reopened or modified.'
            USING ERRCODE = '42501';
    END IF;

    IF OLD.status = 'Accepted' THEN
        RAISE EXCEPTION 'Forbidden: Accepted requests can only be cancelled via cancel_accepted_request().'
            USING ERRCODE = '42501';
    END IF;

    IF OLD.status = 'Declined' THEN
        RAISE EXCEPTION 'Forbidden: Declined requests cannot be reopened or modified directly.'
            USING ERRCODE = '42501';
    END IF;

    IF OLD.status = 'Pending' AND NEW.status = 'Accepted' THEN
        IF v_item_status <> 'Available' THEN
            RAISE EXCEPTION 'Forbidden: Requests can only be accepted while the item is Available.'
                USING ERRCODE = '42501';
        END IF;
        IF NEW.auto_declined_by_request_id IS NOT NULL THEN
            RAISE EXCEPTION 'Forbidden: Cannot set auto_declined_by_request_id on an Accepted request.'
                USING ERRCODE = '42501';
        END IF;
        IF EXISTS (
            SELECT 1 FROM public.item_requests r
            WHERE r.item_id = NEW.item_id
              AND r.status = 'Accepted'
              AND r.id <> NEW.id
        ) THEN
            RAISE EXCEPTION 'Forbidden: Another request for this item is already Accepted.'
                USING ERRCODE = '42501';
        END IF;
        RETURN NEW;
    END IF;

    IF OLD.status = 'Pending' AND NEW.status = 'Declined' THEN
        IF NEW.auto_declined_by_request_id IS NULL THEN
            RETURN NEW;
        END IF;

        IF NEW.auto_declined_by_request_id <> NEW.id AND EXISTS (
            SELECT 1 FROM public.item_requests r
            WHERE r.id = NEW.auto_declined_by_request_id
              AND r.item_id = NEW.item_id
              AND r.status = 'Accepted'
        ) THEN
            RETURN NEW;
        END IF;

        RAISE EXCEPTION 'Forbidden: Invalid auto_declined_by_request_id reference.'
            USING ERRCODE = '42501';
    END IF;

    IF NEW.status = 'Cancelled' THEN
        RAISE EXCEPTION 'Forbidden: Only Accepted requests can be cancelled via cancel_accepted_request().'
            USING ERRCODE = '42501';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS prevent_invalid_request_updates ON public.item_requests;
CREATE TRIGGER prevent_invalid_request_updates
    BEFORE UPDATE ON public.item_requests
    FOR EACH ROW EXECUTE FUNCTION public.prevent_invalid_request_updates();

CREATE OR REPLACE FUNCTION public.cancel_accepted_request(p_request_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_caller UUID;
    v_request public.item_requests%ROWTYPE;
    v_item public.items%ROWTYPE;
    v_new_count INTEGER;
    v_reopened_count INTEGER;
BEGIN
    v_caller := auth.uid();
    IF v_caller IS NULL THEN
        RAISE EXCEPTION 'Authentication required.'
            USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_request
    FROM public.item_requests
    WHERE id = p_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request not found.'
            USING ERRCODE = 'P0002';
    END IF;

    SELECT * INTO v_item
    FROM public.items
    WHERE id = v_request.item_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Item not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_item.donor_id <> v_caller THEN
        RAISE EXCEPTION 'Forbidden: Only the item donor can cancel an accepted request.'
            USING ERRCODE = '42501';
    END IF;

    IF v_item.status = 'Given' THEN
        RAISE EXCEPTION 'Forbidden: Cannot cancel an accepted request after the item is Given.'
            USING ERRCODE = '42501';
    END IF;

    IF v_item.status <> 'Reserved' THEN
        RAISE EXCEPTION 'Only a Reserved item''s accepted request can be cancelled.';
    END IF;

    IF v_request.status <> 'Accepted' THEN
        RAISE EXCEPTION 'Only an Accepted request can be cancelled.';
    END IF;

    IF v_item.accepted_cancellation_count >= 2 THEN
        RAISE EXCEPTION 'Cancellation limit reached: an accepted request can only be cancelled 2 times per item.';
    END IF;

    v_new_count := v_item.accepted_cancellation_count + 1;

    PERFORM set_config('giveloop.in_cancel_accepted_request', 'true', true);

    UPDATE public.item_requests
    SET status = 'Cancelled',
        auto_declined_by_request_id = NULL
    WHERE id = p_request_id;

    UPDATE public.item_requests
    SET status = 'Pending',
        auto_declined_by_request_id = NULL
    WHERE item_id = v_item.id
      AND status = 'Declined'
      AND auto_declined_by_request_id = p_request_id;
    GET DIAGNOSTICS v_reopened_count = ROW_COUNT;

    UPDATE public.items
    SET status = 'Available',
        accepted_cancellation_count = v_new_count
    WHERE id = v_item.id;

    PERFORM set_config('giveloop.in_cancel_accepted_request', 'false', true);

    RETURN jsonb_build_object(
        'item_id', v_item.id,
        'request_id', p_request_id,
        'accepted_cancellation_count', v_new_count,
        'remaining_cancellations', 2 - v_new_count,
        'reopened_requests_count', v_reopened_count
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.cancel_accepted_request(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_accepted_request(UUID) TO authenticated;

DROP TRIGGER IF EXISTS set_requests_updated_at ON public.item_requests;
CREATE TRIGGER set_requests_updated_at
    BEFORE UPDATE ON public.item_requests
    FOR EACH ROW EXECUTE FUNCTION public.handle_updated_at();

-- Trigger to automatically set is_reported = true on items when reported
CREATE OR REPLACE FUNCTION public.handle_item_reported()
RETURNS TRIGGER AS $$
BEGIN
    UPDATE public.items
    SET is_reported = true
    WHERE id = NEW.item_id;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS on_item_reported ON public.reports;
CREATE TRIGGER on_item_reported
    AFTER INSERT ON public.reports
    FOR EACH ROW EXECUTE FUNCTION public.handle_item_reported();

-- ==============================================================================
-- 8. Row Level Security (RLS) Policies
-- ==============================================================================

-- Enable RLS on all tables
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.item_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;

-- ------------------------------------------------------------------------------
-- Profiles Policies
-- ------------------------------------------------------------------------------
DROP POLICY IF EXISTS "Public profiles are readable by everyone" ON public.profiles;
CREATE POLICY "Public profiles are readable by everyone"
    ON public.profiles FOR SELECT
    USING (true);

DROP POLICY IF EXISTS "Users can insert their own profile" ON public.profiles;
CREATE POLICY "Users can insert their own profile"
    ON public.profiles FOR INSERT
    WITH CHECK (auth.uid() = id);

DROP POLICY IF EXISTS "Users can update their own profile" ON public.profiles;
CREATE POLICY "Users can update their own profile"
    ON public.profiles FOR UPDATE
    USING (auth.uid() = id)
    WITH CHECK (auth.uid() = id);

-- ------------------------------------------------------------------------------
-- Items Policies
-- ------------------------------------------------------------------------------
DROP POLICY IF EXISTS "Anyone can view available items" ON public.items;
CREATE POLICY "Anyone can view available items"
    ON public.items FOR SELECT
    USING (true);

DROP POLICY IF EXISTS "Authenticated users can create items" ON public.items;
CREATE POLICY "Authenticated users can create items"
    ON public.items FOR INSERT
    TO authenticated
    WITH CHECK (
        auth.uid() = donor_id AND
        EXISTS (SELECT 1 FROM public.profile_contacts WHERE profile_id = auth.uid())
    );

DROP POLICY IF EXISTS "Donors can update their own items" ON public.items;
CREATE POLICY "Donors can update their own items"
    ON public.items FOR UPDATE
    TO authenticated
    USING (auth.uid() = donor_id AND status = 'Available')
    WITH CHECK (auth.uid() = donor_id AND status IN ('Available', 'Reserved'));

DROP POLICY IF EXISTS "Donors can delete their own items" ON public.items;
CREATE POLICY "Donors can delete their own items"
    ON public.items FOR DELETE
    TO authenticated
    USING (auth.uid() = donor_id);

-- ------------------------------------------------------------------------------
-- Item Requests Policies
-- ------------------------------------------------------------------------------
DROP POLICY IF EXISTS "Requesters and donors can view requests" ON public.item_requests;
CREATE POLICY "Requesters and donors can view requests"
    ON public.item_requests FOR SELECT
    TO authenticated
    USING (
        auth.uid() = requester_id OR
        auth.uid() IN (SELECT donor_id FROM public.items WHERE public.items.id = item_requests.item_id)
    );

DROP POLICY IF EXISTS "Authenticated users can create requests" ON public.item_requests;
CREATE POLICY "Authenticated users can create requests"
    ON public.item_requests FOR INSERT
    TO authenticated
    WITH CHECK (
        auth.uid() = requester_id AND
        auth.uid() NOT IN (SELECT donor_id FROM public.items WHERE public.items.id = item_requests.item_id) AND
        EXISTS (SELECT 1 FROM public.profile_contacts WHERE profile_id = auth.uid())
    );

DROP POLICY IF EXISTS "Donors and requesters can update requests" ON public.item_requests;

-- Only the item's donor can update a request (accept, decline, or any other change).
-- Requesters cannot update their own requests after creation, which prevents a
-- requester from flipping their own Pending request to Accepted.
DROP POLICY IF EXISTS "Donors can update requests for their items" ON public.item_requests;
CREATE POLICY "Donors can update requests for their items"
    ON public.item_requests FOR UPDATE
    TO authenticated
    USING (
        status = 'Pending'
        AND auth.uid() IN (SELECT donor_id FROM public.items WHERE public.items.id = item_requests.item_id)
    )
    WITH CHECK (
        status IN ('Accepted', 'Declined')
        AND auth.uid() IN (SELECT donor_id FROM public.items WHERE public.items.id = item_requests.item_id)
    );

-- ------------------------------------------------------------------------------
-- Reports Policies
-- ------------------------------------------------------------------------------
DROP POLICY IF EXISTS "Authenticated users can submit reports" ON public.reports;
CREATE POLICY "Authenticated users can submit reports"
    ON public.reports FOR INSERT
    TO authenticated
    WITH CHECK (
        auth.uid() = reporter_id AND
        auth.uid() NOT IN (SELECT donor_id FROM public.items WHERE public.items.id = reports.item_id)
    );

DROP POLICY IF EXISTS "Users can view their own reports" ON public.reports;
CREATE POLICY "Users can view their own reports"
    ON public.reports FOR SELECT
    TO authenticated
    USING (auth.uid() = reporter_id);

-- ==============================================================================
-- 9. Storage Bucket Configuration for Item Images
-- ==============================================================================
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'item-images',
    'item-images',
    true,
    5242880, -- 5MB in bytes
    ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/jpg']
)
ON CONFLICT (id) DO UPDATE SET
    public = true,
    file_size_limit = 5242880,
    allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/jpg'];

-- Storage bucket RLS policies
DROP POLICY IF EXISTS "Public read access for item images" ON storage.objects;
CREATE POLICY "Public read access for item images"
    ON storage.objects FOR SELECT
    USING (bucket_id = 'item-images');

DROP POLICY IF EXISTS "Authenticated users can upload item images" ON storage.objects;
CREATE POLICY "Authenticated users can upload item images"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (bucket_id = 'item-images');

DROP POLICY IF EXISTS "Users can delete their own item images" ON storage.objects;
CREATE POLICY "Users can delete their own item images"
    ON storage.objects FOR DELETE
    TO authenticated
    USING (bucket_id = 'item-images' AND auth.uid() = owner);
