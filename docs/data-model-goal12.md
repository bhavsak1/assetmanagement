# Goal 12 design: tickets (stories 12.0 to 12.14)

**Status:** plan accepted by the owner, 1 Jan 2027. Built so far: 12.2 to 12.14 (status in `stories-tracker.md`). This is the first Phase 2 goal.

**Goal:** a ServiceNow-like ticket system tied to assets. A service close to its due date opens one ticket in the right group. The lead gives it to an engineer, the engineer finishes it on a phone, and the service history and next due date update once. Breakdowns and requests follow the same path.

**Owner-review areas touched (CLAUDE.md §9):** RLS on every new table, the definer action functions, the starter-group seed (12.2), the jobs role (12.9, 12.11), the storage policy (12.12).

**Works without AI.** Only 12.13 uses a model, and only to help write a rule.

## 1. Decisions

### 1.1 Decided by the owner (1 Jan 2027), not reopened

| # | Topic | Decision |
|---|---|---|
| 1 | Ticket kinds | One list with a type: breakdown, planned, request |
| 2 | Rules | Set on a screen, or in plain English with AI. AI fills in the form, an admin saves it, plain code runs it |
| 3 | Assignment | A rule picks an **assignment group**. The group lead assigns a member, or a member takes it |
| 4 | Backup | If an engineer refuses, or nobody has the ticket in time, it goes to the group's backup person and the lead is told |
| 5 | Lead time | Set in the rule. Default 7 days before the due date |
| 6 | Vendor | One tap sends the vendor an email. Someone inside still owns the ticket |
| 7 | Who can raise | Anyone with a login and the right, from the QR scan or the asset page |
| 8 | Tracking | Priority and SLA. Not machine-stopped time |
| 9 | Email | Every ticket, within about 15 minutes |

Assigning an **engineer** by availability was in the first request. It is later work: it needs leave dates, which the owner deferred.

### 1.2 Accepted with the plan

| # | Pick | Cost to reverse |
|---|---|---|
| T1 | SLA has two targets. *Respond* (someone has the ticket): breakdown 4 h, planned 24 h, request 24 h. *Fix*: high 24 h, medium 72 h, low 168 h. A planned ticket's fix target is the end of its due date. The respond target is also the backup timer | Low |
| T2 | SLA counts clock hours, nights and Sundays included. On hold pauses the fix target | Medium: working hours need a calendar |
| T3 | A missed fix target marks the ticket late and alerts the lead and the assignee. No escalation chain | Low |
| T4 | Ticket emails are grouped: at most one per person per 15 minutes | Low |
| T5 | Auto-create is off until switched on, and then skips services already overdue | Low |
| T6 | Starting priority from `asset.criticality`: A high, B or blank medium, C low | Low |
| T7 | Responsible vendor (OQ-27): active warranty first, then AMC, then other cover. The sender can switch | Low |
| T8 | Every ticket has an asset | Medium: `notification.asset_id` and scope both need one |
| T9 | New starter group **Reporter**: sees assets and tickets in scope, raises tickets, nothing else | Low |

### 1.3 Leans to confirm when the story is built

| # | Story | Question | Lean |
|---|---|---|---|
| L1 | 12.2 | Who may change groups, rules and SLA | Tenant Admin and Plant Manager. Planner and Auditor can look. Groups and rules: **confirmed by the owner, 1 Jan 2027**. SLA: built the same way in 12.10, **confirmed by the owner, 2 Jan 2027** |
| L2 | 12.8 | A weekly service with 7 days' lead always has a ticket open | The ticket never opens earlier than half the interval before the due date (weekly: 3 days) |
| L3 | 12.9 | Can a person turn ticket emails off | The existing email switch covers both, renamed "Email me alerts and tickets" |
| L4 | 12.10 | A member leaves the company with open tickets | The job puts them back to New in the same group and alerts the lead |
| L5 | 12.11 | Limits on vendor emails | One per ticket per hour, 50 per tenant per day |
| L6 | 12.3 | Can an engineer refuse after starting | No, only while assigned. After that, hold it or ask the lead (drawn this way in 12.1) |
| L7 | 12.3 | Status after a reassign while in progress or on hold | Assigned, so the new person presses Start (drawn this way in 12.1) |
| L8 | 12.3 | Is the backup used again after a move or a reopen | Yes, `backup_at` is cleared. Only a person can move or reopen, so nothing loops by itself |
| L9 | 12.3 | A ticket with no group (normal until 12.7) | Nobody can take or assign it until someone moves it to a group |
| L10 | 12.3 | A group is switched off while it has tickets | It keeps them, and its people carry on. Nothing can be moved into it. A reopened ticket goes back to the group it had |
| L11 | 12.3 | Which assets take a ticket | Any live asset that is not disposed. A disposed asset takes no new ticket and no reopen; its open tickets can still be worked on or cancelled |
| L12 | 12.3 | What the reporter needs to cancel or comment | `ticket.create`, so someone who lost that right only looks. Every action also needs `ticket.view` |
| L13 | 12.3 | Comments on a done or cancelled ticket | Allowed |
| L14 | 12.3 | One timeline line per action, but a refusal can hand over to the backup | Two lines and two events: `refused` by the person, then `backup` by the system (§7 lists both, and 12.1 draws both) |
| L15 | 12.4 | Finished tickets in the list | The four views show open tickets only. Done and Cancelled come through the Status filter |
| L16 | 12.4 | What "Mine" means | Assigned to me, or reported by me |
| L17 | 12.4 | What "Unassigned" means | Open tickets with nobody on them, also those with no group yet |
| L18 | 12.4 | First view and order | The list opens on Mine. High priority first, then the oldest; finished tickets newest first |
| L19 | 12.5 | Which open tickets the report form shows when the asset has several | All types, also planned ones. The newest three with a link each, then how many more |
| L20 | 12.6 | Who did the work when the lead presses Finish | The person who has the ticket. The presser, if that person has left. A contractor job names only the vendor |
| L21 | 12.6 | When a ticket can be finished | Only from In progress. An assigned or held ticket is started or resumed first |
| L22 | 12.6 | Rights to close or reopen a ticket from the service side | The service right is enough: `obligation.complete` for Record completion, `service_record.update` for Undo. No ticket right is asked |
| L23 | 12.6 | Undo of an older completion | Refused while a later one that moved the due date stands: undo the later one first (as in 5.2) |
| L24 | 12.6 | Undo on a disposed asset | Refused when it would reopen a ticket, until the asset is back (follows L11) |
| L25 | 12.6 | Backup after an undo | Can be used once more (follows L8) |
| L26 | 12.6 | Who reads "What was done" on the timeline | For a repair, everybody who sees the ticket. For a planned service, only people with `service_record.view` |
| L27 | 12.6 | Files in the Finish dialog | Kept, as in Record completion, for people with `service_record.create`. The drawing has none |
| L28 | 12.7 | A switched-off rule and an inactive group | It may keep that group. It cannot be switched on until the group is active again or another one is picked |
| L29 | 12.7 | Where a new rule goes | Last, just above the default. An admin moves it up. An edit keeps its place |
| L30 | 12.7 | An asset with no location or no criticality | It never fits a rule that names one. It goes to a later rule or the default |
| L31 | 12.7 | What the service count includes | Services that are not paused, and only those the person may see. No count for someone without the right to see services or assets |
| L32 | 12.8 | Where the switch for automatic tickets sits | At the top of the Ticket rules tab, saved at once. The screens draw it on the SLA tab, which comes in 12.10 |
| L33 | 12.8 | Who may press "Open ticket" | Anyone who may raise tickets and see tickets and services: Tenant Admin, Plant Manager, Planner, Technician. If a person cancelled the ticket for this due date, only someone who may reopen it can open it again |
| L34 | 12.8 | The ticket for this due date is already done | No second one, by the job or by hand |
| L35 | 12.8 | A paused service is active again | Its ticket goes back to New in the group it had, with nobody on it. With the switch off it comes back only by hand |
| L36 | 12.8 | Where the ticket shows | A Ticket column after Status on Maintenance (the screens draw it last, where it would be off a laptop screen). Not on the asset page |
| L37 | 12.9 | A new, moved or refused ticket whose group has no lead, or whose lead may not see it, or that has no group | The people who may manage tickets there are told (`ticket.manage` with the asset in scope: Tenant Admin, Plant Manager, Planner). Each of them gets the alert and the email |
| L38 | 12.9 | Reopened tickets and undone work (not in the §7 table) | Reopened: as a new ticket, the lead. Undone: the person who has the ticket again, or the lead if nobody has it. Both by email |
| L39 | 12.9 | What the system does | Opened or reopened by the job: the lead. Cancelled by the job or by an undo: only the person who opened the ticket by hand, as "Cancelled automatically". A due date that follows the service: nobody |
| L40 | 12.9 | "Email: No" for finished and cancelled | Never emailed, also not in the daily summary. In the app only |
| L41 | 12.9 | Sharing the 100 emails a day | Daily summaries go first. Ticket emails stop at 60 a day (UTC, as Resend counts). The rest waits and is grouped into fewer emails after 05:30 in India |
| L42 | 12.9 | The alert was already read in the app | The email still goes, as every ticket gets one (decision 9) |
| L43 | 12.9 | An engineer whose ticket is given to someone else, moved or cancelled | Not told, as in the §7 table |
| L44 | 12.10 | Tickets that are open when this goes live | Their clocks start at go-live, so nothing is handed over or alerted at once. Somebody who already has a ticket gets no respond target. A planned ticket whose due date has passed shows as late, with no alert |
| L45 | 12.10 | The clocks after an undo or a reopen | A reopened ticket starts both clocks again. After an undo the fix clock goes on from where it stopped when the ticket was finished; respond starts again only if nobody has the ticket. A planned ticket keeps the end of its due date |
| L46 | 12.10 | Changed SLA hours | Only for clocks that start later. A move takes the respond hours of that day, and a priority change the fix hours of that day, counted from the same start |
| L47 | 12.10 | A planned ticket opened for a service that is already overdue | Late at once. The new-ticket alert goes as always, and no second one about being late |
| L48 | 12.10 | What counts as responded | Somebody has the ticket, by a person's action or by the hand-over to the backup. After a hand-over by the timer it shows Late. A refusal with nobody to take over ends it: the target stays, and if it then passes the lead is told once more |
| L49 | 12.10 | A backup who got the ticket from a person and refuses | Counts as used. The timer and a later refusal do not give it to them again. A move, a reopen or an undo clears it (L8) |
| L50 | 12.10 | The backup after a member left (L4) | The respond time starts again, and the backup gets the ticket if nobody takes it in time. A login that is switched off for a while counts as left |
| L51 | 12.10 | A target that changes after it was missed | If the new target is still ahead, the ticket is no longer late and can be late again, with a new alert. A higher priority can make a ticket late at once: the lead and the assignee are told |
| L52 | 12.10 | Limits for the hours | Whole hours from 1 to 2160 (90 days) |
| L53 | 12.11 | What the sender needs, when they may not see vendors or coverage | The sender must be able to see vendors, coverage and the asset. Nobody gets a new right: the starter Technician has all three already. A custom role without them has no button. Without the right to see locations, the email leaves the location out |
| L54 | 12.11 | A failed email and the limits | It does not use the ticket's hour, so the sender can try again at once. It does count for the day |
| L55 | 12.11 | A sender without a usable email address | Cannot send. The page says why, because the vendor could not reply |
| L56 | 12.11 | Is the sent text kept | No. Who, which vendor and contact, when and the status are kept. The text and the address are kept only while the email waits (23 hours at most), and nobody can read that queue. The timeline says an email went to the vendor, without the text or the note |
| L57 | 12.11 | An asset without active cover | No button. The Coverage line on the ticket shows there is none. Somebody who opens the page by its address gets a clear message |
| L58 | 12.11 | Sharing the 100 emails a day (with L41) | Vendor emails go first and take their place out of the 60 for ticket emails. All companies together: 20 a day. One company: 10 of them for now, and the 50 of L5 once the plan is bigger. So 20 stay free for summaries and password resets. UTC day |
| L59 | 12.11 | When the email service does not take it | Tried again after 15 minutes, 1 hour and 4 hours, then given up. An address the service refuses is given up at once. The sender is told in the app and by email, and the timeline says it was not sent |
| L60 | 12.11 | Something changes while an email waits | It is not sent if the ticket was closed, the contact, its address or the cover changed, or the sender left. The sender is told |
| L61 | 12.11 | A second email while one waits | Not possible for that ticket |
| L62 | 12.11 | The first vendor by T7 has no contact with an email | It stays picked, with a message. The sender picks another vendor. The vendor's own general email address is not used |
| L63 | 12.11 | Vendors with special cases | An inactive vendor with active cover can be emailed. A vendor with two covers is listed once, with its best one. The last day of a cover counts as covered |
| L64 | 12.11 | Addresses with letters outside ASCII | Not offered as a contact |
| L65 | 12.12 | How many photos on one ticket | 10. Removed photos do not count |
| L66 | 12.12 | Size and format | The page turns every photo into a JPEG, longest side 1600 px, about 0.4 MB. The database refuses anything that is not labelled JPEG or is over 1 MB. The original is not kept |
| L67 | 12.12 | Who removes a photo | The person who added it, while they may still comment, and whoever can assign the ticket. It cannot be put back |
| L68 | 12.12 | Who adds a photo, and when | Whoever may comment on the ticket, so also on a finished or cancelled one |
| L69 | 12.12 | Timeline and alerts | One line, "added photos" or "removed photos". Photos one person adds within 10 minutes share a line. No alert and no email |
| L70 | 12.12 | The file of a removed photo | Nobody can open it, but it stays in storage and uses space. So does a file whose row was refused. A clean-up job is later |
| L71 | 12.12 | How the page opens a photo | With the login, not with a link, so no link is made that somebody could pass on. The browser asks again each time and downloads an unchanged photo only once |
| L72 | 12.12 | A photo the browser cannot read (HEIC on some devices) | A message that names the file. The original is not uploaded |
| L73 | 12.12 | Camera and gallery | Two buttons on a phone, because the gallery picker of newer Android phones has no camera. A computer shows only "Choose photos" |
| L74 | 12.12 | Small pictures | The same file as the full photo, loaded only when it comes into view. A separate small copy would double the files |
| L75 | 12.12 | Is the content of the file checked | No, only its label and size. Postgres cannot read the file. It is always served as a picture, so a browser does not run it |
| L76 | 12.13 | What a sentence can do | Make one new rule. It does not change, switch off or delete a rule, and it does not touch the default rule or the SLA |
| L77 | 12.13 | When a name counts as found | When it is the same as the name or code, or when every word typed is in the name (a plural s does not matter). A name that only looks alike is offered in the list, never filled in. More than one match also stays empty |
| L78 | 12.13 | Days before, or a service type, and no ticket type | The rule is for planned tickets, because only those have a due date. With "breakdown" or "request" in the sentence, the days or the service type are left out and named |
| L79 | 12.13 | Is the sentence kept | No. The AI usage log keeps who, when and the cost, not the sentence or the answer, and not whether the rule was saved |
| L80 | 12.13 | A sentence with more than one rule, or two values for one field | The first is filled in, the rest is listed. The admin writes a second sentence for it |
| L81 | 12.13 | A category, location or group that is switched off | Not filled in, and named as switched off |
| L82 | 12.13 | Shifts and free people | The model is told to list them as not supported, even when a group has such a name. The admin can pick that group in the form |
| L83 | 12.13 | Saving while parts are left out | Allowed after a question that lists the parts, because the rule may take more tickets than the admin asked for |
| L84 | 12.13 | Where the new rule goes | Last, just above the default, as with New rule (L29) |
| L85 | 12.14 | Automatic tickets in the demo | Off. Switched on, the next job opens 7 tickets and sends 7 alerts and 2 emails. The admin can switch it on live in front of a customer |
| L86 | 12.14 | Do the demo tickets alert or email anyone | No. They are written as history, without the alert events, and their late marks are already set, so the SLA job leaves them alone too |
| L87 | 12.14 | The service and cover alerts of a new copy | Silenced as well, so Alerts start empty. Before, a run gave about 89 alerts to each of admin, manager and planner, and 3 summary emails |
| L88 | 12.14 | The AI add-on after a re-run | Not in the script, because it can cost money (up to $5 a month, the default limit). It is added by hand with the line in the README |
| L89 | 12.14 | Planned work on the Pune compressors | No rule takes it, so it goes to the default group. The 12.13 sentence then changes something a customer can see |
| L90 | 12.14 | A demo user is missing | Another demo user who may work on tickets takes the place, and the admin leads. With nobody who may, no tickets are made and a NOTICE says so |
| L91 | 12.14 | The vendor contact of Shree Ganesh Engineering Works | Moved to `works@sgew.example`. It was on `example.com`; now every demo contact is on `.example`, which nobody can own |
| L92 | 12.14 | Photos, vendor emails and AI use in the demo tickets | None. A timeline line with no photo or email behind it would be false |

L85 to L92: used in 12.14, **to be confirmed by the owner**.

L76 to L84: used in 12.13, **to be confirmed by the owner**.

L65 to L75: used in 12.12, **to be confirmed by the owner**.

L5 and L53 to L64: **confirmed by the owner, 2 Jan 2027**.

L4 and L44 to L52, and L1 for SLA: **confirmed by the owner, 2 Jan 2027**.

L2 and L32 to L36: **confirmed by the owner, 2 Jan 2027**. L3 and L37 to L43: **confirmed by the owner, 2 Jan 2027**.

L6 to L31: **confirmed by the owner, 1 Jan 2027**.

## 2. Facts checked in the code (1 Jan 2027)

- **No table holds** engineer skills, shifts, leave or workload, and there is no ticket or assignee.
- `private.user_can(tenant, user, domain, operation, asset)` (9.1) answers "may this person work on this asset", with their location and category scope. Group pickers and hand-overs reuse it.
- `service_record.obligation_id` is `not null`, so a repair outside a scheduled service cannot be recorded today. The knowledge base §12 line "becomes a work order without schema change" is wrong, as open-items part 6 already says.
- `complete_obligation` queues two completions of one service but accepts both. On a fixed-date rule the second one skips a whole period. §5 fixes this.
- `undo_completion` assumes an obligation. Its outbox event needs a non-null `aggregate_id`.
- `undo_completion` can restore the wrong due date on a fixed-date rule (found by reading the code, not run). Quarterly from 31 Mar, done early on 17 Mar, then done on 30 Jun: undoing the June completion gives 31 Mar, not 30 Jun, because the insert rule takes the first slot after the last done date. §5 fixes this.
- `security_members()` needs `users_security.view`, which a Plant Manager does not hold. The member picker needs its own function.
- Due-service alerts go to holders of `obligation.update`, so a Technician gets none today.
- `fan_out_events` was last replaced in 9.2, `complete_obligation`, `undo_completion` and `can_upload_attachment` in 6.1, `seed_starter_groups` in 5.2. Copy those versions.
- `asset_coverage` returns one best row per cover group (warranty, amc, other), so an asset can show both a warranty vendor and an AMC vendor (T7).
- **No screen invites users.** Logins come from a script (OQ-16). Many Reporters means many script runs until an invite story exists.

## 3. Life cycle

```
new ──assign, take, backup──> assigned ──start──> in_progress ──finish──> done
 ^                              │                  │   ^                   │
 └──refused, no backup──────────┘                hold  resume              │
                                                   v   │                   │
                                                  on_hold                  │
 any open status ──cancel──> cancelled ──reopen──> new      undo ──> assigned or new
```

Fixed system codes (a check), like asset status. Open means new, assigned, in_progress or on_hold.

| Action | Who | Notes |
|---|---|---|
| Raise | `ticket.create` | Breakdown or request on a live asset in scope. Planned tickets come from the job or "Open ticket" |
| Assign | `ticket.manage`, or the lead or backup of the ticket's group with `ticket.work` | To a member of that group who passes `user_can(..., 'ticket', 'work', asset)` |
| Take | A group member with `ticket.work` | Only from new |
| Move to another group | Anyone with `ticket.work` or `ticket.manage`, in the group or not (owner, 1 Jan 2027) | Needs a reason. Back to new with no assignee, respond clock restarts. A Reporter cannot move a ticket |
| Start, hold, resume | The assignee, or as assign | Hold needs a reason |
| Refuse | The assignee | Needs a reason. §3.1 |
| Finish | The assignee, or as assign | Plus the right the record needs (§5) |
| Change priority or title | As assign | Priority change recomputes the fix target |
| Cancel | As assign. The reporter, only while new | Needs a reason |
| Reopen a cancelled ticket | As assign | |
| Comment | The reporter, or `ticket.work` or `ticket.manage` | |

Every action is a definer function that checks the tenant, the right, `asset_in_scope` and `tenant_can_write()`, locks the ticket, writes one `ticket_event` and one outbox event. No open table writes (CLAUDE.md §7.8).

### 3.1 Refusal and backup

- **Refused, or `respond_by` has passed with no assignee:** if the group has a backup who can work on the asset, is not the person who refused, and has not been used on this ticket (`backup_at` is null), the ticket is assigned to them and `backup_at` is set. The lead is told.
- **Otherwise:** the ticket is new, and the lead is told. It never loops.
- **No lead, or no group:** holders of `ticket.manage` with the asset in scope are told.

As built in 12.10 (migration `12_10_ticket_sla`, tests in `12_10_ticket_sla.test.sql`):

- **One place for the clocks:** the trigger `private.ticket_clocks` on `ticket`. Every action and the job only change the status, group, priority or due date, as before, and the trigger sets and moves the targets. An open ticket whose target is null gets one that starts now. To restart a clock, an action sets its target to null.
- **When they move:** a move and a member who left restart respond. The fix target moves on by the time on hold, however the hold ends, and follows the due date of a planned ticket.
- **Planned:** the last second of the due date in the company's time zone at that moment. A company that changes its time zone keeps the targets of its open tickets.
- **Missed marks:** `respond_missed_at` and `fix_missed_at` are set once per target, so the job acts once. A ticket that is finished late before the job comes by gets its mark without an alert.
- **Backup:** `private.ticket_backup` says who may get the ticket. A refusal and the timer both use it.

## 4. Tables

All follow the 1.4 pattern with the 6.1 scope clause on `asset_id` where there is an asset, standard columns, audit trigger and a `tests.cross_tenant` line.

### 4.1 `assignment_group` and `assignment_group_member` (12.2, domain `ticket_config`)

| Table | Columns |
|---|---|
| `assignment_group` | `name` (1 to 80, unique per tenant among live rows), `is_active` |
| `assignment_group_member` | `assignment_group_id`, `user_id` (FK to `tenant_membership (tenant_id, user_id)`), `role` check `lead`, `backup`, `member` |

- One live row per person per group. At most one live lead and one live backup per group (partial uniques).
- Groups are deactivated, not deleted. An inactive group takes no new tickets. It cannot be deactivated while a rule or the default uses it.
- Select needs `ticket.view` or `ticket_config.view`, because the ticket page shows the group and its people. Writes need `ticket_config.manage`.
- `public.ticket_people()` lists active people who hold `ticket.work` (id and name), for `ticket_config.manage`. Names elsewhere come from `private.member_name`.
- The screen says "Assignment groups", because Security already has "Groups".

### 4.2 `ticket` (12.3, domain `ticket`)

| Column | Type | Notes |
|---|---|---|
| `ticket_no` | bigint | Per tenant from `private.ticket_counter`. Shown as T-123. `unique (tenant_id, ticket_no)` |
| `ticket_type` | text | `breakdown`, `planned`, `request` |
| `asset_id` | uuid not null | |
| `title`, `details` | text | 1 to 200, up to 4,000. A planned ticket takes the obligation name |
| `priority` | text | `high`, `medium`, `low` (T6) |
| `status` | text | §3 |
| `assignment_group_id` | uuid null | Null means no rule matched |
| `assignee_user_id` | uuid null | Null while new. Always set in assigned, in_progress and on_hold. Kept on done and cancelled |
| `reported_by_user_id` | uuid null | Null means the job |
| `obligation_id`, `obligation_due_date` | uuid, date, null | Both set exactly when the type is planned |
| `started_at`, `finished_at`, `held_at` | timestamptz null | |
| `cancelled_by_user_id` | uuid null | Cancelled with null here means the system did it |
| `backup_at` | timestamptz null | The backup was used (§3.1) |
| `respond_by`, `responded_at`, `respond_missed_at`, `fix_by`, `fix_missed_at` | timestamptz null | 12.10, set by a trigger (§3.1) |
| `fix_hours` | smallint null | 12.10: the hours inside `fix_by`, for a later priority change. Null when planned |

- **Never two tickets for one service:** unique `(tenant_id, obligation_id)` while open, and unique `(tenant_id, obligation_id, obligation_due_date)`. A cancelled ticket is reopened, not copied.
- No insert or update grant. Tickets are cancelled, never deleted.
- Other indexes: open tickets by `(tenant_id, status, priority, created_at)`, by assignee, by group, by asset.

### 4.3 `ticket_event` (12.3, domain `ticket`)

`ticket_id`, `asset_id` (for scope), `kind`, `actor_user_id` (null means the system), `note` (up to 2,000), `data jsonb` (from and to, and the rule that chose the group), `created_at`. Append-only, written only by the actions. This is the timeline every ticket viewer can read; `audit_log` needs its own right.

As built in 12.3:

- **Kinds:** opened, assigned, moved, started, held, resumed, refused, backup, edited, cancelled, reopened, commented. Later stories add theirs to the check. Taking a ticket is `assigned` with the actor as the new assignee (§7).
- **No audit trigger on this table.** It is append-only and already the record of who did what. `ticket` has one.
- **Two families of outbox events**, as for assets. `ticket.insert` and `ticket.update` come from the audit trigger, one per changed row. `ticket.<kind>` comes from the action, one per timeline row, with `ticket_event_id` in the payload. A reader lists the kinds it wants, as `fan_out_events` does. Matching `ticket.%` counts an action twice.
- **The payload** has the ticket number, title, status, asset, group, assignee, reporter and actor, and no reason or comment text. 12.9 adds the recipients (§7).
- **`private.lock_ticket`** holds the whole "Who" column of §3. Later actions (finish, vendor email, photos) call it too.
- **Names:** `raise_ticket`, `assign_ticket`, `take_ticket`, `move_ticket`, `start_ticket`, `hold_ticket`, `resume_ticket`, `refuse_ticket`, `edit_ticket`, `cancel_ticket`, `reopen_ticket`, `comment_ticket`.

### 4.4 `ticket_rule` and `ticket_setting` (12.7, domain `ticket_config`)

| Table | Columns |
|---|---|
| `ticket_rule` | `sort_order`, `is_active`, conditions `ticket_type`, `category_id`, `location_id`, `criticality`, `obligation_type` (null means any), result `assignment_group_id`, `lead_days` (0 to 365, planned only, null means the default) |
| `ticket_setting` | One row per tenant: `default_group_id`, `default_lead_days` (7). No row means the defaults. `auto_create_from date` (12.8): the day the switch was turned on, null means off. Six SLA hour columns (12.10, T1): `respond_breakdown_hours`, `respond_planned_hours`, `respond_request_hours`, `fix_high_hours`, `fix_medium_hours`, `fix_low_hours`, saved by `save_ticket_sla` |

- `private.match_ticket_rule(tenant, type, asset, obligation_type)` returns the first active match in `sort_order`, else the default. Category and location match their children too.
- The default is the bottom row of the screen. It is a setting, so it cannot be deleted or reordered.
- Before saving, the screen shows how many live services the rule matches now.
- A rule change affects new tickets only.

As built in 12.7 (migrations `12_7_ticket_rule` and `12_7_raise_by_rule`, tests in `12_7_ticket_rules.test.sql`):

- **The match always gives one row:** `rule_id` (null: no rule fitted), `assignment_group_id` (null: no default either) and `lead_days` (the rule's, else the default, else 7). It is granted to nobody and takes the tenant as an argument, so the 12.8 job can call it.
- **Planned only:** `obligation_type` and `lead_days` are refused on a breakdown or request rule. A rule for any type with a service type fits planned tickets only.
- **`raise_ticket`** writes `to` (the group) and `rule_id` in the `opened` event. Someone who only raises tickets sees on the timeline that a rule chose the group, not what the rule says.
- **Groups in use:** two triggers keep an active rule and the default on an active group, from both sides. The refusals are 23514 (the group is not active) and 23503 (the group is in use).
- **Order:** `swap_ticket_rules(upper, lower)` changes two neighbours under a lock per tenant. If they are no longer neighbours, because someone else moved a rule, it is refused and the list reloads.
- **The count** is the rule's own matches. The screen says that a higher rule may take some of them.

### 4.5 Later tables

- `ticket_attachment` (12.12): a copy of `service_record_attachment` with `ticket_id`. Details below.
- `private.ticket_email` (12.9): the queue, with the same claim, retry and backoff as `notification_email`. RLS on, no policies.
- `private.vendor_email` (12.11): one row per email to a vendor (§8). RLS on, no policies.

As built in 12.12 (migration `12_12_ticket_photos`, `apps/web/src/Photos.tsx`, tests in `12_12_ticket_photos.test.sql`, `services/api/test/ticket-photos.test.ts` and `Photos.test.tsx`):

- **Same bucket, same rules:** the private `attachments` bucket of 3.6, path `<tenant>/ticket/<ticket>/<photo>`. `private.can_upload_attachment` and the read policy `attachments_select` have a third branch. The asset and service record branches are unchanged. There is still no update or delete policy on stored files.
- **Order:** the file goes up first, then its row. A file without a row cannot be opened. The row's trigger takes the type and size from the stored file, not from the browser, and the file must be the caller's own.
- **Add:** `private.can_add_ticket_photo` (may comment, and fewer than 10), asked by the upload and by the row. The row's trigger locks the ticket, so two uploads at once cannot pass the limit. `private.ticket_photos_full` is the one place with the number.
- **Open:** whoever may see the ticket, by the row's own RLS (tenant, `ticket.view`, scope of the asset).
- **Remove:** `private.can_remove_ticket_photo` (L67). A removal sets `deleted_at`. The file can then no longer be opened and no new link can be made. A link made before the removal works until it runs out.
- **Links:** the page makes none (L71). A user who may open a photo can ask the Storage API for a link and choose how long it works. This is the same for asset and service files.
- **Timeline:** `photo_added` and `photo_removed` in `ticket_event`. `fan_out_events` does not name them, so nobody is alerted.
- **Shrinking in the browser:** drawing the photo again turns it upright and leaves out the hidden data (place, camera). A test photo of 6.2 MB became 0.34 MB.
- **Report a problem:** the ticket is made first, then the photos go up. If a photo fails, the ticket stands and the page offers "Try again", which makes no second ticket and no second photo.

## 5. Finishing a ticket (12.6)

**Built** in migrations `12_6_service_record_ticket` and `12_6_finish_ticket`; tests in `12_6_finish_ticket.test.sql`.

- **Schema:** `service_record` gains `ticket_id` (one live record per ticket), and `prev_next_due_date` with `prev_rule`: the due date and the rule before the completion, which undo needs for a fixed-date service. `obligation_id` becomes nullable, with a check that a record has an obligation or a ticket.
- **Planned:** `finish_ticket` locks the obligation, then the ticket, checks the ticket is still open, then calls `complete_obligation`. That function closes the open ticket of the service and links the record. "Record completion" on Maintenance takes the same path, so both give one record and one closed ticket.
- **Two people at once:** `complete_obligation` gains `p_expected_due date default null`. The web sends the due date the user saw. If it has moved, the call is refused as already completed. This also fixes the double completion noted in §2. A call without the date (a web page from before 12.6) is still accepted as before.
- **Back-dated** completions that do not move the due date leave the ticket open. Finishing a planned ticket with such a date is refused.
- **Breakdown or request:** `finish_ticket` inserts the record itself (`service_record.create`), with no obligation and `advanced = false`.
- **Cost** stays behind `service_values`, as in 5.2. No cost goes into an event, alert or email.
- **Undo:** the service's due date must go back to what it was before that completion (see §2), which is the ticket's due date. If the rule was edited since, the new rule's date wins (5.2 S4) and the ticket follows it. The ticket reopens, as assigned if it still has an assignee, else new. If the next ticket of that service is already open, the system cancels it first. Records without an obligation skip the date logic and write only the ticket's event. A record from before 12.6 has no saved due date, so its undo works as before.
- **Events:** `done` and `undone` in `ticket_event`, so `ticket.done` and `ticket.undone` in the outbox. A next ticket cancelled by an undo carries `reopened_no`.
- **Reads:** `service_record_view` has `ticket_id`; `service_history` and the Completed list show the ticket number, and its title where there is no obligation. `obligation_id` can be null in the web types.

## 6. The job (12.8, 12.10)

`private.run_ticket_job(p_now, p_batch, p_budget)`, `pg_cron` entry `assetly_ticket`, every 5 minutes, active tenants only, batched like the 5.1 job.

1. **Tidy (12.8):** open planned tickets whose service is paused or removed are cancelled by the system. If the due date moved, the open ticket follows it, unless that date already has a ticket.
2. **Open (12.8):** for tenants with auto-create on, live services with `next_due_date` from `auto_create_from` up to today plus the matched lead days (L2), with no ticket for that date. A ticket the system cancelled is reopened. One a person cancelled is left alone.
3. **Late to respond (12.10):** §3.1.
4. **Late to fix (12.10):** `fix_missed_at` is set once, one alert.

"Open ticket" on Maintenance opens a planned ticket by hand at any time, for overdue services too. The open-ticket unique index settles a race with the job.

As built in 12.8 (migration `12_8_auto_tickets`, tests in `12_8_auto_tickets.test.sql`):

- **One insert path:** `private.put_planned_ticket` makes or reopens the ticket for the job and for `open_planned_ticket`. It writes `to` and `rule_id` in the `opened` event, as `raise_ticket` does.
- **The switch:** `set_auto_tickets(on)`. Turning it on again while it is on keeps the day. Off and on again starts from today, so services that fell overdue in between get no ticket.
- **Dates:** "today" is the tenant's own date. The lead is the smaller of the rule's days and half the interval in whole days (L2): weekly 3, daily 0.
- **Locks:** the service first, then its ticket, as in 12.6. The job skips a row that someone holds and takes it in the next run. It opens a ticket only if the due date is still the one it listed, so a completion saved meanwhile does not open the next period's ticket early.
- **Limits:** 500 changes per tenant and step, 4 seconds per run. A run is one transaction and holds the tenant's ticket counter, so it stays under the 8 second limit of a web request. One bad row or tenant is logged as a warning and the rest go on.
- **Rules:** the match runs once per kind of asset (category, location, criticality), not once per service. A new rule condition on assets must be added to `private.open_due_tickets` too.
- **System actions:** a system cancel has no `cancelled_by_user_id` and says why in the event (`reason`: `paused` or `removed`). A date that follows the service is an `edited` event with `from_due` and `to_due`.
- **Alerts:** from 12.9 (§7). Until that is on staging, the switch stays off there.

As built in 12.10:

- **Order of a run:** tidy, members who left (L4), late to respond, late to fix, then open. Tidying comes first, so a paused or moved service makes no false alert. Opening comes last, so a backlog of new tickets cannot use up the time of the late steps.
- **Locks:** the new steps lock only the ticket, with `skip locked`.
- **Speed:** measured locally with 500 late tickets in each step: hand-overs 2 to 5.5 s, late to fix 2 to 3 s, tickets of people who left 3 to 4 s, and the alerts for the resulting 1,000 events 7.5 to 9 s. A run with nothing to do takes under 0.1 s. One job run stops after its 4 second budget (about 300 tickets here) and the next run, 5 minutes later, goes on.

BL-1 (background jobs monitor) must cover this job too.

## 7. Alerts and email (12.9)

| Event | In-app | Email |
|---|---|---|
| `ticket.opened`, and a move to another group | Lead of the group it is now in | Yes |
| `ticket.assigned` | Assignee, unless they took it | Yes |
| `ticket.refused` | Lead | Yes |
| `ticket.backup` | Backup and lead | Yes |
| `ticket.fix_missed` (12.10) | Lead and assignee | Yes |
| `ticket.respond_missed` (12.10): nobody had it in time and no backup can take it | Lead | Yes |
| `ticket.unassigned` (12.10): the person who had it left (L4) | Lead | Yes |
| `ticket.vendor_email_failed` (12.11): an email to the vendor was given up | The person who sent it | Yes |
| `ticket.done`, `ticket.cancelled` | Reporter, unless they did it | No |

- The fan-out works out the recipients from the event's payload (group, assignee, reporter, actor), checks each with `user_can(..., 'ticket', 'view', asset)` and writes `notification` rows with domain `ticket`. The plan had the action do it; this way no action changes and no list of people sits in the outbox.
- **Grouping:** the fan-out attaches each alert to the person's pending `ticket_email` row, or makes one. `/jobs/email` sends it on the existing 15-minute schedule. Those alerts get `emailed_on` at once, so the daily summary does not repeat them.
- **Later:** telling every member of the group when a ticket has no assignee. Skipped for now because of the email limit below (owner, 1 Jan 2027).
- **Volume:** the Resend free plan was 100 emails a day when chosen (data-model-goal9.md §6). Check the plan before pilots.

As built in 12.9 (migration `12_9_ticket_alerts`, `services/api/src/email.ts`, tests in `12_9_ticket_alerts.test.sql` and `services/api/test/email.test.ts`):

- **Who:** `private.ticket_alert_users(event)` is the one place. Leans L37 to L39 and L43 fill the gaps of the table. Nobody hears of their own action, and two roles in one person give one alert.
- **The queue:** `private.ticket_email`, linked from `notification.ticket_email_id`. A row collects alerts until it is claimed, and is closed from then on, also after a failed send. So its text never changes under the same idempotency key, and an alert that comes during a send starts the next row.
- **Claim:** `claim_ticket_email(daily cap)` gives one email at a time. `finish_ticket_email` has the 9.1 retries (15 min, 1 h, 4 h, 12 h, failed after 5). After a failure a person can get two emails in one run: the old one and the new one.
- **Limits:** summaries first, then at most 60 ticket emails per UTC day (`TICKET_EMAILS_PER_DAY` in `email.ts`; raise it with the plan). Since 12.11, vendor emails sent that day count in the 60 (L58). When Resend answers 429, the run stops, no try is counted, and the next run goes on. Open rows keep collecting, so a day without email ends in one email per person and not in many. With more than about 40 people who get a daily summary, the free plan is too small: on such a day the summaries take the ticket emails' share. Both cases are logged (the service logs an error on a refusal, Postgres a warning at the cap).
- **Daily summary:** `queue_email_digests` and `claim_emails` leave domain `ticket` out. `emailed_on` is set when the alert joins an email.
- **The text:** at most 20 tickets and "And N more". No title in the subject, and control, line-break and text-direction characters are taken out. No reason, comment or cost is in the event, so none is in the alert.
- **Speed:** 500 new tickets for one lead: 1.4 s in one fan-out run. 500 with no group and 14 managers (7,000 alerts): 7 s. It runs in the background, every minute.

## 8. Vendor email (12.11)

- On an open ticket whose asset has active cover: vendor by T7, contact (primary first), an optional note, a preview, then Send. Allowed for the assignee and anyone who can assign.
- **In the email:** company name, asset name, tag, serial, model, location, problem title and details, cover type, contract reference and end date, the note, and the sender's name and email. **Never** contract value or cost.
- Reply-To is the sender. Replies are not read by Assetly.
- One template serves the preview and the send. Plain text only, cleaned as in 9.1, because titles and notes are user text.
- Needs `replyTo` on `Mail` in `services/api/src/email.ts`.
- OQ-31 (privacy) still applies: vendor contacts and the sender's address leave the system. Revisit before the first paying customer.

As built in 12.11 (migration `12_11_vendor_email`, `renderVendor` and `sendVendorEmail` in `services/api/src/email.ts`, `apps/web/src/VendorEmail.tsx`, tests in `12_11_vendor_email.test.sql`, `services/api/test/vendor-email.test.ts` and `VendorEmail.test.tsx`):

- **The browser sends only** the vendor and contact ids, the note (1,000 characters at most) and a fingerprint of the preview. The database works out the address and every fact again. If the fingerprint does not match, nothing is sent and the page shows the new text. So what the person saw is what goes out.
- **Two routes:** `POST /tickets/:id/vendor-email/preview` and `POST /tickets/:id/vendor-email`. Both run as the user. `private.vendor_email_draft` and `private.send_vendor_email` check the tenant, the rights (L53), the ticket (`lock_ticket`), the cover and the limits.
- **No money:** the functions never read contract value, rates or cost. A test reads the function text and another puts a value on the contract.
- **The queue is its own table,** `private.vendor_email`, and not `ticket_email` as planned. That one groups alerts per person, and this one is one email to somebody outside. RLS on, no policies, no grants. `facts` holds the text and address while the email waits and is emptied after.
- **Send:** the row is saved first, then sent at once. If that fails, `/jobs/email` (every 15 minutes) tries again, before the summaries. The row id is the idempotency key. Resend forgets a key after 24 hours, so nothing is tried after 23. That is why it is never sent twice.
- **Limits** sit in `private.vendor_email_limits()`: change them there with the plan. One lock per ticket and one for the day keep two taps, or two people, to one email.
- **Timeline:** `vendor_emailed` when it really went, by the sender. `vendor_email_failed` by the system when it was given up. The vendor's name is shown only to people who may see vendors. The address is never there.
- **Status and clocks** do not change. A ticket on hold can send too.
- **Date format:** `formatDate` printed "dd MMM yyyy" as "02M" since 9.1. Fixed here, as the vendor sees it.
- **OQ-31 stays postponed.** What leaves the system is the list above, to Resend and to the vendor.

## 9. Plain-English rules (12.13)

- New gateway feature `ticket_rule`: one line in `private.ai_begin` (right: `ticket_config.manage`), one in the `ai_call` check, `POST /ai/ticket-rule`.
- The model gets the rule's fields and the admin's sentence, and returns the §4.4 shape as JSON. Code matches names to categories, locations and groups with `matchRef`, and checks every value.
- The rule form opens filled in, marked "AI-suggested". Nothing is saved until the admin saves.
- **It names what it cannot do.** "Night shift" or "whoever is free" is listed as not supported, never guessed.
- Cost: one call per rule written, about the size of a 10.9 chat draft ($0.0013, data-model-goal10.md §2.8). Running a rule costs nothing.
- Needs the AI add-on, and a working Anthropic key on staging to review.

As built (12.13, leans L76 to L84):

- **Every field is required in the model's answer, `null` when the sentence does not say it.** On staging (2 Jan 2027) the first version had optional fields, and the model left them all out, so the form stayed empty.
- **The model gets the sentence only.** No category, location or group name is sent to it. The sentence is passed as data, and the instructions say so.
- **Code decides** (`services/api/src/ticket-rule.ts`): every value is checked against what a rule can have, and names are matched among what the admin can see, in a read-only transaction. A name that is not in the sentence is refused. Text the model made up is never shown; the whole sentence is shown instead.
- **Every part that is not used is listed**, with the reason: not found, only lookalikes, more than one match, switched off, not a possible value, for planned tickets only, not supported, or a second rule.
- **Who:** `ticket_config.manage` in a company that can write. Without it the service answers 403 before any model call, and `private.ai_begin` checks the right again. The box shows only with that right and the AI add-on.
- **Saving** goes through `save_ticket_rule`, as for a rule filled in by hand. The service writes no rule.
- **If it fails**, the sentence stays and New rule works as before.
- **Known limit:** if the model drops a part without naming it, code cannot tell. So the sentence is shown above the filled-in form, to compare.
- `npm run eval -- ticket_rule` has 11 cases. It needs a provider key and was **not run** in this story, so the wording is not proven with the real model and the cost is still the estimate above.

## 10. Permissions

New domains, seeded as data: `ticket` (view, create, work, manage) and `ticket_config` (view, manage).

| Domain | Tenant Admin | Plant Manager | Planner | Technician | Auditor | Reporter |
|---|---|---|---|---|---|---|
| `ticket` | all | all | all | view, create, work | view | view, create |
| `ticket_config` | view, manage | view, manage | view | none | view | none |
| `asset_core`, `location_hierarchy`, `category_config` | as today | as today | as today | as today | as today | view |
| everything else | as today | as today | as today | as today | as today | none |

- The migration adds Reporter to existing tenants and backfills the two domains into the existing starter groups, as 5.2 did. The 1.6 test grid gets the new cells and group.
- Security model §12 said to wait for Phase 2 before business-process policies. They are still not needed: lead, backup and assignee are checked inside the actions, on top of the domain.

## 11. Edge cases each story must test

| Case | Expected | Story |
|---|---|---|
| Asset moves to another location | The ticket follows the asset's scope. An assignee who loses it stays named, and the lead can reassign | 12.3 |
| Two members take the same ticket | The second is refused | 12.3 |
| Same asset already has an open ticket | Report a problem shows it first, and still allows a new one | 12.5 |
| Finish and Record completion at the same moment | One record, one closed ticket | 12.6 |
| Undo on a fixed-date service whose earlier completion was early | The due date returns to the ticket's due date, not a period before it | 12.6 |
| Undo after the next ticket opened | The next one is cancelled, the old one reopens | 12.6 |
| No rule and no default group | The ticket waits in Unassigned (12.7), managers are told (12.9) | 12.7, 12.9 |
| Job runs twice, or beside "Open ticket" | One ticket | 12.8 |
| Asset retired, then brought back | The ticket is cancelled, then reopened for the same date | 12.8 |
| Switch turned on with old overdue services | No tickets for them | 12.8 |
| 500 tickets open at once for one lead | One email | 12.9 |
| Backup refuses, or there is no backup | New, lead told, no loop | 12.10 |
| The person who has it leaves the company | New in the same group, lead told, once | 12.10 |
| Held over the fix target | Not late; the target moves by the time held | 12.10 |
| Read-only tenant | No actions, no job work | all |

## 12. Stories

Order and review points are in `stories-tracker.md`, Goal 12. This table says what each one builds.

| ID | Builds | Main checks |
|---|---|---|
| 12.0 | This document, the tracker, `CLAUDE.md` §1, open items | IDs and decisions agree |
| 12.1 | Ticket screens in `assetly-screens.html` (§3, §4.1, §4.4, §8) at laptop and phone width | Owner likes the look |
| 12.2 | Domains, Reporter, grid, §4.1 tables, `ticket_people`, settings screen | Permission steps, cross-tenant, 1.6 grid |
| 12.3 | `ticket`, `ticket_event`, counter, every §3 action except finish | Each action by role, scope, races |
| 12.4 | Tickets list (Mine, My groups, Unassigned, All) and ticket page, keyset paging as 5.3 | 375 px and 1366 px, gating |
| 12.5 | Report a problem on the asset page and after a QR scan | Reporter can raise on a phone |
| 12.6 | §5 | Both finish paths, undo, two at once |
| 12.7 | §4.4, matching, rules screen with the live count | Order, children, default |
| 12.8 | §6 steps 1 and 2, the switch, "Open ticket", ticket tag on Maintenance | Job twice, paused, moved date |
| 12.9 | §7 | Recipients, one email per person, no repeat in the summary |
| 12.10 | SLA columns and settings, §3.1 timer, §6 steps 3 and 4, late tags | Hold pause, no loop |
| 12.11 | §8 | No money in the text, limits, Reply-To |
| 12.12 | `ticket_attachment` and a third branch in `can_upload_attachment` | Cross-tenant path, removed file |
| 12.13 | §9, with an eval set as 10.3 | Wrong names, unsupported asks, AI off |
| 12.14 | Tickets in `scripts/demo-tenant.sql` | Re-run makes no doubles |

A raised ticket that fits no rule, in a company with no default group, has no group until someone moves it. Until 12.9, nobody is alerted. So auto-create stays off on staging until 12.9 is in.

**As built (12.14):** `scripts/demo-tenant.sql` adds the groups, rules, `ticket_setting` row and 18 tickets straight into the tables, as postgres, because the actions stamp "now" and a demo needs a past. Each ticket's timeline is the source: its status, people and times are worked out from it. Query 6 of `scripts/demo-tenant-check.sql` must return no row; it compares tickets with their timelines, service records and counter.

## 13. Not in Goal 12

Assigning an engineer by availability (leave, ticket limit, shifts, skills), machine-stopped time, working-hours SLA, escalation chains, approvals, labour hours and spare parts (OQ-34), vendor login, reading vendor replies, reporting without a login, tickets in `/v1`, MCP or Insights, WhatsApp alerts (9.4), setting the asset to Under maintenance from a ticket, a user invite screen.
