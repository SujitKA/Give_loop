<div align="center">

# ♻️ GiveLoop

### Your old stuff is someone’s next chapter.

A free giveaway platform where students and communities pass on textbooks, laptops, clothes and furniture to people who can use them.

![Next.js](https://img.shields.io/badge/Next.js-16-black?logo=nextdotjs)
![TypeScript](https://img.shields.io/badge/TypeScript-5-3178c6?logo=typescript&logoColor=white)
![Tailwind CSS](https://img.shields.io/badge/Tailwind-v4-38bdf8?logo=tailwindcss&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-Postgres-3ecf8e?logo=supabase&logoColor=white)

</div>

---

## 💡 Why GiveLoop?

Every year, graduating students leave behind books, desks and gadgets that still work. Meanwhile, new students pay full price for the same things. GiveLoop closes that loop: **no buying, no selling, just giving.**

## 🔄 How it works

```mermaid
flowchart LR
    A[📦 Donor posts an item] --> B[🙋 Someone requests it]
    B --> C[✅ Donor accepts]
    C --> D[📞 Both see each other’s contact]
    D --> E[🎁 Item marked as Given]
```

## ✨ Features

| | |
| :--- | :--- |
| 🔍 **Browse and filter** | Find items that are up for grabs |
| 📸 **Easy listing** | Up to 4 photos, compressed in your browser before upload |
| 🤝 **Request and accept** | The donor chooses who receives the item |
| 📞 **Two-way contact** | Donor and receiver see each other’s details after acceptance |
| ↩️ **Change of plans** | An accepted request can be cancelled, up to 2 times per item |
| ✏️ **Manage listings** | Edit an available item, or mark a reserved one as Given |
| 🚩 **Reporting** | Flag listings that look wrong |
| 🏷️ **Demo listings** | Clearly labelled, and they can’t be requested |
| 🌙 **Dark mode** | Easy on the eyes |

## 🛠️ Built with

**Next.js 16** (App Router and server actions) · **TypeScript** · **Tailwind CSS v4** · **Supabase** (PostgreSQL, Auth, Storage) · **Zod**

## 🧠 The interesting engineering

- **The database enforces the rules.** Row Level Security and triggers decide who can edit, accept or request, so hiding a button is never the only protection.
- **All or nothing.** Cancelling a request runs as one database function: it cancels, reopens the item, restores the requests that were auto-declined and counts the cancellation together.
- **Limits users can’t reset.** The cancellation counter can’t be changed by editing the item directly.

## 🚀 Run it locally

```bash
git clone https://github.com/SujitKA/Give_loop.git
cd Give_loop
npm install
```

Create a `.env.local` file with your own values:

```env
NEXT_PUBLIC_SUPABASE_URL=
NEXT_PUBLIC_SUPABASE_ANON_KEY=
NEXT_PUBLIC_SITE_URL=
```

Set up the database (below), then start the app:

```bash
npm run dev
```

Open [http://localhost:3000](http://localhost:3000).

<details>
<summary><b>🗄️ Database setup (new Supabase project)</b></summary>

<br>

Run these in the Supabase SQL Editor, in this order. The full sequence has not yet been tested on an empty project.

1. `supabase/schema.sql`
2. `supabase/migrations/20261228_add_profile_contacts.sql`
3. `supabase/seed.sql` (sample data; change the demo password in this file first)
4. `supabase/migrations/20261230_add_demo_users.sql`
5. `supabase/migrations/20270101_add_mark_item_given.sql`
6. `supabase/migrations/20270102_protect_item_edits.sql`
7. `supabase/migrations/20270104_add_cancelled_request_status.sql` (run on its own)
8. `supabase/migrations/20270105_cancel_accepted_request.sql`

For Google sign-in, enable Google under **Authentication → Providers**.

</details>

## 🗺️ What’s next

- [ ] Delete a listing from the dashboard
- [ ] Ask for a phone number after Google sign-in
- [ ] Notifications when a request is accepted
- [ ] In-app chat
- [ ] Admin panel for reported listings

## 📚 More

[Features](FEATURES.md) · [Test cases](TEST_CASES.md) · [Project statement](PROJECT_STATEMENT.md)

---

<div align="center">

Built by [Sujit](https://github.com/SujitKA) · If you like the idea, give it a ⭐

</div>
