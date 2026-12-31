import React from "react";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { redirect } from "next/navigation";
import { Button } from "@/components/ui/Button";
import {
  Package,
  Send,
  ChevronRight,
  Clock,
  MapPin,
  Phone,
} from "lucide-react";
import { Badge } from "@/components/ui/Badge";
import { formatRelativeTime } from "@/lib/utils";

type ContactRelation =
  | { phone?: string | null }
  | { phone?: string | null }[]
  | null
  | undefined;

interface DashboardDonationItem {
  id: string;
  title: string;
  city: string;
  status: string;
  created_at: string;
  requests?: { status: string }[] | null;
}

interface DashboardRequestRow {
  id: string;
  message: string;
  status: string;
  item?: {
    id: string;
    title: string;
    city: string;
    donor?: {
      full_name?: string | null;
      city?: string | null;
      contact?: ContactRelation;
    } | null;
  } | null;
}

function getContactPhone(contact: ContactRelation): string | null {
  if (!contact) return null;
  const row = Array.isArray(contact) ? contact[0] : contact;
  return row?.phone || null;
}

async function getDashboardData() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) return null;

  // Fetch user's donations (only request status is needed for pending count)
  const { data: myItems } = await supabase
    .from("items")
    .select("*, requests:item_requests(status)")
    .eq("donor_id", user.id)
    .order("created_at", { ascending: false });

  // Fetch user's requests (contact phone is RLS-restricted to Accepted counterparts only)
  const { data: myRequests } = await supabase
    .from("item_requests")
    .select(
      "*, item:items(*, donor:profiles(full_name, city, contact:profile_contacts(phone)))"
    )
    .eq("requester_id", user.id)
    .order("created_at", { ascending: false });

  return {
    user,
    myItems: (myItems || []) as DashboardDonationItem[],
    myRequests: (myRequests || []) as DashboardRequestRow[],
  };
}

export default async function DashboardPage() {
  const data = await getDashboardData();

  if (!data) {
    redirect("/login?redirectTo=/dashboard");
  }

  const { user, myItems, myRequests } = data;

  const donorInitial =
    user.user_metadata?.full_name?.[0]?.toUpperCase() ||
    user.email?.[0]?.toUpperCase() ||
    "U";

  return (
    <div className="min-h-screen bg-slate-50 dark:bg-slate-950 px-4 py-8">
      <div className="max-w-7xl mx-auto">
        {/* Header */}
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-6 mb-8">
          <div>
            <h1 className="text-3xl font-bold text-slate-900 dark:text-white mb-2">
              My Dashboard
            </h1>
            <p className="text-slate-600 dark:text-slate-400">
              Manage your donations and track your requests
            </p>
          </div>
          <div className="flex items-center gap-3">
            <Link href="/donate">
              <Button className="px-6 py-2.5 gap-2 flex items-center">
                <Package className="w-4 h-4" />
                Donate an Item
              </Button>
            </Link>
          </div>
        </div>

        {/* User Profile Card */}
        <div className="mb-8 bg-white dark:bg-slate-900 rounded-3xl border border-slate-200 dark:border-slate-800 p-6 shadow-sm">
          <div className="flex items-center gap-4">
            <div className="w-12 h-12 rounded-full bg-emerald-600 text-white flex items-center justify-center font-bold text-lg">
              {donorInitial}
            </div>
            <div>
              <h2 className="text-lg font-semibold text-slate-900 dark:text-white">
                {user.user_metadata?.full_name || user.email?.split("@")[0] ||
                "Community Member"}
              </h2>
              <p className="text-sm text-slate-500 dark:text-slate-400">
                {user.email}
              </p>
            </div>
          </div>
        </div>

        <div className="grid grid-cols-1 lg:grid-cols-2 gap-8">
          {/* My Donations */}
          <section className="bg-white dark:bg-slate-900 rounded-3xl border border-slate-200 dark:border-slate-800 shadow-sm flex flex-col h-full">
            <div className="p-6 border-b border-slate-200 dark:border-slate-800">
              <div className="flex items-center gap-2 mb-4">
                <Package className="w-5 h-5 text-emerald-600 dark:text-emerald-400" />
                <h3 className="text-lg font-bold text-slate-900 dark:text-white">
                  My Donations
                </h3>
              </div>
              <p className="text-sm text-slate-500 dark:text-slate-400 mb-4">
                Items you&apos;ve listed. Edit, delete, or mark them as given away.
              </p>

              {myItems.length === 0 ? (
                <div className="flex flex-col items-center justify-center py-10 text-center">
                  <Package className="w-12 h-12 text-slate-300 dark:text-slate-700 mb-3" />
                  <p className="text-sm text-slate-500 dark:text-slate-400">
                    You haven&apos;t donated anything yet.
                  </p>
                  <Link
                    href="/donate"
                    className="mt-4 text-sm font-medium text-emerald-600 dark:text-emerald-400 hover:underline"
                  >
                    Create your first listing &rarr;
                  </Link>
                </div>
              ) : (
                <div className="space-y-3">
                  {myItems.map((item) => {
                    const pendingCount = (item.requests || []).filter(
                      (r) => r.status === "Pending"
                    ).length;
                    return (
                      <div
                        key={item.id}
                        className="p-4 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800/50 flex flex-col sm:flex-row sm:items-center justify-between gap-3"
                      >
                        <div className="flex flex-col gap-2 w-full min-w-0">
                          <div className="flex items-center gap-2">
                            <span className="text-sm font-medium text-slate-900 dark:text-white truncate">
                              {item.title}
                            </span>
                            <Badge
                              className="shrink-0"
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
                          <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-slate-500 dark:text-slate-400">
                            <div className="flex items-center gap-1">
                              <MapPin className="w-3 h-3 shrink-0" />
                              <span>{item.city}</span>
                            </div>
                            <div className="flex items-center gap-1">
                              <Clock className="w-3 h-3 shrink-0" />
                              <span>{formatRelativeTime(item.created_at)}</span>
                            </div>
                            {pendingCount > 0 && (
                              <div className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-amber-50 dark:bg-amber-950/20 text-amber-700 dark:text-amber-400 text-xs font-medium border border-amber-100 dark:border-amber-900">
                                {pendingCount} pending request{pendingCount > 1 ? "s" : ""}
                              </div>
                            )}
                          </div>
                        </div>
                        <div className="flex items-center gap-2 shrink-0">
                          <Link
                            href={`/items/${item.id}`}
                            className="text-xs font-medium text-emerald-600 dark:text-emerald-400 hover:underline px-3 py-1 rounded hover:bg-emerald-50 dark:hover:bg-emerald-950/20"
                          >
                            View
                          </Link>
                          {item.status === "Available" && (
                            <Link
                              href={`/dashboard/edit/${item.id}`}
                              className="text-xs font-medium text-emerald-600 dark:text-emerald-400 hover:underline px-3 py-1 rounded hover:bg-emerald-50 dark:hover:bg-emerald-950/20"
                            >
                              Edit
                            </Link>
                          )}
                          <Link
                            href={`/dashboard/manage/${item.id}`}
                            className="text-xs font-medium text-emerald-600 dark:text-emerald-400 hover:underline px-3 py-1 rounded hover:bg-emerald-50 dark:hover:bg-emerald-950/20"
                          >
                            Manage
                          </Link>
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          </section>

          {/* My Requests */}
          <section className="bg-white dark:bg-slate-900 rounded-3xl border border-slate-200 dark:border-slate-800 shadow-sm flex flex-col h-full">
            <div className="p-6 border-b border-slate-200 dark:border-slate-800">
              <div className="flex items-center gap-2 mb-4">
                <Send className="w-5 h-5 text-emerald-600 dark:text-emerald-400" />
                <h3 className="text-lg font-bold text-slate-900 dark:text-white">
                  My Requests
                </h3>
              </div>
              <p className="text-sm text-slate-500 dark:text-slate-400 mb-4">
                Items you&apos;ve requested and their current status.
              </p>

              {myRequests.length === 0 ? (
                <div className="flex flex-col items-center justify-center py-10 text-center">
                  <Send className="w-12 h-12 text-slate-300 dark:text-slate-700 mb-3" />
                  <p className="text-sm text-slate-500 dark:text-slate-400">
                    You haven&apos;t requested anything yet.
                  </p>
                  <Link
                    href="/"
                    className="mt-4 text-sm font-medium text-emerald-600 dark:text-emerald-400 hover:underline"
                  >
                    Browse available items &rarr;
                  </Link>
                </div>
              ) : (
                <div className="space-y-3">
                  {myRequests.map((req) => {
                    const item = req.item;
                    const statusColor =
                      req.status === "Pending"
                        ? "text-amber-700 dark:text-amber-400 bg-amber-50 dark:bg-amber-950/20 border-amber-100 dark:border-amber-900"
                        : req.status === "Accepted"
                        ? "text-emerald-700 dark:text-emerald-400 bg-emerald-50 dark:bg-emerald-950/20 border-emerald-100 dark:border-emerald-900"
                        : req.status === "Cancelled"
                        ? "text-slate-700 dark:text-slate-300 bg-slate-100 dark:bg-slate-800 border-slate-200 dark:border-slate-700"
                        : "text-rose-700 dark:text-rose-400 bg-rose-50 dark:bg-rose-950/40 border-rose-100 dark:border-rose-900";
                    return (
                      <div
                        key={req.id}
                        className="p-4 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800/50 flex flex-col gap-4"
                      >
                        <div className="flex flex-col sm:flex-row sm:items-start justify-between gap-3 w-full min-w-0">
                          <div className="flex-1 min-w-0">
                            <span className="text-sm font-medium text-slate-900 dark:text-white truncate block">
                              Requested: {item?.title || "Unknown Item"}
                            </span>
                            <div className="flex items-center gap-1 text-xs text-slate-500 dark:text-slate-400 mt-1">
                              <MapPin className="w-3 h-3 shrink-0" />
                              <span>{item?.city || "—"}</span>
                            </div>
                            <div className="text-xs text-slate-500 dark:text-slate-400 mt-2 italic">
                              &ldquo;{req.message}&rdquo;
                            </div>
                          </div>
                          <span
                            className={`shrink-0 text-xs font-medium px-2.5 py-0.5 rounded-full border ${statusColor}`}
                          >
                            {req.status}
                          </span>
                        </div>
                        <div className="flex items-center justify-between gap-2 pt-2 border-t border-slate-200 dark:border-slate-800">
                          {item && (
                            <Link
                              href={`/items/${item.id}`}
                              className="text-xs font-medium text-emerald-600 dark:text-emerald-400 hover:underline px-3 py-1 rounded hover:bg-emerald-50 dark:hover:bg-emerald-950/20"
                            >
                              View Item <ChevronRight className="w-3 h-3 ml-1 inline" />
                            </Link>
                          )}
                        </div>
                        {req.status === "Accepted" && item?.donor && (() => {
                          const donorName = item.donor.full_name || "Community Member";
                          const donorPhone = getContactPhone(item.donor.contact);
                          return (
                            <div className="pt-3 border-t border-slate-200 dark:border-slate-800 flex items-start gap-3">
                              <div className="w-8 h-8 rounded-full bg-emerald-600 text-white flex items-center justify-center font-bold text-xs shrink-0 mt-0.5">
                                {donorName[0]?.toUpperCase() || "U"}
                              </div>
                              <div className="flex flex-col gap-1 min-w-0">
                                <span className="text-[11px] font-medium uppercase tracking-wider text-emerald-600 dark:text-emerald-400">
                                  Donor contact revealed
                                </span>
                                <span className="text-sm font-semibold text-slate-900 dark:text-white truncate">
                                  {donorName}
                                </span>
                                <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-slate-500 dark:text-slate-400">
                                  <span className="flex items-center gap-1">
                                    <MapPin className="w-3 h-3 shrink-0" />
                                    {item.donor.city}
                                  </span>
                                  <span className="flex items-center gap-1 truncate">
                                    <Phone className="w-3 h-3 shrink-0" />
                                    {donorPhone || "Not provided"}
                                  </span>
                                </div>
                              </div>
                            </div>
                          );
                        })()}
                      </div>
                    );
                  })}
                </div>
              )}
            </div>
          </section>
        </div>
      </div>
    </div>
  );
}
