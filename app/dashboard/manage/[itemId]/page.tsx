import React from "react";
import { notFound, redirect } from "next/navigation";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { Button } from "@/components/ui/Button";
import { updateRequestAction } from "@/lib/actions/requests";
import { ChevronLeft, Mail, User, Clock, MapPin, Phone } from "lucide-react";
import { Badge } from "@/components/ui/Badge";
import { formatRelativeTime } from "@/lib/utils";

async function getManageData(itemId: string, donorId: string) {
  const supabase = await createClient();

  const { data: item, error: itemError } = await supabase
    .from("items")
    .select("*, donor:profiles(full_name, city, phone)")
    .eq("id", itemId)
    .single();

  if (itemError || !item) return null;
  if (item.donor_id !== donorId) return null;

  const { data: requests } = await supabase
    .from("item_requests")
    .select(
      "*, requester:profiles(full_name, city, phone)"
    )
    .eq("item_id", itemId)
    .order("created_at", { ascending: true });

  return { item, requests: requests || [] };
}

export default async function ManageItemPage({
  params,
}: {
  params: Promise<{ itemId: string }>;
}) {
  const { itemId } = await params;
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    redirect("/login?redirectTo=/dashboard");
  }

  const data = await getManageData(itemId, user.id);

  if (!data) {
    notFound();
  }

  const { item, requests } = data;
  const pendingRequests = requests.filter((r) => r.status === "Pending");

  const handleManageRequest = async (formData: FormData): Promise<void> => {
    "use server";
    // Form actions pass only FormData; prevState defaults to null
    await updateRequestAction(null as any, formData);
  };

  return (
    <div className="min-h-screen bg-slate-50 dark:bg-slate-950 px-4 py-8">
      <div className="max-w-3xl mx-auto">
        {/* Header */}
        <div className="flex items-center justify-between mb-8">
          <Link
            href="/dashboard"
            className="flex items-center gap-2 text-sm font-medium text-emerald-600 dark:text-emerald-400 hover:underline"
          >
            <ChevronLeft className="w-4 h-4" />
            Back to Dashboard
          </Link>
          <div className="flex items-center gap-2">
            <Badge
              variant={
                item.status === "Available"
                  ? "success"
                  : item.status === "Reserved"
                  ? "warning"
                  : "default"
              }
            >
              {item.status}
            </Badge>
          </div>
        </div>

        <div className="bg-white dark:bg-slate-900 rounded-3xl border border-slate-200 dark:border-slate-800 p-6 shadow-sm">
          {/* Item Info */}
          <div className="mb-6">
            <h1 className="text-xl font-bold text-slate-900 dark:text-white mb-1">
              {item.title}
            </h1>
            <div className="flex items-center gap-4 text-xs text-slate-500 dark:text-slate-400">
              <div className="flex items-center gap-1">
                <MapPin className="w-3 h-3 shrink-0" />
                <span>{item.city}</span>
              </div>
              <div className="flex items-center gap-1">
                <Clock className="w-3 h-3 shrink-0" />
                <span>{formatRelativeTime(item.created_at)}</span>
              </div>
            </div>
          </div>

          {/* Pending Requests */}
          <div className="space-y-3">
            <h2 className="text-sm font-semibold text-slate-900 dark:text-white">
              Pending Requests ({pendingRequests.length})
            </h2>

            {pendingRequests.length === 0 ? (
              <div className="flex flex-col items-center justify-center py-10 text-center">
                <span className="text-slate-400">No pending requests yet.</span>
              </div>
            ) : (
              pendingRequests.map((req) => {
                const requester = req.requester as any;
                return (
                  <div
                    key={req.id}
                    className="p-4 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800/50 flex flex-col sm:flex-row sm:items-center justify-between gap-4"
                  >
                    <div className="flex flex-col sm:flex-row sm:items-center gap-3 w-full sm:w-auto">
                      <div className="w-10 h-10 rounded-full bg-emerald-100 dark:bg-emerald-900/30 text-emerald-600 dark:text-emerald-400 flex items-center justify-center font-bold text-sm shrink-0">
                        {requester?.full_name?.[0]?.toUpperCase() || "U"}
                      </div>
                      <div className="flex-1 min-w-0">
                        <div className="flex items-center gap-2">
                          <span className="text-sm font-medium text-slate-900 dark:text-white truncate">
                            {requester?.full_name || "Unknown User"}
                          </span>
                          <span className="text-[10px] text-slate-500 dark:text-slate-400 uppercase tracking-wider">
                            {req.status}
                          </span>
                        </div>
                        <div className="flex items-center gap-1 text-xs text-slate-500 dark:text-slate-400 mt-1">
                          {requester?.city && (
                            <>
                              <MapPin className="w-3 h-3 shrink-0" />
                              <span>{requester.city}</span>
                            </>
                          )}
                        </div>
                        <div className="text-xs text-slate-500 dark:text-slate-400 mt-1">
                          "{req.message}"
                        </div>
                      </div>
                    </div>

                    <form
                      action={handleManageRequest}
                      className="flex flex-col sm:flex-row gap-2 sm:gap-0 w-full sm:w-auto"
                    >
                      <input type="hidden" name="requestId" value={req.id} />
                      <Button
                        type="submit"
                        name="action"
                        value="accept"
                        className="flex-1 bg-emerald-600 hover:bg-emerald-700 text-white py-2.5 text-sm font-medium rounded-lg transition-colors"
                      >
                        <Mail className="w-4 h-4 mr-1.5" /> Accept
                      </Button>
                      <Button
                        type="submit"
                        name="action"
                        value="decline"
                        variant="outline"
                        className="flex-1 py-2.5 text-sm font-medium rounded-lg transition-colors"
                      >
                        Decline
                      </Button>
                    </form>
                  </div>
                );
              })
            )}
          </div>

          {/* Donor contact reveal note */}
          <div className="mt-6 pt-6 border-t border-slate-200 dark:border-slate-800 bg-slate-50 dark:bg-slate-800/50 rounded-2xl p-4">
            <h3 className="text-xs font-semibold text-slate-500 dark:text-slate-400 uppercase tracking-wider mb-3">
              After Accepting
            </h3>
            <div className="flex items-start gap-3">
              <User className="w-4 h-4 text-slate-400 shrink-0 mt-0.5" />
              <p className="text-sm text-slate-600 dark:text-slate-300 leading-relaxed">
                When you accept a request, the item status changes to{" "}
                <span className="font-medium">Reserved</span>, and the requester
                can view your contact details on the item page.
              </p>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
