/**
 * Revline · Enterprise weekly analytics email
 *
 * Çalıştığı hesap: revline.console@gmail.com  (e-postalar bu adresten gider)
 * Çalışma şekli : Haftalık zaman tetikleyicisi (her Pazartesi 08:00) →
 *                 Realtime Database'den Enterprise merkezleri okur →
 *                 her merkezin kayıtlı e-postasına son 7 günün raporunu yollar.
 *
 * Kurulum için README.md dosyasına bak.
 */

// ─────────────────────────── Ayarlar ───────────────────────────
var CONFIG = {
  // Script Properties → FIREBASE_DB_URL  (örn. https://PROJE-default-rtdb.firebaseio.com)
  SENDER_NAME: 'Revline Reports',
  BRAND: '#D9163B',
  TIMEZONE: 'Africa/Cairo',
  SEND_HOUR: 8, // Pazartesi saat 8
};

// ─────────────────────────── Tetikleyici ───────────────────────────
/** Bir kez çalıştır: her Pazartesi 08:00 için tetikleyici kurar. */
function installTrigger() {
  ScriptApp.getProjectTriggers().forEach(function (t) {
    if (t.getHandlerFunction() === 'sendWeeklyReports') ScriptApp.deleteTrigger(t);
  });
  ScriptApp.newTrigger('sendWeeklyReports')
    .timeBased()
    .onWeekDay(ScriptApp.WeekDay.MONDAY)
    .atHour(CONFIG.SEND_HOUR)
    .inTimezone(CONFIG.TIMEZONE)
    .create();
}

/** Tüm uygun (Enterprise + açık + aktif) merkezlere rapor yollar. */
function sendWeeklyReports() {
  var keys = dbGet_('merchants', { shallow: 'true' }) || {};
  var sent = 0, skipped = 0, failed = 0;
  Object.keys(keys).forEach(function (mid) {
    try {
      var r = sendReportForMerchant_(mid, false);
      if (r) sent++; else skipped++;
    } catch (e) {
      failed++;
      console.error('Report failed for ' + mid + ': ' + e);
    }
  });
  console.log('Weekly reports → sent: ' + sent + ', skipped: ' + skipped + ', failed: ' + failed);
}

/** Deneme: tek merkeze hemen yolla (Enterprise/ayar kontrollerini atlar). */
function sendTestReport() {
  var mid = PropertiesService.getScriptProperties().getProperty('TEST_MERCHANT_ID');
  if (!mid) throw new Error('Script Properties içine TEST_MERCHANT_ID ekle.');
  sendReportForMerchant_(mid, true);
}

// ─────────────────────────── Rapor ───────────────────────────
function sendReportForMerchant_(mid, force) {
  // Büyük alt ağaçları çekmemek için sadece gereken küçük alanlar okunur.
  var sub = dbGet_('merchants/' + mid + '/subscription') || {};
  var m = {
    name: dbGet_('merchants/' + mid + '/name'),
    email: dbGet_('merchants/' + mid + '/email'),
    settings: { notifications: dbGet_('merchants/' + mid + '/settings/notifications') || {} },
  };

  var plan = String(sub.plan || '').toLowerCase();
  var now = Date.now();
  var renews = normMs_(sub.renewsAt);

  if (!force) {
    if (plan !== 'enterprise') return false;                 // sadece Enterprise
    if (sub.active === false) return false;                  // pasif abonelik
    if (renews > 0 && now > renews) return false;            // süresi dolmuş
    var notif = (m.settings && m.settings.notifications) || {};
    if (notif.ev_weekly === false) return false;             // merkez kapatmış
  }
  var to = String(m.email || '').trim();
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(to)) return false;

  var DAY = 86400000;
  var end = now, start = now - 7 * DAY, prevStart = now - 14 * DAY;
  var data = loadMerchantData_(mid);

  var cur = summarize_(data, start, end);
  var prev = summarize_(data, prevStart, start);

  var name = m.name || 'your center';
  var html = buildHtml_(name, cur, prev, start, end);
  var text = buildText_(name, cur, prev, start, end);
  var subject = 'Revline weekly report · ' + name + ' · ' + fmtDate_(start) + ' – ' + fmtDate_(end);

  GmailApp.sendEmail(to, subject, text, { htmlBody: html, name: CONFIG.SENDER_NAME });
  dbPatch_('merchants/' + mid + '/settings/weeklyReport', { lastSentAt: now, lastSentTo: to });
  return true;
}

/** Merkezin ve (varsa) şubelerinin fatura / iş emri / randevu / müşteri kayıtlarını toplar. */
function loadMerchantData_(mid) {
  var roots = ['merchants/' + mid];
  var branchData = dbGet_('merchants/' + mid + '/branchData', { shallow: 'true' }) || {};
  Object.keys(branchData).forEach(function (b) { roots.push('merchants/' + mid + '/branchData/' + b); });

  var out = { invoices: [], jobs: [], bookings: [], customers: [], expenses: [], staff: [], staffTx: [] };
  roots.forEach(function (root, idx) {
    out.invoices = out.invoices.concat(values_(dbGet_(root + '/invoices')));
    out.jobs = out.jobs.concat(values_(dbGet_(root + '/jobOrders')));
    out.bookings = out.bookings.concat(values_(dbGet_(root + '/bookings')));
    // Giderler şube köküne göre etiketlenir (şube kırılımı için). Personel ödemeleri Staff
    // modülünde zaten gider kaydı olarak yazıldığından ayrıca eklenmez (çift sayım yok).
    var branch = idx === 0 ? 'Main branch' : root.split('/').pop();
    values_(dbGet_(root + '/expenses')).forEach(function (e) { e.__branch = branch; out.expenses.push(e); });
  });
  out.customers = values_(dbGet_('merchants/' + mid + '/customers'));
  out.staff = values_(dbGet_('merchants/' + mid + '/staff'));
  out.staffTx = values_(dbGet_('merchants/' + mid + '/staffTransactions'));
  // Şube adları (kırılım satırlarında kimlik yerine ad göstermek için).
  var branches = dbGet_('merchants/' + mid + '/branches') || {};
  out.expenses.forEach(function (e) {
    var b = branches[e.__branch];
    if (b && b.name) e.__branch = String(b.name);
  });
  return out;
}

function summarize_(d, from, to) {
  var inRange = function (ms) { return ms >= from && ms < to; };
  var s = {
    billed: 0, collected: 0, invoices: 0, unpaid: 0,
    jobsOpened: 0, jobsDelivered: 0, bookings: 0, cancelled: 0,
    newCustomers: 0, services: {}, techs: {}, deliveryHours: [],
  };

  d.invoices.forEach(function (i) {
    var at = normMs_(i.issuedAt || i.createdAt);
    var status = String(i.status || '').toLowerCase();
    if (status === 'void' || status === 'draft') return;
    if (inRange(at)) {
      s.invoices++;
      s.billed += num_(i.total);
      if (status !== 'paid') s.unpaid += Math.max(0, num_(i.total) - paid_(i));
    }
    // Tahsilat: dönem içindeki ödemeler
    var pay = i.payments;
    if (pay && typeof pay === 'object') {
      Object.keys(pay).forEach(function (k) {
        var p = pay[k] || {};
        if (inRange(normMs_(p.at))) s.collected += num_(p.amount);
      });
    }
  });

  d.jobs.forEach(function (j) {
    var created = normMs_(j.createdAt), closed = normMs_(j.closedAt);
    if (inRange(created)) s.jobsOpened++;
    var stage = String(j.stage || '').toLowerCase();
    if (stage === 'delivered' && inRange(closed || normMs_(j.stageChangedAt))) {
      s.jobsDelivered++;
      var svc = String(j.service || 'Other');
      s.services[svc] = (s.services[svc] || 0) + 1;
      var t = String(j.technician || '').trim();
      if (t) s.techs[t] = (s.techs[t] || 0) + 1;
      if (created > 0 && closed > created) s.deliveryHours.push((closed - created) / 3600000);
    }
  });

  d.bookings.forEach(function (b) {
    if (!inRange(normMs_(b.start))) return;
    s.bookings++;
    if (String(b.status || '').toLowerCase() === 'cancelled') s.cancelled++;
  });

  d.customers.forEach(function (c) {
    if (inRange(normMs_(c.joinedAt || c.createdAt))) s.newCustomers++;
  });

  // ── Giderler & bordro (Admin "Expenses" / "Staff" modülleriyle aynı kurallar) ──
  // Tahakkuk = dönem tarihli, iptal edilmemiş giderlerin tutarı; ödenen ve kalan ayrı tutulur.
  s.expTotal = 0; s.expPaid = 0; s.expOutstanding = 0; s.expCount = 0;
  s.expByCategory = {}; s.expByBranch = {};
  (d.expenses || []).forEach(function (e) {
    if (e['void'] === true) return;
    if (!inRange(normMs_(e.date))) return;
    var a = Math.round(num_(e.amount) * 100);
    var p = Math.min(a, Math.max(0, Math.round(num_(e.paidAmount) * 100)));
    s.expTotal += a; s.expPaid += p; s.expOutstanding += a - p; s.expCount++;
    var cat = catLabel_(String(e.category || 'other'));
    s.expByCategory[cat] = (s.expByCategory[cat] || 0) + a / 100;
    var br = String(e.__branch || 'Main branch');
    s.expByBranch[br] = (s.expByBranch[br] || 0) + a / 100;
  });
  s.expTotal /= 100; s.expPaid /= 100; s.expOutstanding /= 100;

  s.salaryPaid = 0; s.bonuses = 0; s.advances = 0; s.deductions = 0;
  (d.staffTx || []).forEach(function (t) {
    if (t['void'] === true || !inRange(normMs_(t.date))) return;
    var a = num_(t.amount), type = String(t.type || '');
    if (type === 'salary') s.salaryPaid += a;
    else if (type === 'bonus' || type === 'reward' || type === 'special') s.bonuses += a;
    else if (type === 'advance') s.advances += a;
    else if (type === 'deduction') s.deductions += a;
  });
  s.activeStaff = (d.staff || []).filter(function (m) { return String(m.status || 'active') === 'active'; }).length;

  s.avgDelivery = s.deliveryHours.length
    ? s.deliveryHours.reduce(function (a, b) { return a + b; }, 0) / s.deliveryHours.length : 0;
  return s;
}

// ─────────────────────────── E-posta gövdesi ───────────────────────────
function buildHtml_(name, cur, prev, start, end) {
  var rows = [
    ['Billed', money_(cur.billed), delta_(cur.billed, prev.billed)],
    ['Collected', money_(cur.collected), delta_(cur.collected, prev.collected)],
    ['Invoices issued', String(cur.invoices), delta_(cur.invoices, prev.invoices)],
    ['Outstanding (this week\'s invoices)', money_(cur.unpaid), ''],
    ['Jobs opened', String(cur.jobsOpened), delta_(cur.jobsOpened, prev.jobsOpened)],
    ['Jobs delivered', String(cur.jobsDelivered), delta_(cur.jobsDelivered, prev.jobsDelivered)],
    ['Avg. time to deliver', cur.avgDelivery ? cur.avgDelivery.toFixed(1) + ' h' : '—', ''],
    ['Bookings', String(cur.bookings), delta_(cur.bookings, prev.bookings)],
    ['Cancelled bookings', String(cur.cancelled), ''],
    ['New customers', String(cur.newCustomers), delta_(cur.newCustomers, prev.newCustomers)],
  ];
  // Gider & bordro satırları yalnızca veri varsa eklenir (modülü kullanmayan merkezlerde boş satır olmaz).
  if (cur.expCount || prev.expCount || cur.activeStaff) {
    rows = rows.concat([
      ['Expenses incurred', money_(cur.expTotal), delta_(cur.expTotal, prev.expTotal)],
      ['Expenses paid', money_(cur.expPaid), delta_(cur.expPaid, prev.expPaid)],
      ['Outstanding (this week\'s expenses)', money_(cur.expOutstanding), ''],
      ['Salary payments', money_(cur.salaryPaid), delta_(cur.salaryPaid, prev.salaryPaid)],
      ['Bonuses & rewards', money_(cur.bonuses), ''],
      ['Advances', money_(cur.advances), ''],
      ['Deductions', money_(cur.deductions), ''],
      ['Active staff', String(cur.activeStaff), ''],
    ]);
  }
  var body = rows.map(function (r) {
    return '<tr><td style="padding:10px 14px;border-bottom:1px solid #2a1a20;color:#cfc4c9;font-size:13px">' + esc_(r[0]) +
      '</td><td style="padding:10px 14px;border-bottom:1px solid #2a1a20;color:#fff;font-size:14px;font-weight:600;text-align:right">' + esc_(r[1]) +
      '</td><td style="padding:10px 14px;border-bottom:1px solid #2a1a20;text-align:right;font-size:12px">' + r[2] + '</td></tr>';
  }).join('');

  return '<div style="background:#0b0709;padding:28px 12px;font-family:Inter,Arial,sans-serif">' +
    '<div style="max-width:560px;margin:0 auto;background:#150d11;border:1px solid #2a1a20;border-radius:18px;overflow:hidden">' +
    '<div style="padding:24px 24px 18px;background:linear-gradient(135deg,' + CONFIG.BRAND + ',#8c0922)">' +
    '<div style="color:#ffd9e0;font-size:11px;letter-spacing:1.2px;font-weight:700">REVLINE · WEEKLY ANALYTICS</div>' +
    '<div style="color:#fff;font-size:22px;font-weight:700;margin-top:6px">' + esc_(name) + '</div>' +
    '<div style="color:#ffe3e8;font-size:12px;margin-top:4px">' + fmtDate_(start) + ' – ' + fmtDate_(end) + '</div></div>' +
    '<table style="width:100%;border-collapse:collapse">' + body + '</table>' +
    top_('Top services (delivered jobs)', cur.services) +
    top_('Technician output (delivered jobs)', cur.techs) +
    top_('Expenses by category', moneyMap_(cur.expByCategory)) +
    (Object.keys(cur.expByBranch).length > 1 ? top_('Expenses by branch', moneyMap_(cur.expByBranch)) : '') +
    '<div style="padding:18px 24px;color:#8f8389;font-size:11px;line-height:1.5">Sent automatically every Monday to Enterprise centers. ' +
    'Turn it off in Settings → Notifications → Weekly analytics email.</div></div></div>';
}

function top_(title, map) {
  var isMoney = !!(map && map.__money);
  if (isMoney) map = map.map;
  var arr = Object.keys(map).map(function (k) { return [k, map[k]]; })
    .sort(function (a, b) { return b[1] - a[1]; }).slice(0, 5);
  if (!arr.length) return '';
  var rows = arr.map(function (r) {
    return '<tr><td style="padding:6px 0;color:#cfc4c9;font-size:13px">' + esc_(r[0]) +
      '</td><td style="padding:6px 0;color:#fff;font-size:13px;font-weight:600;text-align:right">' + (isMoney ? money_(r[1]) : r[1]) + '</td></tr>';
  }).join('');
  return '<div style="padding:18px 24px 4px"><div style="color:#ff8aa0;font-size:11px;letter-spacing:1px;font-weight:700;margin-bottom:6px">' +
    esc_(title.toUpperCase()) + '</div><table style="width:100%;border-collapse:collapse">' + rows + '</table></div>';
}

function buildText_(name, cur, prev, start, end) {
  return [
    'Revline weekly report · ' + name,
    fmtDate_(start) + ' – ' + fmtDate_(end),
    '',
    'Billed: ' + money_(cur.billed),
    'Collected: ' + money_(cur.collected),
    'Invoices issued: ' + cur.invoices,
    'Jobs opened: ' + cur.jobsOpened,
    'Jobs delivered: ' + cur.jobsDelivered,
    'Bookings: ' + cur.bookings + ' (cancelled ' + cur.cancelled + ')',
    'New customers: ' + cur.newCustomers,
  ].concat(cur.expCount || prev.expCount || cur.activeStaff ? [
    '',
    'Expenses incurred: ' + money_(cur.expTotal),
    'Expenses paid: ' + money_(cur.expPaid),
    'Outstanding expenses: ' + money_(cur.expOutstanding),
    'Salary payments: ' + money_(cur.salaryPaid),
    'Bonuses & rewards: ' + money_(cur.bonuses),
    'Advances: ' + money_(cur.advances),
    'Deductions: ' + money_(cur.deductions),
    'Active staff: ' + cur.activeStaff,
  ] : []).join('\n');
}

// ─────────────────────────── Yardımcılar ───────────────────────────
function delta_(a, b) {
  if (!b) return a ? '<span style="color:#34d399">new</span>' : '';
  var p = ((a - b) / b) * 100;
  var color = p >= 0 ? '#34d399' : '#f87171';
  return '<span style="color:' + color + '">' + (p >= 0 ? '▲ ' : '▼ ') + Math.abs(p).toFixed(0) + '%</span>';
}
function paid_(inv) {
  var t = 0, p = inv.payments;
  if (p && typeof p === 'object') Object.keys(p).forEach(function (k) { t += num_((p[k] || {}).amount); });
  return t;
}
/** top_() sıralamayı sayısal değere göre yapar; gösterim için değerleri para biçimine çevirir. */
function moneyMap_(map) {
  var out = {};
  Object.keys(map).forEach(function (k) { out[k] = map[k]; });
  return { __money: true, map: out };
}

/** Admin'deki ExpenseCategories kayıt defteriyle aynı anahtarlar (bilinmeyen → anahtarın kendisi). */
function catLabel_(k) {
  var L = {
    salaries: 'Salaries', staff_bonuses: 'Staff Bonuses & Rewards', staff_advances: 'Staff Advances',
    staff_adjustments: 'Staff Deductions / Adjustments', rent: 'Rent', electricity: 'Electricity', water: 'Water',
    internet: 'Internet & Telecommunications', equipment: 'Equipment & Tools', maintenance: 'Maintenance & Repairs',
    cleaning: 'Cleaning & Supplies', office: 'Office Expenses', fuel: 'Fuel & Transportation',
    marketing: 'Marketing & Advertising', software: 'Software & Subscriptions', taxes: 'Taxes & Government Fees',
    bank_fees: 'Bank & Payment Fees', suppliers: 'Supplier Payments', other: 'Other Expenses',
  };
  return L[k] || k;
}

function values_(o) { return o && typeof o === 'object' ? Object.keys(o).map(function (k) { return o[k]; }).filter(Boolean) : []; }
function num_(v) { var n = Number(v); return isFinite(n) ? n : 0; }
function normMs_(v) { var n = num_(v); return n > 0 && n < 1e12 ? n * 1000 : n; }
function money_(n) { return 'EGP ' + Math.round(n).toString().replace(/\B(?=(\d{3})+(?!\d))/g, ','); }
function fmtDate_(ms) { return Utilities.formatDate(new Date(ms), CONFIG.TIMEZONE, 'd MMM yyyy'); }
function esc_(s) { return String(s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }

// ─────────────────────────── Realtime Database (REST + OAuth) ───────────────────────────
function dbUrl_() {
  var u = PropertiesService.getScriptProperties().getProperty('FIREBASE_DB_URL');
  if (!u) throw new Error('Script Properties içine FIREBASE_DB_URL ekle.');
  return u.replace(/\/+$/, '');
}
function dbGet_(path, params) {
  var q = [];
  if (params) Object.keys(params).forEach(function (k) { q.push(encodeURIComponent(k) + '=' + encodeURIComponent(params[k])); });
  var res = UrlFetchApp.fetch(dbUrl_() + '/' + path + '.json' + (q.length ? '?' + q.join('&') : ''), {
    headers: { Authorization: 'Bearer ' + ScriptApp.getOAuthToken() },
    muteHttpExceptions: true,
  });
  if (res.getResponseCode() !== 200) throw new Error('RTDB GET ' + path + ' → ' + res.getResponseCode() + ' ' + res.getContentText());
  return JSON.parse(res.getContentText());
}
function dbPatch_(path, obj) {
  UrlFetchApp.fetch(dbUrl_() + '/' + path + '.json', {
    method: 'patch',
    contentType: 'application/json',
    payload: JSON.stringify(obj),
    headers: { Authorization: 'Bearer ' + ScriptApp.getOAuthToken() },
    muteHttpExceptions: true,
  });
}
