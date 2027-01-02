"use client";

import React, { useState, useTransition, Suspense } from "react";
import { useSearchParams } from "next/navigation";
import { completeProfileAction } from "@/lib/actions/auth";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { RotateCcw, AlertCircle, Loader2 } from "lucide-react";
import { isSafeRedirect } from "@/lib/utils";

function CompleteProfileForm() {
  const searchParams = useSearchParams();
  const rawNext = searchParams.get("next");
  const next = isSafeRedirect(rawNext) ? rawNext! : "/dashboard";

  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [isPending, startTransition] = useTransition();

  const handleSubmit = (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    setErrorMessage(null);

    const formData = new FormData(e.currentTarget);
    formData.set("next", next);

    startTransition(async () => {
      const result = await completeProfileAction(null, formData);
      if (result?.error) {
        setErrorMessage(result.error);
      }
    });
  };

  return (
    <div className="w-full max-w-md space-y-6 bg-white dark:bg-slate-900 p-8 rounded-2xl border border-slate-200 dark:border-slate-800 shadow-xl">
      <div className="text-center space-y-2">
        <div className="inline-flex items-center justify-center w-12 h-12 rounded-2xl bg-emerald-600 text-white shadow-md shadow-emerald-500/20 mb-2">
          <RotateCcw className="w-6 h-6" />
        </div>
        <h1 className="text-2xl font-bold tracking-tight text-slate-900 dark:text-white">
          Complete Your Profile
        </h1>
        <p className="text-sm text-slate-500 dark:text-slate-400">
          Please provide a phone number to continue donating and requesting items securely.
        </p>
      </div>

      {errorMessage && (
        <div className="flex items-center gap-2.5 p-3.5 rounded-xl bg-rose-50 dark:bg-rose-950/40 border border-rose-200 dark:border-rose-900 text-rose-700 dark:text-rose-300 text-sm">
          <AlertCircle className="w-4 h-4 shrink-0" />
          <span>{errorMessage}</span>
        </div>
      )}

      <form onSubmit={handleSubmit} className="space-y-4">
        <Input
          id="phone"
          name="phone"
          type="tel"
          label="Phone number"
          placeholder="+91 98765 43210"
          required
          helperText="Required for contacting donors or requesters when requests are accepted."
        />

        <Button
          type="submit"
          className="w-full py-2.5 text-base"
          isLoading={isPending}
        >
          Save & Continue
        </Button>
      </form>
    </div>
  );
}

export default function CompleteProfilePage() {
  return (
    <div className="flex-1 flex items-center justify-center px-4 py-12 sm:px-6 lg:px-8">
      <Suspense
        fallback={
          <div className="flex items-center justify-center p-12">
            <Loader2 className="w-8 h-8 animate-spin text-emerald-600" />
          </div>
        }
      >
        <CompleteProfileForm />
      </Suspense>
    </div>
  );
}
