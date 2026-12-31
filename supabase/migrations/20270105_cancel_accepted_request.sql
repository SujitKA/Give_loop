-- ==============================================================================
-- GiveLoop - Migration 2 of 2: Cancel Accepted Request (max 2 per item)
-- Prerequisite: Run 20270104_add_cancelled_request_status.sql first.
--
-- Rules enforced:
--   1. Donors can cancel an Accepted request at most 2 times per item.
--   2. Never allowed after the item is Given.
--   3. One atomic SECURITY DEFINER function: public.cancel_accepted_request(UUID)
--      - Sets the Accepted request to 'Cancelled' (immediately revoking phone access).
--      - Restores ONLY requests auto-declined by that specific accept back to 'Pending'.
--      - Manually declined requests stay 'Declined'.
--      - The Cancelled request stays 'Cancelled' (never reopens).
--      - Sets the item back to 'Available' and increments accepted_cancellation_count.
--   4. Donors cannot reset/edit accepted_cancellation_count or bypass the function
--      by updating items.status or item_requests.status directly.
--   5. profile_contacts SELECT policy strictly requires r.status = 'Accepted', so
--      'Cancelled' gives zero phone access.
-- ==============================================================================

-- 1. Cancellation counter on public.items (hard range 0..2)
ALTER TABLE public.items
    ADD COLUMN IF NOT EXISTS accepted_cancellation_count INTEGER NOT NULL DEFAULT 0;

ALTER TABLE public.items
    DROP CONSTRAINT IF EXISTS items_accepted_cancellation_count_range;
ALTER TABLE public.items
    ADD CONSTRAINT items_accepted_cancellation_count_range
    CHECK (accepted_cancellation_count BETWEEN 0 AND 2);

-- 2. Track which accepted request caused a sibling request to be auto-declined
ALTER TABLE public.item_requests
    ADD COLUMN IF NOT EXISTS auto_declined_by_request_id UUID NULL
    REFERENCES public.item_requests(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_requests_auto_declined_by
    ON public.item_requests(auto_declined_by_request_id)
    WHERE auto_declined_by_request_id IS NOT NULL;

-- 3. Update items BEFORE UPDATE trigger:
--    - Preserves all rules from 20270102_protect_item_edits.sql
--    - Protects accepted_cancellation_count from direct edits/resets
--    - Allows Reserved -> Available ONLY inside cancel_accepted_request()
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

    -- Owner can never be changed
    IF NEW.donor_id IS DISTINCT FROM OLD.donor_id THEN
        RAISE EXCEPTION 'Forbidden: Cannot change the owner of an item.'
            USING ERRCODE = '42501';
    END IF;

    -- Identity and creation timestamp are immutable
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

    -- Counter can ONLY increment by 1 inside cancel_accepted_request()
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

    -- Allow the nested on_item_reported trigger to set is_reported = true
    -- without altering any other column (including on Reserved/Given items).
    IF pg_trigger_depth() > 1
       AND NEW.is_reported = true
       AND NOT v_content_changed
       AND NEW.status IS NOT DISTINCT FROM OLD.status
       AND NEW.accepted_cancellation_count IS NOT DISTINCT FROM OLD.accepted_cancellation_count THEN
        RETURN NEW;
    END IF;

    -- Prevent direct tampering with is_reported
    IF NEW.is_reported IS DISTINCT FROM OLD.is_reported THEN
        RAISE EXCEPTION 'Forbidden: Cannot modify is_reported directly.'
            USING ERRCODE = '42501';
    END IF;

    -- Given items are completely read-only
    IF OLD.status = 'Given' THEN
        RAISE EXCEPTION 'Forbidden: Given items are read-only and cannot be modified.'
            USING ERRCODE = '42501';
    END IF;

    -- Reserved items:
    --   - Reserved -> Given (status-only, e.g. mark_item_as_given)
    --   - Reserved -> Available ONLY via cancel_accepted_request() (+1 counter)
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

    -- Available items: either edit content (keeping status Available)
    -- or perform a status-only transition Available -> Reserved.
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

-- 4. Tighten item_requests RLS UPDATE policy:
--    Donors may only directly update Pending requests (Accept / Decline).
--    Accepted, Declined, and Cancelled requests cannot be edited directly.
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

-- 5. BEFORE UPDATE trigger on public.item_requests to stop all direct bypasses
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

    -- Immutable columns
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

    -- Trusted internal path inside cancel_accepted_request()
    IF v_in_cancel_fn THEN
        -- Accepted -> Cancelled
        IF OLD.status = 'Accepted'
           AND NEW.status = 'Cancelled'
           AND NEW.auto_declined_by_request_id IS NULL
           AND v_item_status = 'Reserved' THEN
            RETURN NEW;
        END IF;

        -- Auto-declined sibling: Declined -> Pending (only if linked to an accepted request)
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

    -- Never allow direct user updates on a Given item
    IF v_item_status = 'Given' THEN
        -- Allow mark_item_as_given (SECURITY DEFINER) to decline remaining Pending requests
        IF current_user NOT IN ('authenticated', 'anon')
           AND OLD.status = 'Pending'
           AND NEW.status = 'Declined'
           AND NEW.auto_declined_by_request_id IS NULL THEN
            RETURN NEW;
        END IF;

        RAISE EXCEPTION 'Forbidden: Requests for a Given item cannot be modified.'
            USING ERRCODE = '42501';
    END IF;

    -- Cancelled, Accepted, and Declined requests cannot be changed directly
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

    -- Pending -> Accepted: only while item is Available and no other Accepted request exists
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

    -- Pending -> Declined:
    --   - Manual decline: auto_declined_by_request_id IS NULL
    --   - Auto-decline on accept: auto_declined_by_request_id must reference an Accepted request on the same item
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

    -- Pending -> Cancelled is never allowed (use Decline instead)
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

-- 6. Re-affirm profile_contacts SELECT policy:
--    Phone access requires r.status = 'Accepted' ONLY. 'Cancelled' gives zero access.
DROP POLICY IF EXISTS "Contacts are readable by owner or accepted counterpart" ON public.profile_contacts;
CREATE POLICY "Contacts are readable by owner or accepted counterpart"
    ON public.profile_contacts FOR SELECT
    TO authenticated
    USING (
        auth.uid() = profile_id OR
        auth.uid() IN (
            SELECT r.requester_id
            FROM public.item_requests r
            JOIN public.items i ON r.item_id = i.id
            WHERE i.donor_id = profile_contacts.profile_id
              AND r.status = 'Accepted'
            UNION
            SELECT i.donor_id
            FROM public.item_requests r
            JOIN public.items i ON r.item_id = i.id
            WHERE r.requester_id = profile_contacts.profile_id
              AND r.status = 'Accepted'
        )
    );

-- 7. Single atomic DB function to cancel an accepted request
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

    -- Lock request row first
    SELECT * INTO v_request
    FROM public.item_requests
    WHERE id = p_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Lock parent item row
    SELECT * INTO v_item
    FROM public.items
    WHERE id = v_request.item_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Item not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Only the item's donor can cancel
    IF v_item.donor_id <> v_caller THEN
        RAISE EXCEPTION 'Forbidden: Only the item donor can cancel an accepted request.'
            USING ERRCODE = '42501';
    END IF;

    -- Never after the item is Given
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

    -- Enforce max 2 cancellations per item
    IF v_item.accepted_cancellation_count >= 2 THEN
        RAISE EXCEPTION 'Cancellation limit reached: an accepted request can only be cancelled 2 times per item.';
    END IF;

    v_new_count := v_item.accepted_cancellation_count + 1;

    -- Enable trusted transaction-local flag for the update triggers
    PERFORM set_config('giveloop.in_cancel_accepted_request', 'true', true);

    -- 1. Mark the accepted request as Cancelled (immediately revokes phone access)
    UPDATE public.item_requests
    SET status = 'Cancelled',
        auto_declined_by_request_id = NULL
    WHERE id = p_request_id;

    -- 2. Restore ONLY requests that were auto-declined because of this accepted request.
    --    Manually declined requests (auto_declined_by_request_id IS NULL) stay Declined.
    --    The Cancelled request itself stays Cancelled and never reopens.
    UPDATE public.item_requests
    SET status = 'Pending',
        auto_declined_by_request_id = NULL
    WHERE item_id = v_item.id
      AND status = 'Declined'
      AND auto_declined_by_request_id = p_request_id;
    GET DIAGNOSTICS v_reopened_count = ROW_COUNT;

    -- 3. Reopen the item as Available and increment the cancellation counter
    UPDATE public.items
    SET status = 'Available',
        accepted_cancellation_count = v_new_count
    WHERE id = v_item.id;

    -- Clear flag immediately before returning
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
