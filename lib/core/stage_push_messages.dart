// lib/core/stage_push_messages.dart
//
// Aşama bildirimi metinleri (saf; dart:html / Firebase içermez — VM testlerinde kullanılabilir).

/// Hangi aşamalarda bildirim gitsin. Gerekirse buradan aç/kapat.
/// ('received' ilk kayıt, 'delivered' teslim sihirbazından geçtiği için yok.)
const Map<String, ({String title, String body})> kStagePushMessages = {
  'diagnosis': (
    title: 'Your vehicle is being diagnosed',
    body: '{vehicle} is now in diagnosis at {center}.',
  ),
  'repairing': (
    title: 'Your vehicle is being repaired',
    body: '{vehicle} is now in repair at {center}.',
  ),
  'washing': (
    title: 'Your vehicle is in the wash',
    body: '{vehicle} is being washed at {center}.',
  ),
  'ready': (
    title: 'Your vehicle is ready for pickup',
    body: '{vehicle} is ready. See you at {center}!',
  ),
};

/// L-09: Arapça şablonlar. Müşteri uygulaması seçili dili customers/{uid}/profile/language
/// alanına yazar ('ar' | 'en'); alan yoksa İngilizce gönderilir (eski davranış).
const Map<String, ({String title, String body})> kStagePushMessagesAr = {
  'diagnosis': (
    title: 'سيارتك قيد الفحص',
    body: '{vehicle} الآن في مرحلة الفحص لدى {center}.',
  ),
  'repairing': (
    title: 'سيارتك قيد الإصلاح',
    body: '{vehicle} الآن في مرحلة الإصلاح لدى {center}.',
  ),
  'washing': (
    title: 'سيارتك في الغسيل',
    body: 'يتم غسل {vehicle} لدى {center}.',
  ),
  'ready': (
    title: 'سيارتك جاهزة للاستلام',
    body: '{vehicle} جاهزة. نراك في {center}!',
  ),
};

/// Müşterinin bildirim dili için şablon (bilinmeyen dil → İngilizce).
({String title, String body})? stagePushTemplate(String stage, String language) {
  if (language.trim().toLowerCase() == 'ar') return kStagePushMessagesAr[stage] ?? kStagePushMessages[stage];
  return kStagePushMessages[stage];
}
