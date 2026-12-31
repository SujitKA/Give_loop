# Test Cases: GiveLoop

| ID | Feature | Steps | Expected Result | Actual Result | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| TC01 | Auth | Sign up with valid email/password (no `redirectTo` query param) | Account created, redirected to `/dashboard` | Updated to match `signUpAction` default redirect | Not run |
| TC02 | Auth | Login with invalid credentials | Error message displayed | As expected | Passed (manual) |
| TC03 | Auth | Attempt to access `/dashboard` without login | Redirected to `/login?redirectTo=/dashboard` | As expected | Passed (manual) |
| TC04 | Browse | Search by valid keyword | Items containing keyword displayed | As expected | Passed (manual) |
| TC05 | Browse | Filter by category | Only items in category shown | As expected | Passed (manual) |
| TC06 | Item Detail | View available item | Full details and request button shown | As expected | Passed (manual) |
| TC07 | Donate | Form validation (empty title) | Validation error shown | As expected | Passed (manual) |
| TC08 | Donate | Upload > 4 images | Error message shown | As expected | Passed (manual) |
| TC09 | Donate | Upload valid images + submit | Item listing created, `"Listing Created!"` confirmation screen shown with links to Dashboard and Browse | Updated to match `ItemForm` (no auto-redirect) | Not run |
| TC10 | Request | Send request with message | Request sent, status `"Pending"` | As expected | Passed (manual) |
| TC11 | Requests | Accept request as donor | Item marked `"Reserved"`, contact shown | As expected | Passed (manual) |
| TC12 | Requests | Decline request as donor | Request marked `"Declined"` | As expected | Passed (manual) |
| TC13 | Security | Try to update someone else's item | Server-side error/forbidden | As expected | Passed (manual) |
| TC14 | Security | Try to view private request details | Access denied | As expected | Passed (manual) |
| TC15 | Report | Submit report for listing | Row inserted in `reports`, trigger sets `items.is_reported = true` | Updated to match actual column (`is_reported`, not `admin_flag`) | Not run |
| TC16 | UI/UX | Toggle dark mode | UI theme updates correctly | As expected | Passed (manual) |
| TC17 | UI/UX | View on mobile device | Responsive layout, menu works | As expected | Passed (manual) |
| TC18 | UI/UX | Empty state (no items) | "No items found" message shown | As expected | Passed (manual) |
| TC19 | Performance | Load browse page | Page renders listings cleanly (no loading skeletons implemented yet) | Updated to match actual code (no `loading.tsx`/skeletons) | Not run |
| TC20 | Flow | Full Give -> Request -> Accept cycle | End-to-end success | As expected | Passed (manual) |
| TC21 | Edit Item | As donor, click Edit on own `Available` item, update fields/photos, submit | Form reuses donate UI & Zod validation; changes saved, item page & dashboard refreshed | — | Not run |
| TC22 | Edit Item Security | As another logged-in user, open `/dashboard/edit/[itemId]` | Returns `404` (not found) | — | Not run |
| TC23 | Edit Item Security | While logged out, open `/dashboard/edit/[itemId]` | Redirected to `/login?redirectTo=/dashboard/edit/[itemId]` | — | Not run |
| TC24 | Edit Item Lock | View a `Given` or `Reserved` item as donor; also open `/dashboard/edit/[itemId]` directly | Edit button/link is hidden; opening the edit URL shows read-only lock notice (no form) | — | Not run |
| TC25 | Edit Item DB Guard | As donor, attempt direct DB `UPDATE` changing `donor_id`, editing a `Given` item, or setting `Given -> Available` | Rejected by RLS and `prevent_invalid_item_updates` trigger | — | Not run |
| TC26 | Delete Given Item (DB) | As donor, `DELETE` own `Given` item directly via DB/API | Allowed (`FOR DELETE` policy unchanged; `BEFORE UPDATE` trigger does not fire) | — | Not run |
| TC27 | Cancel Accepted Request | As donor on a `Reserved` item, click Cancel Accepted Request and confirm | Request becomes `Cancelled`, item returns to `Available`, `accepted_cancellation_count` increments `0 -> 1` | — | Not run |
| TC28 | Cancel Limit | Cancel accepted requests twice on the same item, then try a 3rd time | UI shows limit reached (`2/2`) and disables button; direct 3rd RPC call fails | — | Not run |
| TC29 | Cancel Blocked After Given | After item is marked `Given`, check manage page and call `cancel_accepted_request` RPC | Cancel button is hidden; RPC raises forbidden error | — | Not run |
| TC30 | Cancel Selective Reopen | Have 1 manually declined request (D) and 1 pending request (B); accept A (auto-declines B), then cancel A | A stays `Cancelled`, D stays `Declined`, B returns to `Pending` | — | Not run |
| TC31 | Cancel Anti-Bypass | As donor, attempt direct DB `UPDATE` to reset `accepted_cancellation_count = 0`, revert `Reserved -> Available`, or modify `Accepted`/`Declined`/`Cancelled` request rows | Rejected by RLS and triggers | — | Not run |
| TC32 | Contact Visibility | After donor accepts a request, open `/dashboard/manage/[itemId]` (donor) and `/dashboard` (receiver) | Donor sees receiver's name, city & phone; receiver sees donor's name, city & phone | — | Not run |
| TC33 | Contact Privacy (RLS) | Query `profile_contacts` as another requester on the same item (`Pending`/`Declined`/`Cancelled`) and as `anon` (logged out) | Other requester sees only own row (0 rows for donor/accepted receiver); `anon` sees 0 rows | — | Not run |
| TC34 | Contact After Given | After marking item `Given`, check `/dashboard/manage/[itemId]` (donor), `/dashboard` (accepted receiver), and RLS as another requester | Donor and accepted receiver still see each other's name & phone; other requester still sees 0 rows | — | Not run |
| TC35 | Contact After Cancel | Immediately after cancelling an accepted request, query `profile_contacts` as donor and cancelled requester | Neither can read the other's phone number (0 rows, unless they share another `Accepted` request) | — | Not run |
| TC36 | Demo Listing Guard | View a listing owned by a user in `demo_users` and attempt to request it (UI + direct DB insert) | Shows `"Demo Listing"` badge; UI blocks request and RLS rejects direct `INSERT` | — | Not run |
