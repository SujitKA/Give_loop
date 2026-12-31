# GiveLoop

> A community-driven free giveaway and donation platform built for students and communities to give old clothes, study furniture, used textbooks, and laptops a second life.

[![Next.js](https://img.shields.io/badge/Next.js-16-black?style=flat&logo=next.js)](https://nextjs.org/)
[![TypeScript](https://img.shields.io/badge/TypeScript-5.0-blue?style=flat&logo=typescript)](https://www.typescriptlang.org/)
[![Tailwind CSS](https://img.shields.io/badge/Tailwind-v4-38bdf8?style=flat&logo=tailwindcss)](https://tailwindcss.com/)
[![Supabase](https://img.shields.io/badge/Supabase-PostgreSQL%20%2B%20Auth%20%2B%20Storage-3ecf8e?style=flat&logo=supabase)](https://supabase.com/)

---

## Project Overview

Many households and graduating students possess functional items (textbooks, laptops, jackets, study desks) they no longer need, while incoming and under-resourced students struggle to afford them. **GiveLoop** eliminates financial barriers by connecting donors directly with recipients in a safe, moderated environment.

---

## Tech Stack

| Layer | Technology | Rationale |
| :--- | :--- | :--- |
| **Framework** | Next.js 16 (App Router) | Server components, server actions, fast page loads, SEO metadata |
| **Language** | TypeScript | Compile-time safety and type contract enforcement |
| **Styling** | Tailwind CSS v4 | Utility-first styling, zero-runtime overhead, built-in dark mode |
| **Backend & DB** | Supabase (PostgreSQL) | Managed relational DB, Auth (email/password + Google OAuth), RLS, Storage |
| **Validation** | Zod 4 | Shared schema validation on client and server |
| **Icons** | Lucide React | Lightweight, accessible SVG icon library |

---

## Database Schema & Relationships

```mermaid
erDiagram
    PROFILES ||--o| PROFILE_CONTACTS : "has private contact"
    PROFILES ||--o| DEMO_USERS : "optionally flagged"
    PROFILES ||--o{ ITEMS : "donates"
    PROFILES ||--o{ ITEM_REQUESTS : "submits"
    ITEMS ||--o{ ITEM_REQUESTS : "receives"
    ITEMS ||--o{ REPORTS : "flagged in"

    PROFILES {
        uuid id PK "references auth.users(id)"
        text full_name
        text city
        text avatar_url
        timestamptz created_at
        timestamptz updated_at
    }

    PROFILE_CONTACTS {
        uuid profile_id PK "references profiles(id)"
        text phone "readable by owner or Accepted counterpart only"
    }

    DEMO_USERS {
        uuid profile_id PK "references profiles(id)"
        timestamptz created_at
    }

    ITEMS {
        uuid id PK
        uuid donor_id FK "references profiles(id)"
        text title
        text description
        text category "Clothes | Furniture | Textbooks | Laptops | Other"
        text condition "Like new | Good | Fair"
        text city
        text[] images "up to 4 storage URLs"
        text status "Available | Reserved | Given"
        integer accepted_cancellation_count "0..2, immutable directly"
        boolean is_reported
        timestamptz created_at
        timestamptz updated_at
    }

    ITEM_REQUESTS {
        uuid id PK
        uuid item_id FK "references items(id)"
        uuid requester_id FK "references profiles(id)"
        text message
        text status "Pending | Accepted | Declined | Cancelled"
        uuid auto_declined_by_request_id FK "nullable, references item_requests(id)"
        timestamptz created_at
        timestamptz updated_at
    }

    REPORTS {
        uuid id PK
        uuid item_id FK "references items(id)"
        uuid reporter_id FK "references profiles(id)"
        text reason
        timestamptz created_at
    }
```

---

## Security Architecture & Decisions

1. **Row Level Security (RLS) & Triggers**:
   - RLS is enabled on `profiles`, `profile_contacts`, `demo_users`, `items`, `item_requests`, and `reports`.
   - Anyone can read listings and public profile metadata (`full_name`, `city`, `avatar_url`).
   - Only the item donor can edit an **Available** item (reusing the donate form at `/dashboard/edit/[itemId]`). Non-owners receive a `404`.
   - `BEFORE UPDATE` trigger `prevent_invalid_item_updates` ensures `donor_id`, `id`, and `created_at` never change, `Given` items are read-only, `Reserved` items cannot be edited, and `accepted_cancellation_count` / `Reserved -> Available` can only change inside `public.cancel_accepted_request(UUID)`.
   - Only the item donor can update `Pending` requests (`Accept` / `Decline`). Requesters cannot alter request status.
   - `BEFORE UPDATE` trigger `prevent_invalid_request_updates` blocks direct modification or reopening of `Accepted`, `Declined`, or `Cancelled` requests and blocks updates to requests on `Given` items (while allowing `mark_item_as_given` to decline remaining `Pending` rows).
   - Donors can delete their own items (including `Given` items) at the database level via the `FOR DELETE` policy. (A Delete UI button is listed under Future Improvements.)
2. **Contact Privacy (`profile_contacts`)**:
   - Phone numbers are stored in `public.profile_contacts` with a strict `SELECT` policy allowing reads **only** by the owner or the counterpart in an `item_requests` row with `status = 'Accepted'`.
   - Donor sees the accepted receiver's name, city, and phone on `/dashboard/manage/[itemId]`; receiver sees the donor's name, city, and phone on `/dashboard`.
   - Both sides keep access after the item is marked `Given` (the accepted request stays `Accepted`). Cancelling the accepted request sets it to `Cancelled`, immediately revoking phone access.
   - Other requesters on the same item (`Pending`, `Declined`, `Cancelled`) and logged-out users receive 0 rows.
   - Note: `public.profiles` still retains a legacy `phone` column in `schema.sql` because no drop-column migration has been added yet.
3. **Accepted-Request Cancellation (Max 2 per Item)**:
   - Atomic `SECURITY DEFINER` function `public.cancel_accepted_request(p_request_id UUID)` enforces owner-only execution, blocks cancellation after `Given`, caps cancellations at 2 per item, marks the request `Cancelled`, restores **only** sibling requests auto-declined by that accept (`auto_declined_by_request_id`), leaves manually declined requests `Declined`, reopens the item as `Available`, and increments `accepted_cancellation_count`.
4. **Anti-Spam & Demo Protection**:
   - Unique constraints prevent duplicate requests (`UNIQUE(item_id, requester_id)`) and duplicate reports (`UNIQUE(item_id, reporter_id)`).
   - Donors cannot request or report their own items.
   - Listings owned by accounts in `public.demo_users` show a `Demo Listing` badge and cannot be requested (enforced in both UI and RLS).
   - Image uploads require authentication, are compressed client-side to WebP, capped at 4 images per listing and 5MB per file, and restricted to JPG/PNG/WebP MIME types.
5. **Environment Isolation**:
   - Only `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, and `NEXT_PUBLIC_SITE_URL` are used.
   - Service role keys and database passwords are never stored in the app or committed to Git.

---

## Setup & Local Development

### 1. Clone & Install Dependencies

```bash
git clone https://github.com/your-username/giveloop.git
cd Give_loop
npm install
```

### 2. Configure Supabase Database

Create a project at [supabase.com](https://supabase.com), open the **SQL Editor**, and run the SQL files in order.

#### Option A: Existing Database (run migrations in this exact order)

1. `supabase/migrations/20261228_add_profile_contacts.sql` — creates `profile_contacts`, strict RLS, copies existing phone numbers, updates signup trigger.
2. `supabase/migrations/20261230_add_demo_users.sql` — creates `demo_users` and blocks requests on demo items. *(Requires the 4 demo profile rows from `supabase/seed.sql` to already exist.)*
3. `supabase/migrations/20270101_add_mark_item_given.sql` — **known issues**: the file currently contains invalid `GRANT` syntax and shadowed variable/parameter names (`donor_id`, `item_id`). Do not run it as-is until replaced with a fixed migration.
4. `supabase/migrations/20270102_protect_item_edits.sql` — tightens item `UPDATE` RLS and adds `prevent_invalid_item_updates` trigger (keeps `DELETE` working for `Given` items).
5. `supabase/migrations/20270104_add_cancelled_request_status.sql` — **run alone first** so PostgreSQL commits the new `'Cancelled'` enum value before step 6 references it.
6. `supabase/migrations/20270105_cancel_accepted_request.sql` — adds `accepted_cancellation_count` and `auto_declined_by_request_id`, tightens `item_requests` RLS, adds `prevent_invalid_request_updates`, re-affirms `profile_contacts` RLS, and creates `public.cancel_accepted_request(UUID)`.

*(The earlier request-status security fix — restricting `item_requests` updates to donors only — is already included in both `supabase/schema.sql` and superseded by `20270105_cancel_accepted_request.sql`.)*

#### Option B: Empty (Fresh) Database Order

> **Note:** This full empty-database sequence has **not** been executed against a blank PostgreSQL/Supabase instance from this environment. Verify each step in a fresh Supabase project.

1. `supabase/schema.sql` *(creates core tables, enums including `'Cancelled'`, triggers including request-status & edit guards, `cancel_accepted_request()`, and storage bucket; does **not** create `profile_contacts` or `demo_users`)*
2. `supabase/migrations/20261228_add_profile_contacts.sql` *(creates `profile_contacts` and installs `handle_new_user_with_contact`)*
3. `supabase/seed.sql` *(inserts 4 sample accounts and 25 sample listings; must run **before** `20261230_add_demo_users.sql` because `demo_users.profile_id` references `profiles(id)`)*
4. `supabase/migrations/20261230_add_demo_users.sql`
5. `supabase/migrations/20270101_add_mark_item_given.sql` *(after its known bugs are fixed)*
6. `supabase/migrations/20270102_protect_item_edits.sql` *(idempotent safety re-run)*
7. `supabase/migrations/20270104_add_cancelled_request_status.sql` *(idempotent `IF NOT EXISTS`)*
8. `supabase/migrations/20270105_cancel_accepted_request.sql` *(idempotent; re-affirms `profile_contacts` RLS)*

> **Known gap:** Dropping the legacy `public.profiles.phone` column is not yet in any migration (`supabase/schema.sql` and `supabase/seed.sql` still define/populate it).

If you want Google sign-in, configure Google OAuth inside your Supabase Dashboard under **Authentication -> Providers** (no additional app environment variable is required).

### 3. Set Up Environment Variables

Create a `.env.local` file inside `Give_loop/` with these variable names (fill in your own values from your Supabase project settings — never commit `.env.local`):

```env
NEXT_PUBLIC_SUPABASE_URL=
NEXT_PUBLIC_SUPABASE_ANON_KEY=
NEXT_PUBLIC_SITE_URL=
```

### 4. Run & Check Locally

```bash
npm run dev
```

Open [http://localhost:3000](http://localhost:3000).

Useful verification commands:

```bash
npm run lint
npx tsc --noEmit
npx next build --webpack
```

> **Note:** `npm run build` uses Turbopack by default, which can hit a CSS worker crash in some environments; `npx next build --webpack` completes the production build cleanly.

---

## Future Improvements

- **Delete Listing UI:** The database `FOR DELETE` policy already allows donors to delete their own items (including `Given` items), but there is no delete button in the dashboard UI yet.
- **Drop Legacy `profiles.phone` Column:** Add a migration to drop `public.profiles.phone` once verified that all phone numbers exist in `public.profile_contacts` and update `schema.sql` / `seed.sql`.
- **In-App Realtime Chat:** Direct messaging between donor and recipient via Supabase Realtime channels.
- **Notifications:** Notify users when their request is accepted/cancelled or when a matching item is listed in their city.
- **Loading Skeletons:** Add Next.js `loading.tsx` skeletons on the browse and detail pages.
- **Admin Moderation Panel:** Review flagged listings (`is_reported = true`) and moderate user conduct.
