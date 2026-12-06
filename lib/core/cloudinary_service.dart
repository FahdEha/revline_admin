// lib/core/cloudinary_service.dart
//
// Merkez logosunu cihazdan seçip Cloudinary'ye yükler; dönen güvenli URL
// Realtime Database'de merchants/{mid}/logoUrl altına kaydedilir.
//
// GÜVENLİK: API secret uygulamaya KONMAZ (istemci kodu herkes tarafından okunabilir).
// Yükleme "unsigned upload preset" ile yapılır. Cloudinary panelinde bir kez:
//   Settings → Upload → Upload presets → Add upload preset
//     • Signing mode: Unsigned
//     • Preset name : revline_logos   (aşağıdaki [uploadPreset] ile aynı olmalı)
//     • Folder      : revline/logos
//     • Allowed formats: png, jpg, jpeg, webp, svg   (isteğe bağlı)

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class CloudinaryConfig {
  const CloudinaryConfig._();

  static const String cloudName = 'dskg4lsue';
  static const String uploadPreset = 'revline_logos';
  static const String folder = 'revline/logos';

  /// En fazla yükleme boyutu (bayt).
  static const int maxBytes = 5 * 1024 * 1024;
}

class CloudinaryException implements Exception {
  const CloudinaryException(this.message);
  final String message;

  @override
  String toString() => message;
}

class CloudinaryService {
  const CloudinaryService._();

  static const List<String> _allowedExt = ['png', 'jpg', 'jpeg', 'webp', 'svg'];

  /// [bytes] içeriğini yükler ve https URL'sini döner.
  static Future<String> uploadLogo({required Uint8List bytes, required String filename}) async {
    if (bytes.isEmpty) throw const CloudinaryException('The selected file is empty.');
    if (bytes.length > CloudinaryConfig.maxBytes) {
      throw const CloudinaryException('The logo is larger than 5 MB. Choose a smaller image.');
    }
    final dot = filename.lastIndexOf('.');
    final ext = dot >= 0 ? filename.substring(dot + 1).toLowerCase() : '';
    if (ext.isNotEmpty && !_allowedExt.contains(ext)) {
      throw const CloudinaryException('Use a PNG, JPG, WebP or SVG image.');
    }

    final uri = Uri.parse('https://api.cloudinary.com/v1_1/${CloudinaryConfig.cloudName}/image/upload');
    final req = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = CloudinaryConfig.uploadPreset
      ..fields['folder'] = CloudinaryConfig.folder
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename.isEmpty ? 'logo.png' : filename));

    http.StreamedResponse streamed;
    try {
      streamed = await req.send().timeout(const Duration(seconds: 60));
    } catch (_) {
      throw const CloudinaryException('Network error while uploading. Check your connection and try again.');
    }
    final body = await streamed.stream.bytesToString();

    Map<String, dynamic> json = const {};
    try {
      final d = jsonDecode(body);
      if (d is Map<String, dynamic>) json = d;
    } catch (_) {}

    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      final err = json['error'];
      final msg = err is Map ? (err['message']?.toString() ?? '') : '';
      if (msg.toLowerCase().contains('preset')) {
        throw CloudinaryException(
          'Cloudinary upload preset "${CloudinaryConfig.uploadPreset}" is missing or not unsigned. Create it in the Cloudinary dashboard.',
        );
      }
      throw CloudinaryException(msg.isNotEmpty ? msg : 'Upload failed (${streamed.statusCode}).');
    }

    final url = json['secure_url']?.toString() ?? '';
    if (url.isEmpty) throw const CloudinaryException('Upload finished but no image URL was returned.');
    return _optimized(url);
  }

  /// Yüklenen görseli 600px'e sınırlayıp kaliteyi otomatik ayarlar (SVG hariç).
  static String _optimized(String url) {
    if (url.toLowerCase().endsWith('.svg')) return url;
    const marker = '/upload/';
    final i = url.indexOf(marker);
    if (i < 0) return url;
    return '${url.substring(0, i + marker.length)}q_auto,w_600,c_limit/${url.substring(i + marker.length)}';
  }
}
