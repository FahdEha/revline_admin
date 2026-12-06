// lib/core/fcm_sender.dart
// Push gönderimi: yalnızca güvenilir bir gateway üzerinden (yalnızca Flutter Web).

import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart';

class PushMessage {
  const PushMessage({
    required this.uid,
    required this.token,
    required this.title,
    required this.body,
    this.data = const {},
  });

  final String uid;
  final String token;
  final String title;
  final String body;
  final Map<String, String> data;
}

class PushResult {
  const PushResult({required this.ok, this.invalid = false, this.error = ''});

  final bool ok;

  /// Token artık geçersiz (UNREGISTERED / NOT_FOUND): müşteriden silinmeli
  final bool invalid;
  final String error;
}

abstract class PushTransport {
  String get label;

  Future<List<PushResult>> sendAll(
      List<PushMessage> messages, {
        void Function(int done, int total)? onProgress,
      });
}

class _Http {
  const _Http(this.status, this.body);
  final int status;
  final String body;
}

Future<_Http> _post(String url, Map<String, String> headers, String body) {
  final c = Completer<_Http>();
  final req = html.HttpRequest();
  req.open('POST', url);
  headers.forEach((k, v) => req.setRequestHeader(k, v));
  req.onLoadEnd.listen((_) {
    if (!c.isCompleted) c.complete(_Http(req.status ?? 0, req.responseText ?? ''));
  });
  req.onError.listen((_) {
    if (!c.isCompleted) c.complete(const _Http(0, 'Network or CORS error'));
  });
  req.send(body);
  return c.future;
}

// C-02: DirectFcmTransport (servis hesabı private key'i ile tarayıcıda JWT imzalayıp FCM'e doğrudan
// gönderim) kaldırıldı. Private key hiçbir istemciye indirilmemeli; push yalnızca aşağıdaki
// güvenilir gateway üzerinden gönderilir.

/// Kendi ara katmanın (Cloudflare Worker, Apps Script…) için.
/// POST {messages:[{token,title,body,data}]}  Authorization: Bearer <Firebase ID token>
/// Yanıt: {results:[{ok:true|false, invalid:true|false, error:"…"}]}  (mesajlarla aynı sıra)
class GatewayTransport implements PushTransport {
  GatewayTransport(this.url);
  final String url;

  @override
  String get label => 'Push gateway';

  @override
  Future<List<PushResult>> sendAll(List<PushMessage> messages, {void Function(int done, int total)? onProgress}) async {
    final out = <PushResult>[];
    String? idToken;
    try {
      idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {}
    for (var i = 0; i < messages.length; i += 200) {
      final chunk = messages.sublist(i, math.min(i + 200, messages.length));
      final body = jsonEncode({
        'messages': [
          for (final m in chunk) {'token': m.token, 'title': m.title, 'body': m.body, 'data': m.data},
        ],
      });
      final r = await _post(url, {
        'Content-Type': 'application/json',
        if (idToken != null) 'Authorization': 'Bearer $idToken',
      }, body);
      if (r.status >= 200 && r.status < 300) {
        try {
          final results = (jsonDecode(r.body) as Map<String, dynamic>)['results'] as List<dynamic>;
          for (var k = 0; k < chunk.length; k++) {
            final x = k < results.length ? results[k] as Map<String, dynamic> : const <String, dynamic>{};
            out.add(PushResult(ok: x['ok'] == true, invalid: x['invalid'] == true, error: x['error']?.toString() ?? ''));
          }
        } catch (_) {
          out.addAll(List.filled(chunk.length, const PushResult(ok: false, error: 'Unexpected gateway response')));
        }
      } else {
        final err = PushResult(ok: false, error: r.status == 0 ? 'Gateway unreachable (network/CORS)' : 'Gateway ${r.status}');
        out.addAll(List.filled(chunk.length, err));
      }
      onProgress?.call(out.length, messages.length);
    }
    return out;
  }
}