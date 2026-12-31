import { createClient } from "@/lib/supabase/server";
import type { Item } from "@/types/database";

export interface ItemFilters {
  category?: string;
  condition?: string;
  city?: string;
  q?: string;
  sort?: "newest" | "oldest";
}

export async function getItems(filters: ItemFilters = {}): Promise<Item[]> {
  const supabase = await createClient();

  let query = supabase
    .from("items")
    .select("*, donor:profiles(*, contact:profile_contacts(*), demo:demo_users(profile_id))");

  if (filters.category && filters.category !== "all") {
    query = query.eq("category", filters.category);
  }

  if (filters.condition && filters.condition !== "all") {
    query = query.eq("condition", filters.condition);
  }

  if (filters.city && filters.city !== "all") {
    query = query.eq("city", filters.city);
  }

  if (filters.q) {
    const searchTerm = filters.q.trim();
    query = query.or(`title.ilike.%${searchTerm}%,description.ilike.%${searchTerm}%`);
  }

  const isAscending = filters.sort === "oldest";
  query = query.order("created_at", { ascending: isAscending });

  const { data, error } = await query;

  if (!error && data && data.length > 0) {
    return (data as any[]).map(item => ({
      ...item,
      donor: item.donor ? {
        ...item.donor,
        is_demo: !!item.donor.demo
      } : undefined
    })) as Item[];
  }

  if (error) throw error;

  return [];
}

export async function getItemById(id: string): Promise<Item | null> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("items")
    .select("*, donor:profiles(*, contact:profile_contacts(*), demo:demo_users(profile_id))")
    .eq("id", id)
    .single();

  if (!error && data) {
    const item = data as any;
    return {
      ...item,
      donor: item.donor ? {
        ...item.donor,
        is_demo: !!item.donor.demo
      } : undefined
    } as Item;
  }

  if (error) throw error;

  return null;
}
