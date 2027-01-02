# Asset Management Platform: Goals and Stories Tracker

**Purpose:** the working backlog for Phase 1, and for Phase 2 from Goal 12. Each goal ends in something you can open and review. Read together with the Knowledge Base, `technical-architecture.md`, `security-model.md` and `open-items-tracker.md`.

**Created:** 11 Oct 2026
**Last updated:** 11 Oct 2026
**Status:** Order agreed. Acceptance criteria not yet written for any goal (next: Goal 0 and Goal 1).

## How to use this file

- Story IDs are `goal.number` (for example 3.2). Never reuse an ID. Add new stories at the end of their goal.
- **Status values:** `Todo`, `In progress`, `In review` (built, waiting for owner review), `Done`, `Blocked`, `Dropped`.
- Update the status column at the end of each session. Add a line to the change log (part 4) when a story is added, split, moved or dropped.
- **Review point** is the deliverable you check before the next goal starts. A goal is `Done` only when its review point is accepted.
- **Open items** point to `open-items-tracker.md` (OQ-nn). If a decision is not made by the "needed by" date there, the current lean is used.
- Stories are sized for about one Claude Code session: one migration or one feature, plus tests.

## Definition of done (every story)

1. SQL migration in git, no dashboard-only changes.
2. RLS and permission tests where the story touches data.
3. UI matches the attached screen (`assetly-screens.html`) where a screen exists.
4. TypeScript types regenerated from the schema.
5. Short demo note (what to click, what to expect).
6. Owner reviews personally anything touching auth, RLS, API keys or file access.

## Decisions needed before Goal 0

| # | Decision | Needed by | Status |
|---|---|---|---|
| D1 | Service framework for M3 (Hono or Fastify preferred, NestJS acceptable) and query layer (Drizzle or Kysely). Same as OQ-28. Host decided 2 Nov 2026: Google Cloud Run (see OQ-28). Framework Fastify, query layer plain `pg` (owner, 2 Nov 2026, `data-model-goal8.md` §10) | Start of Goal 8 | Decided |
| D2 | Draft `CLAUDE.md` as story 0.1 (tenancy, migration, RLS, naming rules) | Before 0.1 | Open |

---

## 1. Stories by goal

### Goal 0: Walking skeleton
**Review point:** you sign in and see the Assetly shell running in a real environment.

| ID | Story | Open items | Status |
|---|---|---|---|
| 0.1 | Repo setup: `CLAUDE.md`, the context docs, folder structure, conventions | D2 | Done |
| 0.2 | Local Supabase, migration workflow, GitHub Actions running tests | | Done |
| 0.3 | React, Vite, TS app shell: design tokens from the screens, sidebar, topbar, routing, empty pages for every screen | | Done |
| 0.4 | Email login and logout with Supabase Auth, protected routes. No SSO button (SSO moved to Phase 2) | OQ-29 | Done |
| 0.5 | Deploy web app to staging on Cloudflare Pages, staging Auth settings in git, first staging user | | Done |

### Goal 1: Tenant and security core
**Review point:** two test tenants exist, and a test report proves tenant A cannot see tenant B and an Auditor cannot update anything.

| ID | Story | Open items | Status |
|---|---|---|---|
| 1.0 | Goal 1 data model: tables, columns, keys, joins, tenancy per table (docs only) | OQ-16, OQ-17, OQ-23, OQ-24, OQ-30 | Done |
| 1.1 | Tenant, user profile, tenant membership, JWT hook carrying `tenant_id`. Hand-seeded `tenant_entitlement` and `tenant.status` | OQ-16, OQ-17, OQ-23, OQ-30 | Done |
| 1.2 | Security tables: domain, operation, group, policy, assignment. Seed the default domain catalog | OQ-25 | Done |
| 1.3 | `user_effective_permission` rebuild function and `has_permission()` helpers (includes tenant status write check). Adds the RLS policies on the 1.2 security tables: catalog read and group, policy, assignment read with `users_security.view`, writes with `users_security.manage`. Test that a disabled member's assignment rows grant nothing | OQ-30 | Done |
| 1.4 | First RLS pattern on a sample table, plus the cross-tenant test harness | | Done |
| 1.5 | Audit log and outbox tables with triggers | | Done |
| 1.6 | Starter groups (Tenant Admin, Plant Manager, Planner, Technician, Auditor) and the permission test matrix in CI | OQ-22, OQ-25 | Done |
| 1.6b | Push Goal 1 to staging: `supabase db push` (migrations only, no seed or test harness), then `supabase config push` (JWT hook on), then provision two test tenants on staging. Order matters: config before migrations breaks sign-in | | Done |
| 1.7 | Spike: RLS and scope-check performance on about 1M generated assets (added from open-items tracker, section E) | | Done |
| 1.8 | Login tenant pick (D3): after sign-in list the user's active memberships. One: `select_tenant()` then `refreshSession()`, so the token carries `tenant_id` and `permission_version`. None: a "No access" page | OQ-17 | Done |
| 1.9 | "Choose company" screen after sign-in for users with several tenants, plus the header company switcher (same `select_tenant()` and refresh). Adds the step to `assetly-screens.html` | OQ-17 | Done |
| 1.10 | Staging demo of "Choose company": let `scripts/provision-staging.sql` add one named test user to a second tenant (today it refuses a second tenant). Run on staging only with the owner's yes | OQ-16 | Todo |
| 1.11 | Co-tenant profile read: new migration with a `user_profile` select policy for active members of the current tenant (data model §2.2; today own row only), plus RLS and cross-tenant tests. New migration, staging ones are frozen | | Todo |

### Goal 2: Configuration (categories, fields, locations)
**Review point:** you create a category with custom fields and a location tree in the UI.

| ID | Story | Open items | Status |
|---|---|---|---|
| 2.1 | Category and field definition tables (hierarchy, type, required flag, security domain) | | Done |
| 2.2 | Categories screen: list, add, edit category and fields | | Done |
| 2.3 | Location hierarchy with closure table | | Done |
| 2.4 | Locations screen: tree, add, move | | Done |
| 2.5 | Tenant settings (locale, currency, time zone) and mandatory-field rules | | In review |

### Goal 3: Working asset register
**Review point:** you add real assets and see them on the Assets list and detail screens. First "feels like a product" demo.

| ID | Story | Open items | Status |
|---|---|---|---|
| 3.1 | Asset table, status lifecycle, identifiers, JSONB custom values, RLS | OQ-01, OQ-04, OQ-07 | Done |
| 3.2 | Assets list: filters (including In Stock), search, pagination, saved views | | Done |
| 3.3 | Add and edit asset form, driven by category fields and mandatory rules | OQ-06 | Done |
| 3.4 | Asset detail: Overview tab and Audit tab | | Done |
| 3.5 | Transfer between locations with history, and Retire with reason | OQ-01, OQ-04, OQ-07 | Done |
| 3.6 | Attachments (per-tenant storage): private bucket, storage policies, Attachments tab | | Done |
| 3.6b | QR label with scan-to-open (login return, print view) | OQ-02 | Done |
| 3.7 | Tenant asset statuses: each maps to one of the 5 system statuses, ordered status sets attached to categories (inherited from the nearest parent), any later step or back within B11. Adds `asset.status_id` | OQ-04 | Done |
| 3.7b | Statuses settings card on the Categories page (add, rename, tone, deactivate) and a status set picker on the category form (inherit, or pick and order) | | Done |
| 3.8 | Settings: asset tag pattern field with a live sample tag (`set_asset_tag_pattern()`), and a Code field on the category form (for `{CAT}`) | | Done |

Note: start WhatsApp provider onboarding around this goal because of lead time (OQ-14).

### Goal 4: Vendors and coverage
**Review point:** assets show warranty and AMC status and the responsible vendor.

| ID | Story | Open items | Status |
|---|---|---|---|
| 4.1 | Vendor, roles (OEM, O&M, supplier), contacts, optional GSTIN and PAN fields, Vendors screen | OQ-06 | Done |
| 4.1b | Category vendor tagging tab, asset OEM and O&M columns with write rules, form pickers and overview, `merge_vendor` | OQ-06 | Done |
| 4.2 | Coverage table, status derivation (active, expiring, expired, never covered) | OQ-05, OQ-26 | Done |
| 4.3 | Coverage screen and Coverage tab on asset detail | | Done |
| 4.4 | Coverage column and filter on the Assets list; collapsible filter panel on the Assets list (Filters button with count, active-filter chips, bottom sheet at phone width) | | Done |
| 4.5 | Coverage term dropdown (months) that fills the End date, with override; optional Warranty block on Add asset that creates the asset and its warranty coverage in one save | | Done |

### Goal 5: Obligations and dashboard (first pilot-style demo)
**Review point:** a seeded demo tenant with a populated dashboard and maintenance view.

| ID | Story | Open items | Status |
|---|---|---|---|
| 5.1 | Obligation rule table, next-due calculation, stored due state with a `pg_cron` job, category defaults for obligations and the warranty term (copied to new assets), due-soon setting, Term prefill on Add asset | OQ-03 | Done |
| 5.1b | Category form: default obligations and default warranty term (inherit or own); asset detail Obligations tab: add, edit, pause, remove | OQ-03 | Done |
| 5.2 | Service completion record (date, notes, cost, done by or vendor, outcome) that advances next due; undo; Service history tab | OQ-03 | Done |
| 5.2b | Attachments on service records (second entity in the 3.6 bucket and storage policies) | | Done |
| 5.3 | Maintenance screen: overdue, due soon, scheduled, completed | | Done |
| 5.4 | Dashboard KPIs, upcoming list, assets by location | | Done |
| 5.5 | Locations status counts (demo seed moved to 5.6) | | Done |
| 5.6 | Demo tenant seed on staging (`scripts/demo-tenant.sql`): a separate demo tenant with realistic data, re-runnable, linking 5 demo users | OQ-16 | Done |

### Goal 6: Security admin UI and scope
**Review point:** you create a Pune-only Plant Manager and verify through the UI that Mumbai assets disappear.

| ID | Story | Open items | Status |
|---|---|---|---|
| 6.1 | Scope profiles (location, category) and row-level scope enforcement | OQ-24 | Done |
| 6.2 | Secure views for restricted fields (purchase value, vendor tax IDs) | | Done |
| 6.3 | Security screen: groups, domain policy grid (rendered from each domain's operations), assignments | | Done |
| 6.4 | Draft, review, activate change sets | OQ-22 | Done |
| 6.5 | "Why can this user see this?" explainer and access review report | | Done |

### Goal 7: Onboarding and templates
**Parked by the owner (2 Nov 2026).** Revisit before the first self-serve tenant.
**Review point:** a new tenant is usable within minutes.

| ID | Story | Open items | Status |
|---|---|---|---|
| 7.1 | Industry template tables, with one hand-seeded industry | OQ-13 | Backlog |
| 7.2 | Onboarding wizard UI (pick industry, accept or edit categories, fields, intervals) | | Backlog |
| 7.3 | Starter security groups per template, plus two more industries | OQ-13, OQ-25 | Backlog |

### Goal 8: Excel import (starts the custom service)
**Review point:** upload a messy Excel file, review it, commit, and undo.

| ID | Story | Open items | Status |
|---|---|---|---|
| 8.1 | Custom service skeleton, deployed, using user token or `SET LOCAL` tenant context | D1, OQ-28 | Done |
| 8.2 | Upload and streaming parse into staged rows | | Done |
| 8.3 | Column mapping step (pluggable) and mapping templates | | Done |
| 8.3b | Drop-downs in the import template: Excel lists (data validation) on Category, Location, Status, vendors, Criticality and list-type custom fields, filled from the tenant's own data as the user may see it (a hidden "Lists" sheet), plus date and number checks on date and number columns. Builds on `GET /imports/template` (8.3). Lists are a snapshot at download time; 8.4 still checks every value | | In review |
| 8.4 | Deterministic validation and dry run | | Done |
| 8.5 | Import review screen | | Done |
| 8.6 | Idempotent commit and batch undo | | Done |

### Goal 9: Notifications, API, webhooks
**Review point:** an overdue service or expiring coverage produces an alert, and an external script reads assets through the API.

| ID | Story | Open items | Status |
|---|---|---|---|
| 9.1 | Outbox poller, in-app and email notifications (docs/data-model-goal9.md) | | Done |
| 9.1b | Forgot password: Supabase Auth SMTP through the 9.1 provider (Resend), reset page, show the "Forgot password" link (CLAUDE.md §13). Owner-review area (Auth settings) | | Done |
| 9.2 | Public REST API `/v1`, API keys, integration users (docs/data-model-goal9.md §17, docs/api-v1.md). Owner-review area (API keys) | | Done |
| 9.3 | Webhooks with signing and retries. Payloads masked by the subscriber identity's field domains (outbox rows carry raw values; 6.2 R3). **On hold** until a customer needs it (owner, 5 Nov 2026); design ready in docs/data-model-goal9.md §18 | | Blocked |
| 9.4 | WhatsApp channel | OQ-14 | Todo |
| 9.5 | MCP server over `/v1`: tools such as `list_assets`, `get_asset`, `create_asset`, `update_asset` and master-data lookups, so a customer's AI agent can call Assetly. Same API keys, integration users and security engine as 9.2; no new permission path. Not a model call, so not behind the AI gateway (CLAUDE.md §11). First add deleted-asset visibility to `/v1` (a `deleted_since` filter or tombstones), so an agent can tell removed from never existed. Owner-review area (API keys). Design and as built: data-model-goal9.md §19; two PRs, 9.5a (`/v1` deleted assets) then 9.5b (`/mcp`) | | Done |

### Goal 10: AI add-on
**Review point:** smart import and query-based insights working behind the gateway.

Design: `docs/data-model-goal10.md` (owner accepted the plan and every DECIDE lean, D1 to D12, 5 Nov 2026; items to revisit at build in its §11). Every story keeps the manual path working without the add-on. "Ask Assetly" and the Intelligence group are already hidden without a live `ai_addon` row (built in the shell); 10.7 also requires `insights_query.ask`. Owner-review areas: the provider key, `ai_begin`/`ai_finish` (security definer), RLS on `ai_call`, and the semantic layer.

| ID | Story | Open items | Status |
|---|---|---|---|
| 10.1 | AI gateway in `services/api` (`src/ai.ts`, the only place that calls a model): `ai_call` log table (tokens, cost, status, no import cell text), `private.ai_begin`/`ai_finish` (entitlement `ai_addon`, feature domain, monthly cap from `ai_addon.limit_value`, 20 calls a minute per user), structured output checked with Ajv, SDK retries then fallback provider, `AI_ENABLED` kill switch, eval harness with a fake provider in CI. No feature uses it yet. **Review:** tests show refusal without the add-on, at the cap and over the rate limit, fallback on a primary failure, a cross-tenant test; one real call on staging writes an `ai_call` row with cost. Owner sets up the provider account and key first (design §8) | OQ-11, OQ-21, OQ-31 | Done |
| 10.2 | AI usage tab in Settings for `ai_usage.view`: spend this month against the cap, calls per feature, last 50 calls. Read only. **Review:** after a few calls the tab shows the spend and the calls; a user without `ai_usage.view` sees no tab | OQ-11 | Done |
| 10.3 | Smart import 1, AI column mapping: `aiMapper` at the end of the 8.3 chain, only for columns template and rules left unmapped; suggestions checked against the user's catalog; "AI-suggested" tag with confidence on the Mapping step; a saved template skips AI. **Review:** a messy file gets AI targets for odd headers, the user confirms or changes them; with no add-on, or at the cap, the rules mapping still works | OQ-11 | Done |
| 10.4 | Smart import 2, AI value matching: distinct `not_found`/`ambiguous` category, location, vendor and status values matched to existing records (trigram candidates, the model picks one); `import_batch.value_suggestions`, `import_decide_values`, review table with confidence, reason and "Accept all above 90%"; validation re-runs with accepted values. Never creates master data (D5). **Review:** "Siemens Ind." and "Plnt-2 Nsk" get suggestions, accepting them clears the errors on every matching row, commit and undo work as in 8.6 | OQ-11 | Done |
| 10.5 | Fuzzy duplicate warning in import: `similar_asset` warning by `pg_trgm` on name plus location or serial, in the 8.4 statement chain. No model call; works without the add-on (could move to Goal 8, D8). **Review:** a row that nearly matches a live asset shows the warning and the asset tag; the 20,000-row timing test still passes | | Done |
| 10.6 | Semantic layer and query compiler (no model call): per-user catalog (subjects asset, obligation, coverage; fields filtered by domain and hidden custom-field keys), structured query JSON schema, deterministic compiler to parameterised SQL over the secure views in a read-only transaction, `POST /insights/run`. **Review:** hand-written queries match the Assets list counts; a hidden field is refused (`422`) and a forged query returns nulls; a scoped user sees only their rows; SQL never contains a value | OQ-21 | Done |
| 10.7 | Insights screen and "Ask Assetly": question to structured query through the gateway (the model sees the user's catalog, never data rows), "I understood this as" chips, chip edits re-run with no model call, results table, CSV export; top-bar "Ask Assetly" opens it. **Review:** "Which assets at the Pune plant have AMC expiring in the next 60 days?" gives the right chips and rows; a user without `asset_financials.view` cannot get purchase values by asking; at the cap the chip editor still works | OQ-11, OQ-21 | Done |
| 10.8 | Saved insight widgets ("Could", cut first): `insight_widget` table (domain `insights_widget`, save own, share to tenant), re-run with the viewer's permissions. **Review:** a shared widget shows each viewer only their own allowed rows | | Done |
| 10.9 | **Accepted proposal (owner, D11 a):** chat actions in "Ask Assetly": the AI drafts a search, a new asset, an asset change, a transfer or a status change; the web opens the existing form or dialog prefilled with "AI-suggested" tags; the user saves through today's path. The service writes nothing; intents offered only if the user holds the right. **Review:** "add a Kirloskar compressor at Plant 2 Nashik, serial KC-4471" opens Add asset prefilled, Save creates it audited as the user; a user without `asset_core.create` is never offered the create. Owner, 10 Nov 2026: every AI-opened save asks to confirm first (data-model-goal10.md §7.4) | OQ-11, OQ-21 | Done |

### Goal 11: UX polish
**Review point:** a technician on a phone and an admin on a laptop can do the daily work on staging with no dead controls, no sideways scrolling and one format for dates, money and counts.

Source: UX review on staging, 20 Nov 2026 (every main screen at 1366 px and 375 px, plus the web code). No schema change expected; web only unless a story says so. Match `docs/assetly-screens.html` where a screen exists.

| ID | Story | Open items | Status |
|---|---|---|---|
| 11.1 | Shell and consistency: (a) real nav icons in place of the empty squares that look like checkboxes (they clash with the Security permission checkboxes); (b) top-bar search works: assets by tag, name or serial, short drop-down, Enter opens the filtered Assets list (hide the box until it works); (c) avatar shows the signed-in user's initials, with an account menu (name, email, company, Sign out) in place of the fixed "KR"; (d) one date and money formatter driven by tenant settings everywhere (the asset page shows `2023-05-06` and `350,000 INR`, other pages `29-09-2026`; en-IN should give ₹3,50,000); (e) KPI tiles name their unit, so Dashboard "Coverage expiring 18" and Coverage "Expiring 14" (assets vs contracts) no longer look like a mismatch; (f) collapsible main menu: a toggle shrinks the sidebar to icons (labels kept for screen readers and as tooltips), remembered per user on the browser; the phone top row is unchanged. **Review:** the same asset shows the same date and amount format on every page; search finds an asset by tag; each user sees their own initials; the menu collapses and stays collapsed after a reload | | Done |
| 11.2 | Phone layout: (a) top bar fits 375 px (search as an icon; company, avatar and Sign out in the account menu from 11.1), no sideways page scroll; (b) Assets list as cards on a phone (tag, name, status, location) with filters behind one button; (c) Maintenance and Dashboard rows keep "Record completion" in view (smaller button or icon), dates on one line, short location ("Plant 2 · Utility Bay", full path on hover). **Review:** at 375 px every page fits the width, and an overdue item can be completed without scrolling sideways; at 1366 px Maintenance shows the action column | | Done |
| 11.3 | Asset page: Edit as the main action, QR label, Transfer, Change status and Retire under "More", Retire in the danger style; a short summary at the top (next service, coverage state, last service); tabs the user cannot open are hidden instead of "Arrives in a later release"; BOM tab removed until BL-2. Replace `window.prompt` and `window.confirm` (saved views, widgets, deletes, change sets) with the app's own dialog. **Review:** a user without `coverage_contract.view` sees no Coverage tab; naming a saved view uses the app dialog | | Done |
| 11.4 | Screens that need care: (a) Alerts grouped by type (Overdue, Due soon, Coverage) with filters, instead of 99+ "New" sentences; (b) Insights opens with 4 to 6 clickable example questions, recent questions, and a labelled query builder in place of the bare "Show" drop-down; (c) Import opens on a fresh upload with older batches as history (today it reopens a 9 Nov batch with "Commit 5 rows" ready), styled file picker, buttons in one row; (d) Settings locale as a drop-down. **Review:** each of the four screens on staging as described | BL-6 (alerts email) | Done |
| 11.5 | Installable app (PWA): web manifest, icons, theme colour, so the app installs to a phone home screen. No offline data in this story. **Review:** "Install app" works on Android Chrome and the QR scan link opens in the installed app | | In review |

### Goal 12: Tickets (first Phase 2 goal)
**Review point:** on staging, a service due within 7 days opens one ticket in the right group. The lead assigns it on a phone, the engineer finishes it, and the service history and next due date are right. A breakdown raised from a QR scan follows the same path.

Design: `docs/data-model-goal12.md` (owner accepted the plan, 1 Jan 2027; leans L1 to L5 are confirmed when their story is built). Build in this order. Works without AI; only 12.13 uses a model. Auto-create stays off on staging until 12.9 is in, because nobody is alerted before that. If time runs short, cut 12.14, 12.13 and 12.12 first. Owner-review areas are named in the story.

| ID | Story | Open items | Status |
|---|---|---|---|
| 12.0 | Goal 12 design, these stories, `CLAUDE.md` section 1 and open items. Docs only. **Review:** the decisions match what the owner said | OQ-27, OQ-34 | Done |
| 12.1 | Ticket screens in `assetly-screens.html`, laptop and phone: Tickets list, ticket page, Report a problem, assignment groups, rules, SLA settings, vendor email preview. Docs only. **Review:** the owner likes the look before any screen is built | | Done |
| 12.2 | Security domains `ticket` and `ticket_config`, the Reporter starter group, the starter grid, and assignment groups (one lead, one backup, members) with their settings screen. Owner-review: RLS, starter-group seed. **Review:** an admin makes "Pune mechanical" with a lead and a backup; a Technician cannot change it. Lean L1 used: Tenant Admin and Plant Manager change groups, Planner and Auditor only look | OQ-25 | Done |
| 12.3 | Ticket and timeline tables, ticket numbers, and the actions raise, assign, take, move, start, hold, resume, refuse, cancel, reopen and comment. Database only. Owner-review: RLS, definer functions. **Review:** the test report shows who can do what, and that another tenant or location sees nothing. Leans L6 to L14 confirmed by the owner, 1 Jan 2027 (data-model-goal12.md §1.3) | | Done |
| 12.4 | Tickets list (Mine, My groups, Unassigned, All) and the ticket page with its timeline, phone first. Owner-review: definer functions. **Review:** a lead assigns a ticket and an engineer starts it at 375 px with no sideways scrolling. Leans L15 to L18 confirmed by the owner, 1 Jan 2027 (data-model-goal12.md §1.3) | | Done |
| 12.5 | Report a problem from the asset page and after a QR scan; shows an open ticket on the same asset first. **Review:** a Reporter scans a label on a phone and raises a breakdown. Lean L19 confirmed by the owner, 1 Jan 2027 (data-model-goal12.md §1.3). OQ-02 used as it stands: a scan needs a login | OQ-02 | Done |
| 12.6 | Finish a ticket: writes the service record (also for repairs with no scheduled service), moves the next due date for planned work, and undo reopens the ticket. "Record completion" closes the ticket too, and a second completion of the same due date is refused. Owner-review: definer functions. **Review:** finish from either place gives one service record and one closed ticket. Leans L20 to L27 confirmed by the owner, 1 Jan 2027 (data-model-goal12.md §1.3) | | Done |
| 12.7 | Ticket rules: screen and matching by type, category, location, criticality and service type; first match wins, with a default at the bottom; shows how many services match now. Owner-review: RLS. **Review:** a breakdown on a Pune compressor lands in the group its rule names. Leans L1 (for rules) and L28 to L31 confirmed by the owner, 1 Jan 2027 (data-model-goal12.md §1.3) | | Done |
| 12.8 | Automatic tickets for due services (job every 5 minutes), the on/off switch, "Open ticket" and a ticket tag on Maintenance. **Review:** switch on, and a service due in 7 days gets one ticket; overdue ones get none until opened by hand. Owner-review: the job and definer functions. Leans L2 and L32 to L36 confirmed by the owner, 2 Jan 2027 (data-model-goal12.md §1.3) | | Done |
| 12.9 | In-app alerts for ticket events, and an email within about 15 minutes, grouped to one per person. Owner-review: jobs role. **Review:** assigning a ticket alerts the engineer in the app and by email, and the daily summary does not repeat it. Leans L3 and L37 to L43 confirmed by the owner, 2 Jan 2027 | BL-6 | Done |
| 12.10 | SLA: respond and fix targets in Settings, late tags, hold pauses the fix target, and hand-over to the backup when nobody has the ticket in time. **Review:** an unassigned breakdown past its respond target goes to the backup and the lead is told. Leans L1 (SLA), L4 and L44 to L52 confirmed by the owner, 2 Jan 2027 (data-model-goal12.md §1.3) | | Done |
| 12.11 | Email the vendor from a ticket on a covered asset: pick the contact, preview, one tap; replies go to the sender. Owner-review: company data leaves the system. **Review:** the email has the asset, problem and contract reference, and no cost or contract value. Leans L5 and L53 to L64 confirmed by the owner, 2 Jan 2027 (data-model-goal12.md §1.3). OQ-31 stays postponed | OQ-27, OQ-31 | Done |
| 12.12 | Photos on tickets (third entity in the 3.6 bucket and storage policies). Owner-review: file access. **Review:** a Reporter adds a photo on a phone; another tenant cannot open it. Leans L65 to L75 used, to be confirmed by the owner (data-model-goal12.md §1.3) | | In review |
| 12.13 | Ticket rules in plain English: AI fills in the rule form, the admin checks and saves; names anything it cannot do. Needs the AI add-on and a working Anthropic key. **Review:** "For compressors in Pune, open a ticket 10 days before and give it to Pune mechanical" fills in the form; "give it to the night shift" is listed as not supported. Leans L76 to L84 used, to be confirmed by the owner (data-model-goal12.md §1.3) | OQ-11 | Done |
| 12.14 | Tickets, groups and rules in the demo tenant seed (`scripts/demo-tenant.sql`). **Review:** a re-run makes no doubles. Leans L85 to L92 used, to be confirmed by the owner (data-model-goal12.md §1.3) | | In review |

### Backlog (unscheduled)
Owner ideas with no goal yet. Revisit when the goal named in the last column is planned.

| ID | Story | Revisit with | Status |
|---|---|---|---|
| BL-1 | Background jobs monitor: a `job_run` log (job, tenant, start, end, status, rows, error) written by every background job, `assetly_ticket` (12.8) included; a "Background jobs" page for a platform admin (like Workday's background process monitor); a `job.failed` outbox event for alerts. Needs a platform-admin role, which does not exist yet | Goal 9 (notifications, API) and Goal 10 (AI gateway) | Backlog |
| BL-2 | Optional BOM per asset (reference parts list, no inventory). Parked from 5.5 by the owner | Later | Backlog |
| BL-5 | Guidance in the import template: mark mandatory columns (for example a "*" and a bold header), and show the format each column needs (date as yyyy-mm-dd, number, currency code, Yes/No, a value from the list) as a header note and on an "Instructions" sheet, from the same mapping catalog as `GET /imports/template` (8.3, 8.3b). Text only; 8.4 still checks every value | Goal 8 follow-up (small) | Backlog |
| BL-6 | Daily email summary: decide format, content and data. Owner raised after the first staging email (94 lines, mixed order, stale "Due soon" lines from the backlog). Options: order (overdue first, by date), a cap with "and N more", dropping alerts no longer true (done, or due soon now overdue), HTML or plain text, grouping by site or type, which event types, per-type settings. Built in 9.1 as plain text from the alert snapshot (`services/api/src/email.ts`, `private.claim_emails`) | Goal 9 follow-up | Backlog |

---

## 2. Goal progress

| Goal | Review point accepted | Notes |
|---|---|---|
| 0 Walking skeleton | No | |
| 1 Tenant and security core | No | |
| 2 Configuration | No | |
| 3 Working asset register | No | |
| 4 Vendors and coverage | No | |
| 5 Obligations and dashboard | No | |
| 6 Security admin UI and scope | No | |
| 7 Onboarding and templates | No | Parked by the owner, 2 Nov 2026 |
| 8 Excel import | No | |
| 9 Notifications, API, webhooks | No | |
| 10 AI add-on | No | Stories written and accepted 5 Nov 2026 (docs/data-model-goal10.md) |
| 11 UX polish | No | Stories added from the 20 Nov 2026 UX review. 11.1 to 11.4 Done, 11.5 In review |
| 12 Tickets | No | First Phase 2 goal. Plan accepted 1 Jan 2027 (docs/data-model-goal12.md) |

## 3. Scope-pressure rules (from the Knowledge Base)

1. Cut P3 and "Could" items first, never P0.
2. Never ship an AI feature without the gateway, a review step and a manual fallback.
3. Keep mandatory fields minimal by default.
4. Do not start P1 or P2 work before the metadata engine (Goal 2) is stable.

## 4. Change log

| Date | Change |
|---|---|
| 11 Oct 2026 | File created from the agreed goal-wise breakdown. Added vs the chat version: story 1.7 (RLS performance spike), links to open items, SSO button removed from 0.4, entitlement and tenant status added to 1.1 and 1.3, WhatsApp onboarding note under Goal 3, review points for Goals 9 and 10 |
| 19 Oct 2026 | Story 0.5 added: the Goal 0 review point ("sign in ... in a real environment") had no story covering deploy |
| 19 Oct 2026 | Story 1.0 added: the docs named the Goal 1 tables but had no columns or joins, and the schema is costly to reverse. Docs only, output `docs/data-model-goal1.md` |
| 19 Oct 2026 | Story 1.3 widened: it adds the RLS policies on the 1.2 security tables. Owner decision: the domain catalog is readable by security admins only (`users_security.view`), not by every signed-in user |
| 20 Oct 2026 | Story 1.6b added: no story pushed the Goal 1 migrations and the JWT hook config to staging. Owner chose one push after 1.6, so earlier migrations can still change until then |
| 20 Oct 2026 | Story 1.7 moved before 1.6b: owner wants the spike to prove the Goal 1 table structure before the staging push |
| 20 Oct 2026 | Stories 1.8 and 1.9 added: no story built the D3 login flow, so staging users got tokens without `tenant_id`. Owner asked for both in one session |
| 20 Oct 2026 | Stories 1.10 and 1.11 added to the backlog from the 1.8/1.9 follow-ups: staging two-tenant demo user, and co-tenant `user_profile` read |
| 22 Oct 2026 | Stories 3.7 and 3.8 added from the 3.1 design (owner decisions A1, A2): tenant statuses mapped to system statuses per category, and the UI for the tag pattern and category code. 3.1 builds only the database part |
| 22 Oct 2026 | Story 3.6 split: 3.6 attachments, 3.6b QR label and scan-to-open. Two owner-review features; CLAUDE.md §5.4 one feature per session. Owner chose Z1 a |
| 22 Oct 2026 | Story 3.7 split: 3.7 database, seed, backfill and the asset screens that read statuses; 3.7b the management screens. Owner chose R0 a |
| 24 Oct 2026 | Story 4.1 split: 4.1 vendor, roles, contacts, tax-ID fields and masking, Vendors screen; 4.1b category tagging, asset OEM and O&M links, merge. Owner chose V6 a (docs/data-model-goal4.md) |
| 27 Oct 2026 | Story 4.5 added: owner UX request after the 4.3 review (Add asset asks for purchase date and OEM, then coverage asks again for dates). A default warranty term per category was considered and parked by the owner: not yet decided whether a category default or another mechanism is right |
| 27 Oct 2026 | Story 4.4 widened: owner asked to declutter the Assets list filters, so the same story adds a collapsible filter panel (Filters button with a count, active-filter chips, bottom sheet at phone width) |
| 27 Oct 2026 | Backlog item BL-1 added (background jobs monitor), after the first `pg_cron` job (4.4). Not in Goal 4; owner will plan it with the other technical work (API, notifications, AI) |
| 27 Oct 2026 | Goal 5 owner decisions before 5.1: OQ-03 decided (both anchors per rule; new rules from last completion, statutory items fixed dates); category defaults with asset override for service intervals and the warranty term, one mechanism (settles the 4.5 parked item; the default prefills the Warranty block on Add asset); BOM parked, removed from 5.5, added as BL-2 |
| 28 Oct 2026 | Story 5.1 split: 5.1 database, state job, settings field and Term prefill; 5.1b the category defaults form and the asset Obligations tab. Owner chose O9 a (docs/data-model-goal5.md) |
| 28 Oct 2026 | Story 5.2 split: 5.2 service record, cost domain, complete and undo actions, dialog and Service history tab; 5.2b attachments on service records (storage policy change). Owner chose S0 a (docs/data-model-goal5.md §12) |
| 28 Oct 2026 | Story 5.5 narrowed to the Locations status counts. The demo tenant seed is parked as BL-3: the owner checks Goal 5 on staging first. Owner accepted L1 to L6 (docs/data-model-goal5.md §15) |
| 1 Nov 2026 | Backlog item BL-3 (demo tenant) moved into Goal 5 as story 5.6: the Goal 5 review point needs the demo tenant. Owner accepted B1 to B7 and named the five demo emails (demo users only) |
| 1 Nov 2026 | Story 9.3 gains payload masking by field domain, moved from 6.2 (owner accepted R3, docs/data-model-goal6.md §17) |
| 2 Nov 2026 | Goal 7 (stories 7.1 to 7.3) parked by the owner, status Backlog; Goal 8 starts next. 6.5 Done. Owner chose the 8.1 host: Google Cloud Run (staging asia-northeast1, production later asia-south1), Fly.io Singapore as fallback |
| 3 Nov 2026 | Story 8.3 widened by the owner: a field list on the Import page and a Download template button, both from the mapping catalog (docs/data-model-goal8.md §14.8). 8.2 Done |
| 3 Nov 2026 | Backlog item BL-4 added (drop-downs in the import template), asked by the owner after the 8.3 template download |
| 3 Nov 2026 | Backlog item BL-4 (drop-downs in the import template, from tenant values) moved into Goal 8 as story 8.3b, asked by the owner |
| 4 Nov 2026 | 8.5 and 8.6 Done (owner). Story 9.1b added: forgot password split from 9.1, owner accepted N9 a (docs/data-model-goal9.md). Email provider for 9.1: Resend (owner, N5) |
| 4 Nov 2026 | Backlog item BL-5 added (mandatory columns and formats shown in the import template), asked by the owner after trying import on staging |
| 4 Nov 2026 | Backlog item BL-6 added (format, content and data of the daily email summary), asked by the owner after the first 9.1 email on staging |
| 5 Nov 2026 | Story 9.5 added (MCP server over `/v1`), asked by the owner after testing 9.2 on staging |
| 5 Nov 2026 | 9.2 Done (owner). 9.3 webhooks on hold until a real customer use, not in the demo version (owner); design kept in docs/data-model-goal9.md §18, DECIDE W1 to W12 open |
| 5 Nov 2026 | 9.5 Done (owner) |
| 5 Nov 2026 | Goal 10 stories added, 10.1 to 10.9 (docs/data-model-goal10.md): gateway, AI usage tab, smart import mapping and value matching, fuzzy duplicates (no model), semantic layer and compiler, Insights and Ask Assetly, saved widgets ("Could"). 10.9 (chat actions: AI drafts, user saves on the normal form) added as a proposal for the owner's gap: no story let a user search, create or update records by chat in the app |
| 5 Nov 2026 | Owner accepted the Goal 10 plan, 10.1 to 10.9, and DECIDE D1 to D12. A flexible 10.6 field list, "added on" fields and copying an asset (`copy_from`, a non-AI Duplicate button) to revisit at build (data-model-goal10.md §11) |
| 6 Nov 2026 | 10.5 Done (owner). 10.6 scope widened by the owner: subjects also service record, vendor and location (six in all); the rest of the 10.6 DECIDE leans accepted (data-model-goal10.md §5.3.1) |
| 6 Nov 2026 | 10.6 Done (owner). 10.7 DECIDE D7.1 to D7.8 accepted by the owner (data-model-goal10.md §5.4.1) |
| 9 Nov 2026 | 10.7 Done (owner). 10.8 DECIDE W1 to W9 accepted by the owner (data-model-goal10.md §5.5.1) |
| 10 Nov 2026 | 10.8 Done (owner). 10.9 DECIDE A1 to A9 accepted by the owner, plus a confirm step before any AI-opened save (data-model-goal10.md §7.4) |
| 20 Nov 2026 | 10.9 Done (owner). Goal 11 (UX polish), stories 11.1 to 11.5, added by the owner from the UX review on staging |
| 20 Nov 2026 | 11.1: collapsible main menu added by the owner. 11.1 DECIDE 1 to 6 accepted by the owner (inline SVG icons, asset-only search of 6, account menu replaces Sign out, initials rule, 64 px collapsed per user, counts in the tenant locale). 11.1 In review |
| 20 Nov 2026 | 11.1 Done (owner). 11.2 DECIDE 1 to 7 accepted by the owner (phone breakpoint stays 767 px; search behind an icon that opens over the top bar; company name and switcher in the account menu on a phone, Ask Assetly as an icon; asset cards with tag, name, status, short place; saved views move into the filter sheet; Record completion as a 44 px check icon on a phone, sticky action column; short place "top level · place" with the full path on hover, dates on one line). 11.2 In review |
| 20 Nov 2026 | 11.2 Done (owner). 11.3 DECIDE 1 to 8 accepted by the owner (Edit stays the main button, QR label, Transfer, Change status and Retire in a More menu like the account menu; Retire and other destructive confirms in a new red danger style; summary strip with next service, coverage state and last service, from obligation and asset_coverage, no migration; tabs need view on their domain, Overview and Audit always; BOM tab removed until BL-2; one app dialog (confirm and text, focus trap, Esc, focus return) also under the AI confirm and the action dialogs; AI-opened saves still always confirm; all 14 window.confirm and window.prompt calls replaced). 11.3 In review |
| 22 Nov 2026 | 11.3 Done (owner). 11.4 DECIDE 1 to 8 accepted by the owner (Alerts tabs All, Overdue, Due soon, Coverage with unread counts, loaded per type; one table row per alert, repeats of the same alert folded, unread bold with a dot and "Unread" for screen readers, "New" tag gone, "Unread only" filter; bell keeps the unread count with 99+; Insights 6 fixed example questions run through /insights/run with no model call, shown only when the user can see every field; last 5 questions kept in the browser per user and tenant, no migration; query builder rows "Look at", "Filters", "Grouped by", labels only; Import opens on a fresh upload, older batches in a history table with Continue for staged, mapped or checked batches before their expiry and Open for the rest, a past expires_at shows as Expired, styled file picker, batch buttons in one row that wraps on a phone; Settings locale drop-down of en-IN, en-US, en-GB, en-AU, en-SG, en-AE, en-CA, en-ZA, an other saved value kept). 11.4 In review |
| 22 Nov 2026 | 11.4 Done (owner). 11.5 DECIDE 1 to 8 accepted by the owner (hand-written manifest.webmanifest, no vite-plugin-pwa; no service worker, so nothing tenant or user specific can be cached; icon.svg in git as the source, PNGs 192, 512, maskable 512 and Apple touch 180 made once with headless Edge by scripts/make-icons.mjs and committed; start_url and scope "/", display standalone, theme #0B6E6E, background #F6F7F9; no in-app Install button, the browser's own prompt; QR scan /q/<id> already inside scope, covered by a test; _headers sets the manifest type and no-cache, icons 1 day; page title and apple-mobile-web-app-title added). 11.5 In review |
| 22 Nov 2026 | 11.5 follow-up (owner): no Install option on the owner's Android phone without a service worker, so DECIDE 2 changed to a pass-through worker (public/sw.js): page loads go to the network, nothing is cached, registered in production only. 11.5 stays In review |
| 1 Jan 2027 | Goal 12 (tickets) added by the owner, stories 12.0 to 12.14: Phase 2 starts with tickets. Owner decisions: one ticket list with types (breakdown, planned, request); rules set on a screen or in plain English with AI; rules pick an assignment group, whose lead assigns a member; backup person on refusal or no response; lead time default 7 days; vendor email by one tap; anyone with a login can raise; priority and SLA; an email for every ticket. Picks T1 to T9 accepted with the plan. Assigning an engineer by availability is later work (data-model-goal12.md) |
| 1 Jan 2027 | Goal 12 design changed by the owner, no story added or moved. Anyone who may work on tickets can move one to another group, with a reason (12.3, 12.4). Only Tenant Admin and Plant Manager change the groups themselves (L1). Emailing every member of a group is later, because the email plan allows 100 a day; the lead is told (12.9) |
| 2 Jan 2027 | 12.13 In review. Ticket rules in plain English: new AI feature `ticket_rule`, the admin checks and saves. Leans L76 to L84 used, to be confirmed by the owner (data-model-goal12.md §1.3). The eval was not run, because there was no provider key |
| 2 Jan 2027 | 12.13 fix: on staging the form opened empty, because the model left out every optional field. All fields are now required in its answer. Needs a service deploy only. 12.13 stays In review |
| 2 Jan 2027 | 12.13 Done (owner). 12.14 In review: groups, rules, SLA hours and 18 tickets in the demo tenant script. No migration. Leans L85 to L92 used, to be confirmed by the owner (data-model-goal12.md §1.3). Not run on staging; that waits for the owner |
