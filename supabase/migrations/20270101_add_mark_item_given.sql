-- ======================================================================================
-- Function: mark_item_as_given(item_id UUID)
-- Purpose: Mark a Reserved item as "Given" and decline all its pending requests.
-- Only the item's donor may run this. Enforced with an explicit guard inside the
-- SECURITY DEFINER function and the prevent_invalid_item_updates trigger on items.
-- ======================================================================================

CREATE OR REPLACE FUNCTION public.mark_item_as_given(item_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_donor_id UUID;
    v_status public.item_status;
BEGIN
    -- 1. Fetch the item's donor_id and status
    SELECT i.donor_id, i.status
      INTO v_donor_id, v_status
      FROM public.items AS i
     WHERE i.id = mark_item_as_given.item_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Item not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- 2. Explicit guard: only the authenticated donor may run this
    IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM v_donor_id THEN
        RAISE EXCEPTION 'Forbidden: You are not the donor of this item.'
            USING ERRCODE = '42501';
    END IF;

    -- 3. Only Reserved items can be marked as Given
    IF v_status <> 'Reserved' THEN
        RAISE EXCEPTION 'Only Reserved items can be marked as Given.'
            USING ERRCODE = '22023';
    END IF;

    -- 4. Mark the item as Given
    UPDATE public.items AS i
       SET status = 'Given',
           updated_at = timezone('utc'::text, now())
     WHERE i.id = mark_item_as_given.item_id;

    -- 5. Decline all pending requests for this item
    UPDATE public.item_requests AS r
       SET status = 'Declined',
           updated_at = timezone('utc'::text, now())
     WHERE r.item_id = mark_item_as_given.item_id
       AND r.status = 'Pending';

    RETURN 'Item marked as Given. All pending requests have been declined.';
END;
$$;

REVOKE ALL ON FUNCTION public.mark_item_as_given(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_item_as_given(UUID) TO authenticated;
