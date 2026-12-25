# RestaurantOS

## Status
Done: core database (tenants, roles, RLS, 15-day trial, table limit, menu, tables, QR order, order statuses).
**Not yet run or tested.** Web app: register, login, menu, table QR, customer ordering, kitchen screen. Payments, WhatsApp, inventory and the other modules are not built.

## Architecture
- Next.js (App Router, TypeScript, Tailwind, shadcn/ui) on Netlify.
- Supabase: Auth, Postgres with RLS, Realtime (kitchen screen), Storage (images).
- Browser uses the anon key, so RLS decides what each user sees.
- Server routes hold secrets: QR ordering (rate limited), Razorpay, WhatsApp.
- Routes: `/admin`, `/dashboard`, `/pos`, `/kitchen`, `/waiter`, `/delivery`, `/q/[token]`, `/r/[slug]`.
- Restaurant subdomains need your own domain; a free netlify.app address can't provide them. Use `/r/[slug]` until then.

## Plan
1. Schema and isolation (this step), then isolation tests.
2. Next.js app: signup, login, role-protected routes, Netlify config.
3. Super Admin, then Owner dashboard.
4. Tables, QR codes, POS.
5. Customer ordering, Kitchen Display, waiter.
6. Inventory, GST invoices.
7. Razorpay, then WhatsApp.
8. Delivery, reservations, reports.
9. End-to-end tests and launch.

## Set up the database
1. Create a Supabase project and keep email confirmation on.
2. Run `supabase/migrations/0001_core.sql` in the SQL editor.
3. Sign up your own user (Authentication > Users), then make it Super Admin:
   `insert into public.platform_admins values ('<your-user-id>');`

## Before launch
- GST is a single exclusive rate (default 0). CGST/SGST/IGST and invoices are still to come; have an accountant check them.
- WhatsApp needs a Meta Business account and approved message templates.

## Deploy on Netlify
1. Run the SQL migration in Supabase.
2. Push this folder to GitHub, then in Netlify choose "Add new project > Import from Git".
3. Add `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY`, then deploy.
4. In Supabase > Authentication > URL Configuration, set the Site URL to your Netlify URL and add `<that URL>/dashboard` as a redirect URL.

Not yet done: rate limiting on `/api/order`, password reset.
