# REVLINE Payments Worker (XPay)

Cloudflare Worker that is the **only** holder of the XPay secret key. It prices
plans from XPay (by lookup key), validates the `REVLINE500` coupon, creates
XPay Checkout Sessions (`uiMode: "custom"` → XPay Payment Element inside the
REVLINE checkout), verifies payments with XPay's API / signed webhooks, and
activates subscriptions in Firebase RTDB exactly once.

```
Console (Flutter web)            Worker                               XPay / Firebase
 checkout page ──Bearer ID token──▶ POST /v1/billing/checkout ──secret key──▶ POST /checkout/sessions
 XPay Payment Element ◀──clientSecret──┘                                      (card data stays in XPay)
 result page ──────────────────────▶ GET /v1/billing/checkout/:id ──▶ GET /checkout/sessions/:id
                                      └─ paid? → one atomic RTDB update (payment + subscription + coupon)
 XPay ──XPay-Signature (HMAC)──────▶ POST /v1/webhooks/xpay ──▶ same verification + fulfilment (idempotent)
```

Nothing from the browser is trusted: the merchant id comes from the verified
Firebase ID token, prices from XPay, discounts from the coupon config, and the
payment status from XPay's API.

## Data (Realtime Database)

Existing paths, written only after a verified payment (same shapes the app uses):
`merchants/{mid}/payments/xpay_{sessionId}`, `merchants/{mid}/subscription`,
`merchants/{mid}/subscriptionEvents/xpay_{sessionId}`, `merchants/{mid}/counters/billing`.

New, server-only paths: `platform/xpaySessions`, `platform/xpayOpenSessions`,
`platform/xpayEvents`, `platform/coupons`, `platform/couponUsage`,
`platform/couponRedemptions`.

Read by the console: `platform/billing/paymentsApiUrl` (the Worker URL).

## Coupon configuration

`REVLINE500` (500 EGP off, once per merchant, all plans) is built in. Override any
field without redeploying by writing `platform/coupons/REVLINE500`:

```json
{
  "active": true,
  "amountOffEgp": 500,
  "startsAt": 0,
  "endsAt": 1798761600000,
  "maxRedemptions": 1000,
  "perMerchantLimit": 1,
  "plans": ["standard", "premium", "enterprise"],
  "firstPaymentOnly": false,
  "minPayableEgp": 10
}
```

`startsAt`/`endsAt` are ms timestamps (0 = no limit), `maxRedemptions` 0 = unlimited.
New coupons can be added the same way (`platform/coupons/<CODE>` with all fields).
A coupon is reserved when the checkout is created, released if that checkout
expires/is cancelled/fails, and marked redeemed in the same atomic update that
activates the subscription.

## Setup (one time)

1. **Firebase service account** — Firebase console → Project settings → Service
   accounts → *Generate new private key*. Keep the JSON file private.
2. **Install and log in**
   ```powershell
   cd backend/xpay_worker
   npm install
   npx wrangler login
   ```
3. **Secrets** (each command prompts for the value):
   ```powershell
   npx wrangler secret put XPAY_SECRET_KEY
   npx wrangler secret put FIREBASE_SERVICE_ACCOUNT
   ```
   For `FIREBASE_SERVICE_ACCOUNT` paste the whole JSON from step 1.
4. **Deploy** — `npx wrangler deploy`. Note the URL, e.g.
   `https://revline-payments.<your-subdomain>.workers.dev`.
   Check `GET <url>/v1/health` → `{"ok":true,"xpay":true,...}`.
5. **XPay webhook** — XPay dashboard → Developers → Webhooks → add endpoint
   `<url>/v1/webhooks/xpay` with events `checkout.session.completed`,
   `checkout.session.async_payment_succeeded`, `checkout.session.async_payment_failed`,
   `checkout.session.expired`. Copy its signing secret (`whsec_…`), then:
   ```powershell
   npx wrangler secret put XPAY_WEBHOOK_SECRET
   ```
6. **Point the console at the Worker** — set RTDB `platform/billing/paymentsApiUrl`
   to the Worker URL (or build with `--dart-define=REVLINE_PAYMENTS_API=<url>`).
7. **RTDB rules** — make the new `platform/*` paths server-only (the Worker uses a
   service account and is not affected by rules):
   ```json
   "xpaySessions": { ".read": false, ".write": false },
   "xpayOpenSessions": { ".read": false, ".write": false },
   "xpayEvents": { ".read": false, ".write": false },
   "coupons": { ".read": false, ".write": false },
   "couponUsage": { ".read": false, ".write": false },
   "couponRedemptions": { ".read": false, ".write": false }
   ```
   (inside `"platform"`). RTDB rules cascade: if `platform` itself grants
   `.read`/`.write` to clients, these child rules cannot take it back — restrict at
   the `platform` level in that case.

`APP_URL`, `ALLOWED_ORIGINS`, `PLAN_LOOKUP_KEYS` and the publishable key are plain
vars in `wrangler.toml`.

## Going live (when XPay activates the account)

1. In live mode, make sure the three products have prices with the same lookup
   keys: `standard_monthly`, `premium_monthly`, `enterprise_monthly`.
2. `npx wrangler secret put XPAY_SECRET_KEY` → the `sk_live_…` key.
3. Set `XPAY_PUBLISHABLE_KEY` in `wrangler.toml` to the `pk_live_…` key.
4. Create the live webhook endpoint (same URL and events) and put its `whsec_…`
   into `XPAY_WEBHOOK_SECRET`.
5. `npx wrangler deploy`.

Test vs live is decided purely by the key XPay issued; REVLINE has no separate
test-mode switch. The checkout shows an "XPay test mode" badge while XPay reports
`livemode: false`.

## Local development and tests

```powershell
npm test            # node --test (pricing, coupon rules, idempotency, signatures, tenant isolation)
npx wrangler dev    # uses .dev.vars (git-ignored); copy .dev.vars.example
```
