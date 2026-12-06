// lib/core/file_download.dart
// Web üzerinde gerçek dosya indirme yardımcısı (Flutter Web).

import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';

/// Verilen metni bir dosya olarak tarayıcıdan indirir.
void downloadTextFile({
  required String fileName,
  required String content,
  String mimeType = 'text/csv;charset=utf-8',
  bool withBom = true,
}) {
  final bytes = <int>[
    if (withBom) ...[0xEF, 0xBB, 0xBF],
    ...utf8.encode(content),
  ];

  final blob = html.Blob([Uint8List.fromList(bytes)], mimeType);
  final url = html.Url.createObjectUrlFromBlob(blob);

  final anchor = html.AnchorElement(href: url)
    ..setAttribute('download', fileName)
    ..style.display = 'none';

  html.document.body?.children.add(anchor);
  anchor.click();
  anchor.remove();
  html.Url.revokeObjectUrl(url);
}

/// HTML belgesini yeni sekmede açar ve yazdırma penceresini otomatik tetikler.
void printHtmlDocument(String content) {
  const script =
      '<script>window.addEventListener("load",function(){setTimeout(function(){window.print();},500);});</script>';
  final doc = content.contains('</body>') ? content.replaceFirst('</body>', '$script</body>') : '$content$script';
  final blob = html.Blob([doc], 'text/html;charset=utf-8');
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.window.open(url, '_blank');
}

/// Harici bir adresi yeni sekmede açar (WhatsApp vb.)
void openExternalUrl(String url) {
  html.window.open(url, '_blank');
}