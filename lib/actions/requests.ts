"use server";

import { createClient } from "@/lib/supabase/server";
import { requestSchema, reportSchema } from "@/lib/validations";
import { revalidatePath } from "next/cache";

export interface RequestActionResult {
  error?: string;
  success?: boolean;
}

export interface MarkAsGivenResult {
  success: boolean;
  error?: string;
  message?: string;
}

export interface CancelAcceptedResult {
  success: boolean;
  error?: string;
  acceptedCancellationCount?: number;
  remainingCancellations?: number;
  reopenedRequestsCount?: number;
}

export interface DeleteItemResult {
  success: boolean;
  error?: string;
}

export async function createItemRequestAction(
  prevState: RequestActionResult | null,
  formData: FormData
): Promise<RequestActionResult> {
  const itemId = formData.get("itemId") as string;
  const message = formData.get("message") as string;

  const validation = requestSchema.safeParse({ message });
  if (!validation.success) {
    return { error: validation.error.issues[0]?.message || "Invalid request message" };
  }

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { error: "You must be signed in to request an item" };
  }

  // Check if item exists and user is not donor
  const { data: item } = await supabase
    .from("items")
    .select("donor_id, status")
    .eq("id", itemId)
    .single();

  if (item && item.donor_id === user.id) {
    return { error: "You cannot request your own donation" };
  }

  if (item && item.status !== "Available") {
    return { error: "This item is no longer available" };
  }

  // Insert request
  const { error } = await supabase.from("item_requests").insert({
    item_id: itemId,
    requester_id: user.id,
    message: message.trim(),
    status: "Pending",
  });

  if (error) {
    if (error.code === "23505") {
      return { error: "You have already sent a request for this item" };
    }
    return { error: error.message };
  }

  revalidatePath(`/items/${itemId}`);
  revalidatePath("/dashboard");
  return { success: true };
}

export async function updateRequestAction(
  prevState: RequestActionResult | null,
  formData: FormData
): Promise<RequestActionResult> {
  const requestId = formData.get("requestId") as string;
  const action = formData.get("action") as string; // "accept" or "decline"

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { error: "You must be signed in to manage requests" };
  }

  // Fetch the request and verify the current user is the item's donor
  const { data: request } = await supabase
    .from("item_requests")
    .select("*, item:items(donor_id, status)")
    .eq("id", requestId)
    .single();

  if (!request) {
    return { error: "Request not found" };
  }

  if (request.item.donor_id !== user.id) {
    return { error: "You are not authorized to manage this request" };
  }

  if (action === "accept") {
    if (request.status !== "Pending") {
      return { error: "Only pending requests can be accepted" };
    }

    if (request.item.status !== "Available") {
      return { error: "This item is no longer available" };
    }

    // Accept this request
    const { error } = await supabase
      .from("item_requests")
      .update({ status: "Accepted" })
      .eq("id", requestId);

    if (error) {
      return { error: error.message };
    }

    // Mark the item as Reserved
    const { error: itemUpdateError } = await supabase
      .from("items")
      .update({ status: "Reserved" })
      .eq("id", request.item_id);

    if (itemUpdateError) {
      return { error: itemUpdateError.message };
    }

    // Decline all other pending requests for this item and record which accept caused it
    // so only these auto-declined rows return to Pending if this accept is cancelled.
    const { error: siblingError } = await supabase
      .from("item_requests")
      .update({
        status: "Declined",
        auto_declined_by_request_id: requestId,
      })
      .eq("item_id", request.item_id)
      .eq("status", "Pending")
      .neq("id", requestId);

    if (siblingError) {
      return { error: siblingError.message };
    }
  } else if (action === "decline") {
    if (request.status !== "Pending") {
      return { error: "Only pending requests can be declined" };
    }

    // Manual decline leaves auto_declined_by_request_id = NULL so it will never reopen on cancel
    const { error } = await supabase
      .from("item_requests")
      .update({ status: "Declined" })
      .eq("id", requestId);

    if (error) {
      return { error: error.message };
    }
  } else {
    return { error: "Invalid action" };
  }

  revalidatePath("/");
  revalidatePath("/dashboard");
  revalidatePath(`/dashboard/manage/${request.item_id}`);
  revalidatePath(`/items/${request.item_id}`);
  return { success: true };
}

export async function createReportAction(
  prevState: RequestActionResult | null,
  formData: FormData
): Promise<RequestActionResult> {
  const itemId = formData.get("itemId") as string;
  const reason = formData.get("reason") as string;

  const validation = reportSchema.safeParse({ reason });
  if (!validation.success) {
    return { error: validation.error.issues[0]?.message || "Invalid report reason" };
  }

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { error: "You must be signed in to submit a report" };
  }

  const { error } = await supabase.from("reports").insert({
    item_id: itemId,
    reporter_id: user.id,
    reason: reason.trim(),
  });

  if (error) {
    if (error.code === "23505") {
      return { error: "You have already reported this listing" };
    }
    return { error: error.message };
  }

  revalidatePath(`/items/${itemId}`);
  return { success: true };
}

/**
 * Mark an item as "Given" and decline all its pending requests.
 * Only the item's donor may run this.
 * RLS and an explicit guard enforce this.
 */
export async function markItemGivenAction(itemId: string): Promise<MarkAsGivenResult> {
  const supabase = await createClient();

  // Fetch the item to verify donor_id
  const { data: item, error: itemError } = await supabase
    .from("items")
    .select("donor_id")
    .eq("id", itemId)
    .single();

  if (itemError) {
    return { success: false, error: itemError.message };
  }

  // Explicit guard: only the donor may run this
  const { data: { user } } = await supabase.auth.getUser();
  if (!user || item.donor_id !== user.id) {
    return { success: false, error: "Forbidden: You are not the donor of this item." };
  }

  // Run the database function
  const { data, error } = await supabase.rpc("mark_item_as_given", { item_id: itemId });

  if (error) {
    return { success: false, error: error.message };
  }

  revalidatePath("/dashboard");
  return { success: true, message: data as string };
}

/**
 * Cancel an Accepted request using the atomic database function.
 * Enforces owner check, non-Given status, max 2 cancellations per item,
 * immediate phone access revocation, and restores only auto-declined siblings.
 */
export async function cancelAcceptedRequestAction(
  requestId: string
): Promise<CancelAcceptedResult> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { success: false, error: "You must be signed in to cancel a request." };
  }

  const { data, error } = await supabase.rpc("cancel_accepted_request", {
    p_request_id: requestId,
  });

  if (error) {
    return { success: false, error: error.message };
  }

  const payload = data as {
    item_id: string;
    accepted_cancellation_count: number;
    remaining_cancellations: number;
    reopened_requests_count: number;
  };

  revalidatePath("/");
  revalidatePath("/dashboard");
  if (payload?.item_id) {
    revalidatePath(`/dashboard/manage/${payload.item_id}`);
    revalidatePath(`/items/${payload.item_id}`);
  }

  return {
    success: true,
    acceptedCancellationCount: payload?.accepted_cancellation_count,
    remainingCancellations: payload?.remaining_cancellations,
    reopenedRequestsCount: payload?.reopened_requests_count,
  };
}

/**
 * Permanently delete a listing and its associated images.
 * Authorization is enforced via RLS.
 */
export async function deleteItemAction(itemId: string): Promise<DeleteItemResult> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { success: false, error: "You must be signed in to delete a listing." };
  }

  // 1. Fetch item to get donor_id and image paths
  const { data: item, error: fetchError } = await supabase
    .from("items")
    .select("donor_id, images")
    .eq("id", itemId)
    .single();

  if (fetchError || !item) {
    return { success: false, error: "Item not found." };
  }

  if (item.donor_id !== user.id) {
    return { success: false, error: "Forbidden: You do not own this listing." };
  }

  // 2. Delete images from storage if they exist
  if (item.images && item.images.length > 0) {
    const filePaths = item.images.map((url: string) => {
      // Extract the path after 'item-images/'
      // URL format: https://.../storage/v1/object/public/item-images/item-images/filename.webp
      // or similar. We need the path relative to the bucket.
      const parts = url.split("/item-images/");
      return parts.length > 1 ? `item-images/${parts[parts.length - 1]}` : null;
    }).filter(Boolean) as string[];

    if (filePaths.length > 0) {
      await supabase.storage.from("item-images").remove(filePaths);
    }
  }

  // 3. Delete item from database
  const { error: deleteError, count } = await supabase
    .from("items")
    .delete({ count: "exact" })
    .eq("id", itemId);

  if (deleteError) {
    return { success: false, error: deleteError.message };
  }

  if (count === 0) {
    return {
      success: false,
      error: "nothing deleted (you may not have permission or the item does not exist)",
    };
  }

  revalidatePath("/");
  revalidatePath("/dashboard");
  return { success: true };
}
