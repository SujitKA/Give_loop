-- ==============================================================================
-- GiveLoop - Protect Item Edits (RLS + Trigger)
-- Rules:
--   1. Only the item's donor can update their item while it is Available.
--   2. Owner (donor_id), id, and created_at can never be changed.
--   3. Given items are completely read-only (status and all fields locked).
--      Exception: the nested on_item_reported trigger may set is_reported = true
--      without changing any other column.
--   4. Reserved items may only transition status Reserved -> Given (e.g. via
--      mark_item_as_given SECURITY DEFINER), with no other field changes.
--   5. Available items allow content edits (keeping status = Available) OR a
--      status-only transition Available -> Reserved (accepting a request).
--   6. DELETE policy is intentionally unchanged so donors can still delete items.
-- ==============================================================================

-- 1. Tighten UPDATE RLS policy on public.items
DROP POLICY IF EXISTS "Donors can update their own items" ON public.items;
CREATE POLICY "Donors can update their own items"
    ON public.items FOR UPDATE
    TO authenticated
    USING (auth.uid() = donor_id AND status = 'Available')
    WITH CHECK (auth.uid() = donor_id AND status IN ('Available', 'Reserved'));

-- 2. BEFORE UPDATE trigger to enforce immutability & valid status transitions
CREATE OR REPLACE FUNCTION public.prevent_invalid_item_updates()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
    v_content_changed BOOLEAN;
BEGIN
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

    -- Allow the nested on_item_reported trigger to set is_reported = true
    -- without altering any other column (including on Reserved/Given items).
    IF pg_trigger_depth() > 1
       AND NEW.is_reported = true
       AND NOT v_content_changed
       AND NEW.status IS NOT DISTINCT FROM OLD.status THEN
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

    -- Reserved items may only transition status Reserved -> Given (no content edits)
    IF OLD.status = 'Reserved' THEN
        IF NEW.status = 'Given' AND NOT v_content_changed THEN
            RETURN NEW;
        END IF;
        RAISE EXCEPTION 'Forbidden: Reserved items cannot be edited; only marking as Given is allowed.'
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
