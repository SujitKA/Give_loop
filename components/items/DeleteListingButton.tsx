"use client";

import React, { useState } from "react";
import { useRouter } from "next/navigation";
import { Button } from "@/components/ui/Button";
import { deleteItemAction } from "@/lib/actions/requests";
import { Trash2 } from "lucide-react";

interface DeleteListingButtonProps {
  itemId: string;
  className?: string;
  variant?: "danger" | "ghost" | "outline";
  size?: "sm" | "md" | "lg";
}

export function DeleteListingButton({
  itemId,
  className,
  variant = "danger",
  size = "md"
}: DeleteListingButtonProps) {
  const [isDeleting, setIsDeleting] = useState(false);
  const router = useRouter();

  const handleDelete = async () => {
    const confirmed = window.confirm(
      "Are you sure? This listing, all its requests, and its photos will be permanently deleted."
    );
    if (!confirmed) return;

    setIsDeleting(true);
    const result = await deleteItemAction(itemId);
    setIsDeleting(false);

    if (result.error) {
      window.alert("Error: " + result.error);
    } else {
      window.alert("Listing deleted successfully.");
      router.push("/dashboard");
    }
  };

  return (
    <Button
      variant={variant}
      size={size}
      onClick={handleDelete}
      isLoading={isDeleting}
      className={className}
    >
      {!isDeleting && <Trash2 className="w-4 h-4" />}
      <span>Delete Listing</span>
    </Button>
  );
}
