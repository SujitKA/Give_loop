"use server";

import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { itemSchema, type ItemFormData } from "@/lib/validations";

export interface UpdateItemResult {
  success: boolean;
  error?: string;
}

/**
 * Update editable fields of an existing Available item owned by the signed-in donor.
 * Never modifies donor_id, status, is_reported, id, or created_at.
 * Defense in depth:
 *   1. Validates input with the shared itemSchema (requires 1-4 image URLs).
 *   2. Checks authenticated user owns the item and status is Available.
 *   3. Scopes UPDATE with .eq("donor_id", user.id).eq("status", "Available").
 *   4. Database RLS policy and BEFORE UPDATE trigger act as the final guard.
 */
export async function updateItemAction(
  itemId: string,
  input: ItemFormData
): Promise<UpdateItemResult> {
  if (!itemId) {
    return { success: false, error: "Invalid item ID." };
  }

  const parsed = itemSchema.safeParse(input);
  if (!parsed.success) {
    return {
      success: false,
      error: parsed.error.issues[0]?.message || "Invalid item details.",
    };
  }

  if (parsed.data.images.length === 0) {
    return {
      success: false,
      error: "Please keep at least one image for your listing.",
    };
  }

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { success: false, error: "You must be signed in to edit an item." };
  }

  // Explicit ownership and status check before updating
  const { data: existing, error: fetchError } = await supabase
    .from("items")
    .select("id, donor_id, status")
    .eq("id", itemId)
    .single();

  if (fetchError || !existing || existing.donor_id !== user.id) {
    return {
      success: false,
      error: "Item not found or you are not authorized to edit it.",
    };
  }

  if (existing.status === "Given") {
    return {
      success: false,
      error: "Given items are read-only and cannot be edited.",
    };
  }

  if (existing.status !== "Available") {
    return {
      success: false,
      error: `Only Available items can be edited (current status: ${existing.status}).`,
    };
  }

  // Update only editable fields; never send donor_id, status, or is_reported
  const { data: updated, error: updateError } = await supabase
    .from("items")
    .update({
      title: parsed.data.title.trim(),
      description: parsed.data.description.trim(),
      category: parsed.data.category,
      condition: parsed.data.condition,
      city: parsed.data.city.trim(),
      images: parsed.data.images,
    })
    .eq("id", itemId)
    .eq("donor_id", user.id)
    .eq("status", "Available")
    .select("id")
    .single();

  if (updateError || !updated) {
    return {
      success: false,
      error: updateError?.message || "Could not update item. Please try again.",
    };
  }

  revalidatePath("/");
  revalidatePath(`/items/${itemId}`);
  revalidatePath("/dashboard");
  revalidatePath(`/dashboard/manage/${itemId}`);
  revalidatePath(`/dashboard/edit/${itemId}`);

  return { success: true };
}
