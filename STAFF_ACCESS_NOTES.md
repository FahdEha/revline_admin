# Staff access: security boundary and required future work

This note covers the Staff and Expenses modules: how staff sign-in and permissions work today, what they protect, what they **do not** protect, and the Firebase Rules work needed before staff access can be called database-secure.

## How it works today

- **One Firebase session.** The owner's Firebase Auth session stays signed in all the time. RTDB data lives under `merchants/{ownerUid}`, and the existing rules (not stored in this repository) let only the owner's uid read and write it. A staff member signed in with their own Firebase identity could not read their center's data, and changing rules was out of scope.
- **Switch user.** Staff mode is a layer inside the owner's session. The "Switch user" overlay checks the staff email and password with **Firebase Authentication**, using a secondary app instance (`Firebase.initializeApp(name: …)`), so the owner session is never signed out or replaced. The returned uid must equal the `account.uid` stored on an active staff profile of this center. No password is compared against the database.
- **Owner mode.** Owner sign-in checks the owner password the same way, against the signed-in owner's email, and requires the returned uid to equal the center uid.
- **Session memory.** The active staff id is kept in `SharedPreferences` (`revline_staff_session_{mid}`), so a page reload stays in staff mode instead of silently restoring owner rights. While it loads, the app stays locked.
- **Live permissions.** Permissions are read live from `merchants/{mid}/staff/{sid}/permissions`. Revoking a permission, disabling the sign-in or marking the staff member inactive applies at once; a disabled or inactive staff session locks the console until someone signs in.
- **Passwords.** Passwords are never written to RTDB, local storage or logs. The generated password is shown once in the Create Sign In dialog.

## What is enforced (application layer)

- **Routes.** `AppShell` shows "Access restricted" for any `/app/*` route the scope does not allow. Subscription and Service code are owner-only.
- **Navigation.** The sidebar, command palette and branch selector hide what the staff member cannot open.
- **Data actions.**
  - `AccessGuard.require(...)` runs inside the action classes: `InvoiceActions`, `JobOrderActions`, `AppointmentActions`, `InventoryActions`, `SupplierActions`, `BranchActions`, `LoyaltyActions`, `SettingsActions`, `NotificationActions`, `ExpenseActions` and `StaffActions`.
  - `SubscriptionActions`, password change, workspace deletion and data export are owner-only.
  - Customer creation and vehicle edit/delete check permissions in their pages.
- **No self-escalation.** Staff cannot change their own permissions, status, compensation or sign-in. They can grant or remove only permissions they hold themselves, and only with `staff.permissions`.
- **Branches.** A staff member limited to some branches cannot select others; the active branch switches to an allowed one.
- **Sensitive money.** KPI and summary amounts need `finance.sensitive`; compensation needs `staff.compensation`.

## What is NOT enforced (limitation)

All of the above runs **in the browser, inside the owner's Firebase session**. Firebase Rules cannot tell a staff member apart from the owner, so:

- Someone with physical access to a browser in staff mode, plus developer tools, could call the RTDB SDK directly with owner rights.
- Clearing site storage ends staff mode. The owner session then shows the console as the owner. The UI is not a security boundary against a determined user at that browser.

Staff access is therefore an **operational control** for a shared workshop computer, not database-level security. It must not be described as complete security.

## Required future work (not done in this task — rules were not modified)

1. **Separate staff identities.** Let staff sign in with their own Firebase uid as the primary session, instead of switch-user inside the owner session.
2. **uid → center mapping** that rules can read, for example `staffIndex/{staffUid}: { mid, sid }`, written only by the owner.
3. **Rules for staff reads and writes.** Allow `merchants/{mid}/...` reads and writes for a staff uid only where `merchants/{mid}/staff/{sid}/permissions/<perm>` is true and `account/status` is `active`. Do this per node (invoices, expenses, staff, …), and include branch restrictions for `branchData/{bid}`.
4. **Owner-only nodes.** `subscription`, `payments`, `staff/*/permissions` and `staff/*/account` should be writable only by the owner uid, or by staff holding `staff.permissions` / `staff.accounts` with no-escalation checks. That validation is hard to express in rules and is better placed in a trusted backend.
5. **Indexes.**
   - `.indexOn: ["date"]` on `expenses`.
   - `.indexOn: ["staffId", "date"]` on `staffTransactions`.
   - Both are needed once data grows past what a client can load in full.
6. **Account lifecycle.** Deleting a staff Firebase Auth user or resetting its password needs the Admin SDK (a backend) or Firebase Console. The app can only disable the sign-in inside Revline.

## Manager role

The system has no separate Manager identity: there is no manager account type, rule or data node. The Manager option in the sign-in overlay is visible but disabled, with an explanation. Give a manager a staff sign-in with the permissions they need (for example all Expenses and Staff permissions plus `staff.permissions`).

## Data written by these modules

| Path | Contents |
|---|---|
| `{dataRoot}/expenses/{id}` | Expense records. Staff-linked ones have id `stx_{txId}`, `source: staff`. |
| `{dataRoot}/expenseLog/{push}` | Expense audit log. |
| `merchants/{mid}/staff/{sid}` | Profile, salary and status history, branches, `permissions`, `account` (uid, email, status — no password). |
| `merchants/{mid}/staffTransactions/{txId}` | Salary, bonus, reward, advance, deduction and adjustment records. |
| `merchants/{mid}/staffLog/{push}` | Staff activity and audit log. |

- **No double counting.** Each compensation record creates at most one expense, in the staff member's payroll branch: deterministic id plus a create-if-absent transaction.
- **Edits and reversals.** These update the record and its expense in one atomic multi-path update. Reversal marks both `void`; nothing is deleted.
- **Deductions** create no expense.
- **Unpaid salary** is a computed payable, never an expense record.
- **Avatar uploads** use the existing Cloudinary logo preset (`CloudinaryService.uploadLogo`).
