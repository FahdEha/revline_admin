# Revline · Enterprise haftalık analiz e-postası

Enterprise merkezlerin kayıtlı e-postasına **her Pazartesi 08:00 (Kahire)** son 7 günün raporu gider.
Gönderen hesap: **revline.console@gmail.com** (Google Apps Script bu hesapla çalışır; sunucu / Cloud Function gerekmez).

## Kurulum (bir kez)
1. `revline.console@gmail.com` ile giriş yap → https://script.google.com → **Yeni proje**.
2. `Code.gs` içeriğini yapıştır. Sol menü **Proje Ayarları** → "Manifest dosyasını göster" → `appsscript.json` içeriğini yapıştır.
3. **Proje Ayarları → Script Properties** → ekle:
   - `FIREBASE_DB_URL` = `https://<PROJE-ID>-default-rtdb.firebaseio.com`
   - (deneme için) `TEST_MERCHANT_ID` = bir merkezin `merchants/` altındaki uid'si
4. Firebase Console → Project settings → **Users and permissions** → `revline.console@gmail.com`
   adresini **Firebase Realtime Database Viewer** + yazma için **Editor** (veya Realtime Database Admin) rolüyle ekle.
   (Okuma + `settings/weeklyReport/lastSentAt` yazımı için gerekir.)
5. Editörde `sendTestReport` çalıştır → izinleri onayla → e-posta gelmeli.
6. `installTrigger` çalıştır → haftalık tetikleyici kurulur.

## Kurallar
- Sadece `subscription.plan == "enterprise"` ve aboneliği geçerli olan merkezlere gider.
- Merkez Settings → Notifications → **Weekly analytics email** anahtarını kapatırsa (`settings/notifications/ev_weekly == false`) gönderilmez.
- Alıcı: `merchants/{mid}/email`.
- Gmail kotası: ücretsiz Gmail hesabı günde ~100 alıcı; daha fazla Enterprise merkez olursa Google Workspace hesabı gerekir.

## Expenses & payroll section

The weekly email now includes an expenses and payroll block, **only when the center has expense or staff data** (otherwise the email is unchanged). The same gating still applies: Enterprise, active subscription and `ev_weekly` not turned off.

- **Expenses incurred / paid / outstanding:** from `{root}/expenses` for the main root and every `branchData/{id}` root. Only records dated in the week count, and records with `void: true` are skipped. Paid and outstanding are kept separate (outstanding = amount − paid).
- **Salary payments, bonuses & rewards, advances, deductions:** from `merchants/{mid}/staffTransactions`, dated in the week, voided records skipped. These are already mirrored as expense records by the Admin Staff module, so they are not added to the expense totals a second time.
- **Active staff:** the count of `merchants/{mid}/staff` with status `active`.
- **Breakdowns:** expenses by category, and expenses by branch when there is more than one branch.
- **Not included:** outstanding payroll (unpaid salary computed from salary schedules). It needs the full salary-history and status-history calculation that the Admin app does (`staffPayroll()` in `lib/data/models/finance_models.dart`). Use the Admin Reports → Expenses & payroll tab for that figure.

The script was not redeployed and no emails were sent while making this change. To publish it, paste the updated `Code.gs` into the Apps Script project and run `sendTestReport()` manually.
