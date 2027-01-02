import { createClient } from "@/lib/supabase/server";
import { NextResponse, type NextRequest } from "next/server";
import { isSafeRedirect } from "@/lib/utils";

export async function GET(request: NextRequest) {
  const requestUrl = new URL(request.url);
  const code = requestUrl.searchParams.get("code");
  const rawNext = requestUrl.searchParams.get("next");
  const next = isSafeRedirect(rawNext) ? rawNext! : "/dashboard";

  if (code) {
    const supabase = await createClient();
    const { error } = await supabase.auth.exchangeCodeForSession(code);
    if (!error) {
      const { data: { user } } = await supabase.auth.getUser();
      if (user) {
        const { data: contact } = await supabase
          .from("profile_contacts")
          .select("phone")
          .eq("profile_id", user.id)
          .single();

        if (!contact || !contact.phone) {
          return NextResponse.redirect(
            new URL(`/complete-profile?next=${encodeURIComponent(next)}`, requestUrl.origin)
          );
        }
      }

      return NextResponse.redirect(new URL(next, requestUrl.origin));
    }
  }

  // Return the user to an error page or login with error instruction
  return NextResponse.redirect(
    new URL(`/login?error=Could not authenticate user`, requestUrl.origin)
  );
}
