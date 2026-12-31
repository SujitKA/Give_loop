"use client";

import React, { useState } from "react";
import { Button } from "@/components/ui/Button";
import { markItemGivenAction } from "@/lib/actions/requests";

interface MarkGivenButtonProps {
  itemId: string;
  status: string;
}

export function MarkGivenButton({ itemId, status }: MarkGivenButtonProps) {
  const [isMarkingGiven, setIsMarkingGiven] = useState(false);

  const handleMarkGiven = async () => {
    const confirmed = window.confirm(
      "Are you sure you want to mark this item as Given? This will decline all pending requests."
    );
    if (!confirmed) return;

    setIsMarkingGiven(true);
    const result = await markItemGivenAction(itemId);
    setIsMarkingGiven(false);
    if (result.error) {
      window.alert("Error: " + result.error);
    } else {
      window.alert("Item marked as Given.");
      // Refresh the page to reflect the new status
      window.location.reload();
    }
  };

  if (status !== 'Reserved') return null;

  return (
    <div className="mt-4">
      <Button
        onClick={handleMarkGiven}
        isLoading={isMarkingGiven}
        className="w-full bg-emerald-600 hover:bg-emerald-700 text-white"
      >
        Mark as Given
      </Button>
    </div>
  );
}
