"use client";

import React, { useState } from "react";
import { useRouter } from "next/navigation";
import { Button } from "@/components/ui/Button";
import { cancelAcceptedRequestAction } from "@/lib/actions/requests";
import { AlertCircle, XCircle } from "lucide-react";

const MAX_CANCELLATIONS = 2;

interface CancelAcceptedButtonProps {
  requestId: string;
  itemStatus: string;
  acceptedCancellationCount: number;
}

export function CancelAcceptedButton({
  requestId,
  itemStatus,
  acceptedCancellationCount,
}: CancelAcceptedButtonProps) {
  const router = useRouter();
  const [isCancelling, setIsCancelling] = useState(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  // Never show cancellation controls unless the item is currently Reserved
  if (itemStatus !== "Reserved") return null;

  const remaining = Math.max(0, MAX_CANCELLATIONS - acceptedCancellationCount);
  const limitReached = remaining === 0;

  const handleCancel = async () => {
    setErrorMessage(null);
    const afterThis = remaining - 1;
    const confirmed = window.confirm(
      `Cancel this accepted request?\n\n` +
        `• This request will be marked Cancelled and cannot be reopened.\n` +
        `• Shared phone number access will be removed immediately.\n` +
        `• Requests auto-declined when you accepted will return to Pending.\n` +
        `• Requests you declined manually will stay Declined.\n` +
        `• This item will return to Available.\n` +
        `• You will have ${afterThis} cancellation${afterThis === 1 ? "" : "s"} remaining for this item.`
    );
    if (!confirmed) return;

    setIsCancelling(true);
    const result = await cancelAcceptedRequestAction(requestId);
    setIsCancelling(false);

    if (!result.success) {
      setErrorMessage(result.error || "Could not cancel the accepted request.");
      return;
    }

    router.refresh();
  };

  return (
    <div className="mt-3 space-y-2">
      <div className="flex items-center justify-between text-xs text-slate-500 dark:text-slate-400">
        <span>Accepted-request cancellations used</span>
        <span className="font-medium text-slate-700 dark:text-slate-200">
          {acceptedCancellationCount}/{MAX_CANCELLATIONS}
        </span>
      </div>

      {errorMessage && (
        <div className="flex items-center gap-2 p-2.5 rounded-lg bg-rose-50 dark:bg-rose-950/40 border border-rose-200 dark:border-rose-900 text-rose-700 dark:text-rose-300 text-xs">
          <AlertCircle className="w-4 h-4 shrink-0" />
          <span>{errorMessage}</span>
        </div>
      )}

      {limitReached ? (
        <p className="text-xs text-amber-700 dark:text-amber-400 bg-amber-50 dark:bg-amber-950/30 border border-amber-200 dark:border-amber-900 rounded-lg px-3 py-2 text-center">
          Cancellation limit reached ({MAX_CANCELLATIONS}/{MAX_CANCELLATIONS}).
          You can no longer cancel an accepted request for this item.
        </p>
      ) : (
        <Button
          type="button"
          variant="outline"
          onClick={handleCancel}
          isLoading={isCancelling}
          className="w-full border-rose-300 dark:border-rose-800 text-rose-600 dark:text-rose-400 hover:bg-rose-50 dark:hover:bg-rose-950/30 gap-1.5"
        >
          <XCircle className="w-4 h-4" />
          Cancel Accepted Request ({remaining} left)
        </Button>
      )}
    </div>
  );
}
