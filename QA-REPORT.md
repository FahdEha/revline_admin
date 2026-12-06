# REVLINE Admin Console: End-to-End QA Report

**Target:** https://revline.web.app/console/ (Firebase project `digital-garage-flutter`). This is **production**; no staging project exists.
**Date:** 3 Dec 2026
**Method:** manual functional QA in visible Chrome (Playwright), with read-only source inspection for root causes.
**Constraints:** no source changes, no deploys, no rule changes, no payments or campaigns, and passwords typed only by the owner.
**Evidence:** screenshots are in `qa-evidence/` (session 1 files are `01-*` to `4x-*`; session 2 files are `s2-*`).

---

## 1. Executive summary

| Verdict | Meaning |
|---|---|
| **Not production-ready** | There are 2 confirmed **Critical** data-integrity bugs (duplicate stock moves and duplicate job orders from a double-click) and 2 **suspected Critical** security exposures (`/merchants` readable without login; possible FCM service-account key at `platform/push`). There are also several High issues in financial reporting, subscription, auth and branches. |

The core workshop flow works and its maths is right: customer → vehicle → job order → parts → delivery → invoice → payments → void. Validation is generally good. The blockers are:

1. **Missing double-submit guards** on several dialogs. These corrupt stock and create duplicate jobs, then leave a black screen.
2. **Security model:** the browser writes the subscription fields, `/merchants` is queried before sign-in, staff choose customer passwords, and the push service-account config may be readable.
3. **Reports disagree with Invoices and Dashboard** about collected and outstanding money (partial payments are ignored in Reports).

---

## 2. Test environments and data

### Session 1: "QA Test Garage" (created by QA, service code QAXXX-F2MD, 3-day trial)
Created: branch "QA Main Branch", supplier "QA-TEST Delta Parts Supplier", product ENG-0001 (20 L oil) and product BRA-0001 (23 sets; the stock was posted twice because of bug C-1).
Customers were **not** created, by the owner's decision, because each customer creates a global Firebase Auth account.

### Session 2: "Revline Center" (owner's QA admin garage, code REVLI-NL8T, Enterprise)
| Pre-existing (not touched apart from side effects listed below) | Created by this QA session (tag QA-S2) |
|---|---|
| Customer Fahd Ehab (Bronze, 16,400 pts) | JO-0004: Corolla brake service, labour 600 + 1 brake pad set, delivered |
| Vehicles MG7 Trophy, Toyota Corolla ABC179 | **JO-0005: duplicate created by bug C-2, still "Received"** |
| JO-0001 to JO-0003 (delivered) | INV-0005 for EGP 3,534 (3,100 + 14% VAT). Paid 100 cash (accidental, see M-9), 1,000 InstaPay with reference QA-S2-PAY-2, and 2,434 cash. Then **voided** with reason "Service cancelled" |
| INV-0001 to INV-0004 | Side effects: brake pad stock 118 → **117**; Corolla mileage → **15,020**; customer visits 3 → **4**; push and inbox messages for the JO-0004 stage changes (approved: the owner's own device) |
| 2 products, 5 appointments, 4 rewards, 1 pending claim, technician Youssef Tamer | |

---

## 3. Module results

| Module | Result | Notes |
|---|---|---|
| Registration / onboarding | **PASS** (with issues) | Validation and double-click guard OK. See H-6, M-1 and M-2 |
| Login / logout / route guard | **FAIL** (partial) | Profile-menu Sign out works; **sidebar Log out does not sign out** (H-3). Protected routes redirect after sign-out |
| Branches | **FAIL** | Branch list renders a grey error box (H-1); QR and link use a domain that doesn't resolve (H-2). Create and save work |
| Suppliers | **PASS** (minor) | Validation and case-insensitive duplicate check OK. L-5 and L-6 |
| Inventory | **FAIL** | Double-posted stock adjustment (C-1). Otherwise deductions and returns are correct |
| Customers | **PASS with security concern** | Works; the design issue is H-5. Creation was skipped in session 1 |
| Vehicles | **PASS** | Mileage is updated from the delivery odometer; M-7 (odometer can go backwards) |
| Job orders | **FAIL** | Duplicate job from a double-click (C-2). M-5, M-6 and M-10 |
| Live Status board | **PASS** (read-only) | Correct columns and counts. Drag-to-move was not exercised because it sends real pushes |
| Invoices | **PASS** | VAT and totals correct; "Invoice now" double-click doesn't duplicate (it opens the editor). Void reverts the totals |
| Payments | **PASS** (minor) | Overpay and zero payments blocked; partial and full payments plus history OK. The minus sign is dropped (M-9). Void doesn't reverse payments or stock (only a refund warning); a design decision to confirm |
| Loyalty | **NOT IMPLEMENTED** (auto-earn) / **FAIL** (tiers) | No points are earned from paid invoices (H-4); tier doesn't follow points (M-8). Ledger, rewards and claims display correctly |
| Reports | **FAIL** | Partial payments are excluded from Collected and Unpaid (H-7). Billed total is correct |
| Dashboard | **PASS** (with issues) | Revenue figures match the invoices. "2 ready for pickup" is stale (M-6); placeholder trends on new accounts (M-3) |
| Appointments | **PASS** (read-only) | List and counters consistent with the 5 existing bookings. None created |
| Notifications / Campaigns | **PASS** (read-only) | Segments, templates and preview render. **Nothing was sent** |
| Service code page | **PASS** (minor) | "Last connection 1m ago" changes with unrelated customer updates (L-14) |
| Subscription | **FAIL** (business logic) | Plan shows **active while the payment is "Verifying"** (H-6) |
| Settings | **PASS** (read-only) | Profile, colours and service code render. Not edited |
| User / role management | **NOT IMPLEMENTED** | `/app/users` redirects to the dashboard (`app_router.dart:144`) |
| Responsive (375 / 768 px) | **FAIL** (minor) | At 375 px the top bar and invoice actions are clipped (M-11). 768 px is fine |
| Unknown routes | **PASS** (minor) | Show a 404 with no link back (L-15) |
| Data persistence / refresh | **PASS** | All records survive a reload |
| Export CSV / file downloads | **BLOCKED** | Not run: downloads need explicit approval |

---

## 4. Issues

### Critical

**C-1: Stock adjustment is posted twice on double-click, then the screen goes black.** (Inventory)
- **Steps:** Inventory → product → Adjust stock → +3 → double-click **Save**.
- **Expected:** one movement of +3; the dialog closes.
- **Actual:** two movements (+6 total; BRA-0001 ended at 23 instead of 20). The second `Navigator.pop()` pops the page route, leaving a black screen.
- **Evidence:** session 1 inventory screenshots (`qa-evidence/2x-*`).
- **Root cause:** `inventory_page.dart` `_submit` (~line 2470) has no in-flight guard; it calls `pop()` at line 2509. The same pattern is at lines 2769, 3014 and 3372.
- **Fix:** add a `_saving` flag (see the `_isLoading` pattern in `customers_page.dart:2920`), disable the button while saving, and pop only if `mounted && ModalRoute.of(context)?.isCurrent == true`. For stock, also use an RTDB transaction or an idempotency key per movement.

**C-2: Double-clicking "Open job order" creates two job orders and blanks the screen.** (Job orders)
- **Steps:** New job order → fill the form → double-click **Open job order**.
- **Expected:** one job order.
- **Actual:** JO-0004 and JO-0005 were both created for the same vehicle; the screen goes black.
- **Evidence:** `qa-evidence/s2-*` job order screenshots.
- **Fix:** same guard as C-1. Also warn when the vehicle already has an open job (M-10).

**C-3 (suspected, not probed per instruction): `/merchants` appears readable without authentication.** (Security / RTDB rules)
- **Evidence:** during registration, `_isCodeTaken` (`register_page.dart`) runs `orderByChild('serviceCode')` on `/merchants` **before sign-in**, and the RTDB logged an "unspecified index" warning, meaning the query was served.
- **Impact:** possible disclosure of every garage's owner name, phone, email, address and subscription.
- **Fix:** move the code-uniqueness check to a Cloud Function or a `serviceCodes/{code}` index node with narrow rules. Deny read on `/merchants` except `merchants/$uid` for `auth.uid == $uid`.

**C-4 (suspected, not verified): FCM service account may be readable by any merchant.**
- `provider1.dart:3014` reads `platform/push` and `stage_push.dart` uses `DirectFcmTransport(cfg.serviceAccount)`, so the browser sends FCM with a service-account credential.
- If `platform/push` holds a private key, any signed-in garage can take it, and that key gives project-level Google access.
- **Fix:** check in the Firebase console now. If a key is there, **rotate it** and move sending to a Cloud Function or HTTPS gateway.

### High

- **H-1: Branches list crashes.** Every visit to Branches shows a grey error box. The console shows `TypeError: … is not a subtype of …`. Fix the model parsing (likely a Map/List cast from RTDB) and add an error boundary.
- **H-2: Branch QR code and link point to `admin.revline.com`, which doesn't resolve** (`constants.dart:9`). Customers scanning it get an error. Use the real hosting domain from config.
- **H-3: Sidebar "Log out" doesn't sign out.** `sidebar.dart:188` only calls `context.go('/login')`, so the Firebase session stays alive and reopening `/app` logs the user back in. Call the same `signOut` as `topbar.dart:643`.
- **H-4: Loyalty points are never earned automatically** (NOT IMPLEMENTED). INV-0005 was paid in full (3,534) and no points were added. `pointsFor()` (`model1.dart:2107`) is only used for the example text. Award points on the paid transition, idempotently, and reverse them on void.
- **H-5: Staff set customers' passwords, and the add-customer flow can be used to guess passwords.**
  - `customers_page.dart:2880-2939` creates `{phone}@revline.app` with a password typed by staff.
  - If the phone is already registered (by any garage), it calls `signInWithEmailAndPassword` with the typed password. Any garage can test passwords against any customer phone number.
  - **Fix:** create or link customers server-side and let customers set their own password (OTP or invite link). Never sign in with a password staff typed.
- **H-6: Subscription is active while payment is unverified, and subscription fields are written by the browser.**
  - The Subscription page shows "Payment under review … Your Enterprise is already active" for SUB-0001 (InstaPay reference 123456789, still Verifying).
  - Registration writes `subscription: {active: true, plan: 'trial', trialEndsAt}` from the client, so a user could edit their own plan or trial end unless the rules lock it down (not tested).
  - **Fix:** only an admin function writes `subscription/*`; activate after verification or on a short grace period.
- **H-7: Reports ignore partial payments.** For 30 days, Reports shows Collected **6,212** and Unpaid **4,959**. The real payments in the period add up to 8,692 (1,800 + 2,480 + 4,412), and the Invoices page correctly shows 2,479 outstanding on INV-0003 (2,480 of 4,959 paid). The Dashboard counts partial payments, so the two screens disagree. Compute collected from payment records, not from invoice status.

### Medium

- **M-1:** Developer's real name "Fahd Ehab" is pre-filled as the owner on registration (`register_page.dart:57`) and used as a fallback (`model1.dart:50`).
- **M-2:** Trial and subscription logic lives in the client (see H-6). Trial days are shown as both "3d" and "2d" (L-1).
- **M-3:** New accounts show "vs last month" percentages and trend lines when there is no data.
- **M-4:** A product can be saved with price 0 and cost 0 with no warning.
- **M-5:** A job can go from Received straight to Ready with 0 of 3 checklist tasks done.
- **M-6:** Vehicle status stays "Ready" after delivery. The dashboard says "2 ready for pickup" while 0 are ready.
- **M-7:** Odometer out can be lower than odometer in (14,000 vs 15,000 accepted).
- **M-8:** Tier doesn't follow points. The customer has 16,400 points (23,700 earned) and is still Bronze; the app says "1 member is on a different tier than their spend suggests".
- **M-9:** The minus sign is silently dropped in amount fields. Typing "-100" recorded a real **+100** payment.
- **M-10:** Two open jobs are allowed for the same vehicle with no warning.
- **M-11:** At 375 px the top bar and the Invoices "New invoice" button are clipped (`qa-evidence/s2-74-375-*`).
- **M-12:** Dialogs stay open across page changes, and Escape doesn't close them.

### Low

- **L-1:** Trial shown as "3d" in one place and "2d" in another; Enterprise shows "28 days left" and "30d remaining" at the same time.
- **L-2:** Default monthly goal is 800K EGP.
- **L-3:** In the branch wizard, the validation error is hidden below the scroll.
- **L-4:** "2 steps left" doesn't say which steps.
- **L-5:** The supplier duplicate check misses names with an extra space.
- **L-6:** A negative supplier opening balance can't be entered.
- **L-7:** Product error text overlaps the unit buttons.
- **L-8:** Grammar: "1 items", "1 products", "1 alerts", "1 vehicles".
- **L-9:** Stock preview shows "→ 0" before the error appears.
- **L-10:** Arabic plate shown reversed on invoices.
- **L-11:** Part quantity box too narrow ("200" shows as ":00").
- **L-12:** Error toasts use a green ✓ success icon.
- **L-13:** No confirmation when removing a part from a job.
- **L-14:** Customer shows "Joined just now" and the code page shows "Last connection 1m ago" after unrelated updates (wrong timestamp used).
- **L-15:** The 404 page has no navigation back.
- **L-16:** Unlabelled fields for screen readers (Owner name, Settings fields).
- **L-17:** Repeated uncaught Flutter exceptions in the console (`minified:nX<void>`) after the dialog and route-pop bugs.

---

## 5. What passed (highlights)
- Form validation on registration, branch, supplier, product, job order and payment forms.
- Duplicate guards work on registration, branch save, supplier save, adding a part, the final payment and "Invoice now".
- Stock is deducted when a part is added and returned when it's removed, with no second deduction on delivery. Parts above available stock are blocked.
- Invoice maths and VAT are correct; partial and full payments and history work; overpay and zero amounts are blocked.
- Voiding asks for confirmation with a refund warning, and the Invoices totals revert correctly.
- The status timeline works; the delivery wizard warns about unfinished tasks.
- Data persists after a refresh; route guards work after a real sign-out.

## 6. Not tested / blocked
- Real payments, Paymob/Fawry, campaign and WhatsApp sending, and Live-board drag (sends push): excluded by the rules.
- CSV export (file download not approved).
- Probing the `/merchants` rules and the `platform/push` contents: deferred to the owner.
- Branch isolation with data in 2 branches. Multi-user roles are not implemented.
- Customer creation in session 1 (owner's decision).

## 7. Production-readiness assessment
**Not ready for production use with real garages.** Recommended order:
1. **Now:** check `platform/push` and rotate the key if one is exposed (C-4). Audit RTDB rules for `/merchants` and `subscription/*` (C-3, H-6).
2. **Before onboarding customers:** add double-submit guards to all saving dialogs, plus transactional stock (C-1, C-2). Fix the sidebar logout (H-3) and the customer-password design (H-5).
3. **Before relying on numbers:** fix the Reports collected figure (H-7), loyalty earning and tiers (H-4, M-8), and amount-sign handling (M-9).
4. Then fix the Branches crash and domain (H-1, H-2), the Medium items and the Low polish.

## 8. QA data awaiting cleanup decision
- Session 1: the whole "QA Test Garage" account (Auth user, `merchants/{uid}`, branch, supplier, 2 products).
- Session 2: JO-0005 (duplicate), JO-0004, INV-0005 (void) and its 3 payments, brake pad stock (117; was 118), Corolla mileage (15,020), visits count (4), and the inbox messages from the JO-0004 stages.

Nothing has been deleted; cleanup happens only with the owner's approval.
