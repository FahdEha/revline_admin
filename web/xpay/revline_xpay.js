// REVLINE ⇄ XPay Payment Element bridge (window.RevlineXPay).
//
// Card numbers, CVV and wallet credentials are entered inside XPay's own
// secure Payment Element; this bridge only mounts it, relays UI state to
// Flutter and calls `checkout.confirm()`. Nothing sensitive passes through
// REVLINE code. All values crossing into Dart are JSON strings.
(function () {
  'use strict';
  var SDK_URL = 'https://checkout.xpay.app/v1/sdk.js';
  var sdkPromise = null;
  var handles = {};
  var seq = 0;

  function loadSdk() {
    if (window.XPay) return Promise.resolve();
    if (sdkPromise) return sdkPromise;
    sdkPromise = new Promise(function (resolve, reject) {
      var s = document.createElement('script');
      s.src = SDK_URL;
      s.async = true;
      s.onload = function () {
        if (window.XPay) resolve();
        else reject(new Error('sdk_unavailable'));
      };
      s.onerror = function () {
        sdkPromise = null;
        reject(new Error('sdk_load_failed'));
      };
      document.head.appendChild(s);
    });
    return sdkPromise;
  }

  function err(e) {
    if (!e) return { code: 'unknown', message: '' };
    return {
      code: e.code || e.type || (e.message === 'sdk_load_failed' ? 'sdk_load_failed' : 'unknown'),
      message: e.message || '',
      declineCode: e.declineCode || null,
      type: e.type || null,
    };
  }

  function summarize(session) {
    if (!session) return null;
    var st = session.status || {};
    return {
      id: session.id || null,
      status: typeof st === 'string' ? st : st.type || null,
      paymentStatus: typeof st === 'object' ? st.paymentStatus || null : session.paymentStatus || null,
      amountTotal: typeof session.amountTotal === 'number' ? session.amountTotal : null,
      currency: session.currency || null,
      livemode: session.livemode === true,
      canConfirm: session.canConfirm === true,
      paymentMethods: (session.paymentMethods || []).map(function (m) {
        return { type: m.type, displayName: m.displayName || m.type, category: m.category || null, icon: m.icon || null };
      }),
    };
  }

  /**
   * Mounts the Payment Element into [el].
   * opts: { publishableKey, clientSecret, locale, appearance, defaultPaymentMethod }
   * cb:   { onReady(json), onChange(json), onError(json), onResize(px) }
   * Resolves to JSON { ok: true, id, session } or { ok: false, error } (never rejects).
   */
  function mount(el, optsJson, cb) {
    var opts = JSON.parse(optsJson);
    var id = 'h' + ++seq;
    return loadSdk()
      .then(function () {
        var xpay = window.XPay(opts.publishableKey);
        return xpay.initCheckout({
          clientSecret: opts.clientSecret,
          appearance: opts.appearance || undefined,
          locale: opts.locale === 'ar' ? 'ar' : 'en',
        });
      })
      .then(function (checkout) {
        var elements = checkout.getElements();
        var peOpts = { layout: 'accordion' };
        if (opts.defaultPaymentMethod) peOpts.defaultPaymentMethod = opts.defaultPaymentMethod;
        var pe = elements.create('payment', peOpts);
        var h = { checkout: checkout, elements: elements, pe: pe, ro: null, el: el };
        handles[id] = h;

        pe.on('ready', function () {
          cb.onReady(JSON.stringify(summarize(checkout)));
        });
        pe.on('loaderror', function (e) {
          cb.onError(JSON.stringify(err(e)));
        });
        pe.on('change', function (ev) {
          cb.onChange(
            JSON.stringify({
              complete: !!(ev && ev.complete),
              empty: !!(ev && ev.empty),
              type: ev && ev.value ? ev.value.type || null : null,
            })
          );
        });
        if (typeof checkout.on === 'function') {
          checkout.on('error', function (e) {
            cb.onError(JSON.stringify(err(e)));
          });
        }
        pe.mount(el);

        var last = 0;
        var measure = function () {
          var inner = el.firstElementChild;
          var px = Math.ceil(inner ? inner.getBoundingClientRect().height : el.scrollHeight || 0);
          if (px && px !== last) {
            last = px;
            cb.onResize(px);
          }
        };
        if (window.ResizeObserver) {
          h.ro = new ResizeObserver(measure);
          h.ro.observe(el);
          var watch = function () {
            var inner = el.firstElementChild;
            if (inner && inner !== h.watched) {
              h.watched = inner;
              h.ro.observe(inner);
              measure();
            }
          };
          watch();
          if (window.MutationObserver) {
            h.mo = new MutationObserver(watch);
            h.mo.observe(el, { childList: true });
          }
        }
        return JSON.stringify({ ok: true, id: id, session: summarize(checkout) });
      })
      .catch(function (e) {
        return JSON.stringify({ ok: false, error: err(e) });
      });
  }

  /** Confirms the payment. Resolves JSON { ok, session?, error? } (never rejects). */
  function confirm(id, customerJson) {
    var h = handles[id];
    if (!h) return Promise.resolve(JSON.stringify({ ok: false, error: { code: 'not_mounted' } }));
    var customer = customerJson ? JSON.parse(customerJson) : null;
    var options = { redirect: 'if_required' };
    if (customer && (customer.email || customer.name || customer.phone)) options.customerDetails = customer;
    return h.checkout
      .confirm(options)
      .then(function (r) {
        if (r && r.type === 'error') return JSON.stringify({ ok: false, error: err(r.error) });
        return JSON.stringify({ ok: true, session: summarize(r && r.session) });
      })
      .catch(function (e) {
        return JSON.stringify({ ok: false, error: err(e) });
      });
  }

  function destroy(id) {
    var h = handles[id];
    if (!h) return;
    delete handles[id];
    try {
      if (h.ro) h.ro.disconnect();
      if (h.mo) h.mo.disconnect();
    } catch (_) {}
    try {
      h.pe.destroy();
    } catch (_) {}
    try {
      h.elements.destroy();
    } catch (_) {}
  }

  window.RevlineXPay = { load: loadSdk, mount: mount, confirm: confirm, destroy: destroy };
})();
