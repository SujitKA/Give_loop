"use server";

import { isSafeRedirect } from "@/lib/utils";
import { createClient } from "@/lib/supabase/server";
import { loginSchema, signupSchema } from "@/lib/validations";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";

export interface AuthActionResult {
  error?: string;
  success?: boolean;
}

export async function signInAction(
  prevState: AuthActionResult | null,
  formData: FormData
): Promise<AuthActionResult> {
  const email = formData.get("email") as string;
  const password = formData.get("password") as string;
  const rawRedirect = formData.get("redirectTo") as string;
  const redirectTo = isSafeRedirect(rawRedirect) ? rawRedirect : "/dashboard";

  const validation = loginSchema.safeParse({ email, password });
  if (!validation.success) {
    return { error: validation.error.issues[0]?.message || "Invalid input" };
  }

  const supabase = await createClient();
  const { error } = await supabase.auth.signInWithPassword({
    email,
    password,
  });

  if (error) {
    return { error: error.message };
  }

  revalidatePath("/", "layout");
  redirect(redirectTo);
}

export async function signUpAction(
  prevState: AuthActionResult | null,
  formData: FormData
): Promise<AuthActionResult> {
  const fullName = formData.get("fullName") as string;
  const email = formData.get("email") as string;
  const password = formData.get("password") as string;
  const city = formData.get("city") as string;
  const phone = (formData.get("phone") as string) || "";
  const rawRedirect = formData.get("redirectTo") as string;
  const redirectTo = isSafeRedirect(rawRedirect) ? rawRedirect : "/dashboard";

  const validation = signupSchema.safeParse({
    fullName,
    email,
    password,
    city,
    phone,
  });

  if (!validation.success) {
    return { error: validation.error.issues[0]?.message || "Invalid input" };
  }

  const supabase = await createClient();
  const { error } = await supabase.auth.signUp({
    email,
    password,
    options: {
      data: {
        full_name: fullName,
        city: city,
        phone: phone,
      },
    },
  });

  if (error) {
    return { error: error.message };
  }

  revalidatePath("/", "layout");
  redirect(redirectTo);
}

export async function signOutAction(): Promise<void> {
  const supabase = await createClient();
  await supabase.auth.signOut();
  revalidatePath("/", "layout");
  redirect("/login");
}

export async function completeProfileAction(
  prevState: AuthActionResult | null,
  formData: FormData
): Promise<AuthActionResult> {
  const phone = formData.get("phone") as string;
  const rawNext = formData.get("next") as string;
  const next = isSafeRedirect(rawNext) ? rawNext : "/dashboard";

  if (!phone || !/^[0-9+\-\s()]{7,20}$/.test(phone)) {
    return { error: "Please enter a valid phone number" };
  }

  const supabase = await createClient();
  const { data: { user }, error: userError } = await supabase.auth.getUser();

  if (userError || !user) {
    return { error: "You must be signed in" };
  }

  const { error } = await supabase
    .from("profile_contacts")
    .upsert({ profile_id: user.id, phone: phone.trim() });

  if (error) {
    return { error: error.message };
  }

  revalidatePath("/", "layout");
  redirect(next);
}
