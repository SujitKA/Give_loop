import React from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { Lock, ChevronLeft } from "lucide-react";
import { createClient } from "@/lib/supabase/server";
import { ItemForm } from "@/components/forms/ItemForm";
import { Button } from "@/components/ui/Button";
import type { Item } from "@/types/database";

interface EditItemPageProps {
  params: Promise<{ itemId: string }>;
}

export default async function EditItemPage({ params }: EditItemPageProps) {
  const { itemId } = await params;
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    redirect(`/login?redirectTo=/dashboard/edit/${itemId}`);
  }

  const { data: item, error } = await supabase
    .from("items")
    .select("*")
    .eq("id", itemId)
    .single();

  // Explicit ownership check: return 404 if missing or owned by someone else
  if (error || !item || item.donor_id !== user.id) {
    notFound();
  }

  if (item.status !== "Available") {
    return (
      <div className="min-h-screen bg-slate-50 dark:bg-slate-950 px-4 py-12 flex items-center justify-center">
        <div className="max-w-md w-full bg-white dark:bg-slate-900 rounded-3xl border border-slate-200 dark:border-slate-800 p-8 text-center shadow-sm space-y-4">
          <div className="w-14 h-14 rounded-2xl bg-slate-100 dark:bg-slate-800 text-slate-500 dark:text-slate-400 flex items-center justify-center mx-auto">
            <Lock className="w-7 h-7" />
          </div>
          <h1 className="text-xl font-bold text-slate-900 dark:text-white">
            This listing can&apos;t be edited
          </h1>
          <p className="text-sm text-slate-600 dark:text-slate-400">
            Only <span className="font-medium">Available</span> items can be
            edited. This item is currently{" "}
            <span className="font-medium">{item.status}</span>
            {item.status === "Given" ? " and is permanently read-only." : "."}
          </p>
          <div className="flex flex-col gap-2 pt-2">
            <Link href={`/items/${item.id}`} className="w-full block">
              <Button className="w-full py-2.5 gap-1.5">
                <ChevronLeft className="w-4 h-4" />
                Back to Item
              </Button>
            </Link>
            <Link href="/dashboard" className="w-full block">
              <Button variant="outline" className="w-full py-2.5">
                Go to My Dashboard
              </Button>
            </Link>
          </div>
        </div>
      </div>
    );
  }

  return <ItemForm mode="edit" initialItem={item as Item} />;
}
