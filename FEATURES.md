# Features: GiveLoop

## Implemented Features

### Authentication & Access Control
- **Email/Password & Google OAuth:** Sign up and sign in via Supabase Auth, including OAuth callback handling with safe redirect validation.
- **Protected Routes:** Middleware requires login for `/donate` and `/dashboard` (including `/dashboard/manage/[itemId]` and `/dashboard/edit/[itemId]`).
- **Owner-Only Pages:** `/dashboard/manage/[itemId]` and `/dashboard/edit/[itemId]` verify ownership server-side and return `404` for other users.
- **Demo Accounts & Listings:** Demo accounts listed in `demo_users` display a `Demo Listing` badge and their items cannot be requested (enforced in UI and RLS).

### Item Management
- **Browse Page (`/`):** Grid view of listings with keyword search, category filtering (`Clothes`, `Furniture`, `Textbooks`, `Laptops`, `Other`), condition filtering (`Like new`, `Good`, `Fair`), city filter, and sort order (newest/oldest).
- **Item Detail Page (`/items/[id]`):** Image gallery, description, condition, location, donor name/city, status badge (`Available` / `Reserved` / `Given`), share link copy, report modal, and request action. Phone numbers are never shown on this page.
- **Donate Flow (`/donate`):** Reuses `ItemForm` with Zod validation (`itemSchema`), client-side image preview, WebP compression, and Supabase Storage upload (1–4 images, max 5MB each). Displays a `"Listing Created!"` confirmation screen with links to Dashboard and Browse.
- **Edit Listing (`/dashboard/edit/[itemId]`):** Reuses `ItemForm` and `itemSchema` to update title, description, category, condition, city, and photos on the donor's own `Available` items only. `donor_id` cannot be changed, `Given` and `Reserved` items cannot be edited (Edit button is hidden and DB RLS + triggers enforce the lock).

### Request & Handover Flow
- **Request Item:** Signed-in non-owners can send a request message on `Available`, non-demo items (one request per user per item).
- **Manage Requests (`/dashboard/manage/[itemId]`):** Donors view incoming `Pending` requests and can **Accept** or **Decline** them. Accepting marks the item `Reserved` and records `auto_declined_by_request_id` on sibling `Pending` requests that are auto-declined.
- **Mutual Contact Sharing (Accepted Only):** Phone numbers live in `public.profile_contacts` under strict RLS. After acceptance:
  - Donor sees the accepted receiver's name, city, and phone on `/dashboard/manage/[itemId]`.
  - Receiver sees the donor's name, city, and phone on `/dashboard`.
  - Both sides retain access after the item is marked `Given`.
  - Other requesters on the same item (`Pending`, `Declined`, `Cancelled`) and logged-out users cannot read phone numbers.
- **Mark as Given:** Button on `/dashboard/manage/[itemId]` for `Reserved` items invokes the `mark_item_as_given` RPC to transition the item to `Given` and decline remaining `Pending` requests. *(See `README.md` for known issues in `20270101_add_mark_item_given.sql`.)*
- **Cancel Accepted Request:** Donors can cancel an accepted request on a `Reserved` item up to **2 times per item** (never after `Given`) via the atomic `cancel_accepted_request` RPC:
  - Marks the request `Cancelled` (never reopens) and immediately revokes mutual phone access.
  - Restores **only** requests auto-declined by that accept back to `Pending`; manually declined requests stay `Declined`.
  - Reopens the item as `Available` and increments `accepted_cancellation_count` (donors cannot reset the counter or bypass the function directly).
  - Shows cancellation count (`x/2`) and a `Cancelled Requests` history section on the manage page, plus a distinct `Cancelled` badge on the requester's dashboard.
- **My Dashboard (`/dashboard`):** Displays the user's donations (`View`, `Edit` when `Available`, `Manage`) and requests (`Pending`, `Accepted`, `Declined`, `Cancelled`).

### Safety & UX
- **Report System:** Signed-in non-owners can report listings; a database trigger sets `is_reported = true` on the item.
- **Dark Mode & Responsive Layout:** Light/dark theme toggle and mobile-friendly UI across pages.

## Planned / Future Improvements
- **Delete Listing UI:** Database `FOR DELETE` RLS policy already allows donors to delete their own items (including `Given` items), but a delete button is not yet implemented in the UI.
- **Drop Legacy `profiles.phone` Column:** Remove the old column from `public.profiles` once migration to `profile_contacts` is verified.
- **Loading Skeletons:** Add `loading.tsx` skeleton states for browse and detail views.
- **Realtime Chat, Notifications & Admin Moderation Panel.**
