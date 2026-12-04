"use server";

import { createClient } from "@/lib/supabase/server";
import { requestSchema, reportSchema } from "@/lib/validations";
import { revalidatePath } from "next/cache";

export interface RequestActionResult {
  error?: string;
  success?: boolean;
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
    // Accept this request
    const { error } = await supabase
      .from("item_requests")
      .update({ status: "Accepted" })
      .eq("id", requestId);

    if (error) {
      return { error: error.message };
    }

    // Mark the item as Reserved
    await supabase
      .from("items")
      .update({ status: "Reserved" })
      .eq("id", request.item_id);

    // Decline all other pending requests for this item
    await supabase
      .from("item_requests")
      .update({ status: "Declined" })
      .eq("item_id", request.item_id)
      .eq("status", "Pending")
      .neq("id", requestId);
  } else if (action === "decline") {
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
