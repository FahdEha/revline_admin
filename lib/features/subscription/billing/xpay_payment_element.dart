// lib/features/subscription/billing/xpay_payment_element.dart
//
// Hosts XPay's secure Payment Element (an XPay-controlled iframe) inside the
// REVLINE checkout. Card data is typed into XPay's element, never into a
// Flutter field, and never reaches REVLINE servers or the database.
// Bridge: web/xpay/revline_xpay.js (window.RevlineXPay).

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

@JS('RevlineXPay')
external JSObject? get _bridge;

Completer<void>? _bridgeLoading;

/// Injects `xpay/revline_xpay.js` once (relative to the app base href).
Future<void> _ensureBridge() {
  if (_bridge != null) return Future.value();
  final existing = _bridgeLoading;
  if (existing != null) return existing.future;
  final c = Completer<void>();
  _bridgeLoading = c;
  final script = web.document.createElement('script') as web.HTMLScriptElement;
  script.src = 'xpay/revline_xpay.js';
  script.async = true;
  script.onload = ((web.Event _) {
    if (!c.isCompleted) c.complete();
  }).toJS;
  script.onerror = ((web.Event _) {
    _bridgeLoading = null;
    if (!c.isCompleted) c.completeError(const XPayElementError('bridge_load_failed'));
  }).toJS;
  web.document.head!.appendChild(script);
  return c.future;
}

class XPayElementError implements Exception {
  const XPayElementError(this.code, [this.message = '', this.declineCode]);
  final String code;
  final String message;
  final String? declineCode;

  factory XPayElementError.fromJson(Object? raw) {
    try {
      final j = raw is String ? jsonDecode(raw) as Map<String, dynamic> : raw as Map<String, dynamic>;
      return XPayElementError('${j['code'] ?? 'unknown'}', '${j['message'] ?? ''}', j['declineCode']?.toString());
    } catch (_) {
      return const XPayElementError('unknown');
    }
  }

  @override
  String toString() => message.isNotEmpty ? message : code;
}

/// A payment method XPay enabled for this checkout session.
class XPayMethodInfo {
  const XPayMethodInfo(this.type, this.displayName, this.category);
  final String type;
  final String displayName;
  final String category;
}

class XPayElementState {
  const XPayElementState({this.complete = false, this.selectedType});
  final bool complete;
  final String? selectedType;
}

class XPayConfirmResult {
  const XPayConfirmResult.ok() : ok = true, error = null;
  const XPayConfirmResult.failed(this.error) : ok = false;
  final bool ok;
  final XPayElementError? error;
}

/// Controller used by the checkout page to confirm the payment.
class XPayElementController {
  String? _handle;
  bool get ready => _handle != null;

  Future<XPayConfirmResult> confirm({String email = '', String name = '', String phone = ''}) async {
    final h = _handle;
    final api = _bridge;
    if (h == null || api == null) return const XPayConfirmResult.failed(XPayElementError('not_mounted'));
    final customer = jsonEncode({
      if (email.isNotEmpty) 'email': email,
      if (name.isNotEmpty) 'name': name,
      if (phone.isNotEmpty) 'phone': phone,
    });
    try {
      final promise = api.callMethodVarArgs<JSPromise<JSString>>('confirm'.toJS, [h.toJS, customer.toJS]);
      final raw = (await promise.toDart).toDart;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j['ok'] == true) return const XPayConfirmResult.ok();
      return XPayConfirmResult.failed(XPayElementError.fromJson(j['error']));
    } catch (_) {
      return const XPayConfirmResult.failed(XPayElementError('confirm_failed'));
    }
  }
}

/// Appearance passed to XPay (hex colours only, per the SDK).
Map<String, Object?> revlineXPayAppearance({required bool arabic}) => {
      'colorMode': 'dark',
      'borderStyle': 'rounded',
      'spacing': 'normal',
      'inputSize': 'medium',
      'inputStyle': 'filled',
      'formLayout': 'spacious',
      'fontFamily': arabic ? 'Cairo' : 'Plus Jakarta Sans',
      'colors': {
        'primary': '#E0123F',
        'primaryForeground': '#FFFFFF',
        'background': '#14090E',
        'foreground': '#F4EBDD',
        'border': '#3D1C27',
        'input': '#1C0D14',
        'ring': '#FF2E5F',
        'muted': '#22111A',
        'mutedForeground': '#B8A79C',
        'accent': '#F2C46C',
        'accentForeground': '#0A0508',
        'destructive': '#FF3B62',
      },
    };

class XPayPaymentElement extends StatefulWidget {
  const XPayPaymentElement({
    super.key,
    required this.publishableKey,
    required this.clientSecret,
    required this.locale,
    required this.controller,
    this.defaultPaymentMethod,
    this.onReady,
    this.onMethods,
    this.onChange,
    this.onError,
  });

  final String publishableKey;
  final String clientSecret;
  final String locale; // 'en' | 'ar'
  final XPayElementController controller;
  final String? defaultPaymentMethod;
  final VoidCallback? onReady;
  final ValueChanged<List<XPayMethodInfo>>? onMethods;
  final ValueChanged<XPayElementState>? onChange;
  final ValueChanged<XPayElementError>? onError;

  @override
  State<XPayPaymentElement> createState() => _XPayPaymentElementState();
}

int _viewSeq = 0;

class _XPayPaymentElementState extends State<XPayPaymentElement> {
  late final String _viewType = 'revline-xpay-element-${++_viewSeq}';
  web.HTMLDivElement? _host;
  double _height = 280;
  String? _handle;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final el = web.document.createElement('div') as web.HTMLDivElement;
      el.style
        ..width = '100%'
        ..minHeight = '100%'
        ..boxSizing = 'border-box'
        ..background = 'transparent';
      _host = el;
      return el;
    });
  }

  void _onCreated(int _) {
    // Let the platform view attach to the DOM before XPay mounts into it.
    Future<void>.delayed(const Duration(milliseconds: 30), _mount);
  }

  List<XPayMethodInfo> _methods(Map<String, dynamic>? session) {
    final list = session?['paymentMethods'];
    if (list is! List) return const [];
    return [
      for (final m in list)
        if (m is Map) XPayMethodInfo('${m['type'] ?? ''}', '${m['displayName'] ?? m['type'] ?? ''}', '${m['category'] ?? ''}'),
    ];
  }

  Future<void> _mount() async {
    final el = _host;
    if (_disposed || el == null) return;
    try {
      await _ensureBridge();
      final api = _bridge;
      if (api == null) throw const XPayElementError('bridge_unavailable');
      final opts = jsonEncode({
        'publishableKey': widget.publishableKey,
        'clientSecret': widget.clientSecret,
        'locale': widget.locale,
        'appearance': revlineXPayAppearance(arabic: widget.locale == 'ar'),
        if (widget.defaultPaymentMethod != null && widget.defaultPaymentMethod!.isNotEmpty)
          'defaultPaymentMethod': widget.defaultPaymentMethod,
      });
      final callbacks = JSObject()
        ..setProperty(
            'onReady'.toJS,
            ((JSString s) {
              if (_disposed) return;
              try {
                widget.onMethods?.call(_methods(jsonDecode(s.toDart) as Map<String, dynamic>?));
              } catch (_) {}
              widget.onReady?.call();
            }).toJS)
        ..setProperty(
            'onChange'.toJS,
            ((JSString s) {
              if (_disposed) return;
              try {
                final j = jsonDecode(s.toDart) as Map<String, dynamic>;
                widget.onChange?.call(XPayElementState(complete: j['complete'] == true, selectedType: j['type']?.toString()));
              } catch (_) {}
            }).toJS)
        ..setProperty(
            'onError'.toJS,
            ((JSString s) {
              if (_disposed) return;
              widget.onError?.call(XPayElementError.fromJson(s.toDart));
            }).toJS)
        ..setProperty(
            'onResize'.toJS,
            ((JSNumber px) {
              if (_disposed) return;
              final h = px.toDartDouble;
              if ((h - _height).abs() > 1 && mounted) setState(() => _height = h.clamp(120, 2000).toDouble());
            }).toJS);
      final promise = api.callMethodVarArgs<JSPromise<JSString>>('mount'.toJS, [el, opts.toJS, callbacks]);
      final raw = (await promise.toDart).toDart;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j['ok'] != true) throw XPayElementError.fromJson(j['error']);
      _handle = '${j['id']}';
      if (_disposed) {
        _destroy();
        return;
      }
      widget.controller._handle = _handle;
      final methods = _methods(j['session'] as Map<String, dynamic>?);
      if (methods.isNotEmpty) widget.onMethods?.call(methods);
    } catch (e) {
      if (_disposed) return;
      widget.onError?.call(e is XPayElementError ? e : const XPayElementError('mount_failed'));
    }
  }

  void _destroy() {
    final h = _handle;
    _handle = null;
    if (widget.controller._handle == h) widget.controller._handle = null;
    if (h == null) return;
    try {
      _bridge?.callMethodVarArgs('destroy'.toJS, [h.toJS]);
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _destroy();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: _height,
      child: HtmlElementView(viewType: _viewType, onPlatformViewCreated: _onCreated),
    );
  }
}
