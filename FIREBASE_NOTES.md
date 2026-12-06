# Revline — Firebase / güvenlik notları

Bu dosya kod değişikliğiyle çözülemeyen, Firebase/Cloudinary konsolunda yapılması gereken işleri listeler.

## 1. Realtime Database
- Müşteri uygulaması servis kodunu `merchants` altında `serviceCode` alanına göre sorgular
  (`orderByChild('serviceCode').equalTo(KOD)`). Kurallarda indeks olmalı:
  `"merchants": { ".indexOn": ["serviceCode"] }`
- Müşteri, `merchants/{mid}/jobOrders/{jobId}/serviceOrders/{oid}` altında yalnızca `status` ve
  `respondedAt` alanlarını yazabilmeli (Dijital Onay). Admin (merchant sahibi) tüm alanları yazar.
- Abonelik kilidi şu an arayüz katmanında (admin) ve kod girişinde (müşteri). Gerçek zorlama için
  kurallarda `merchants/{mid}/subscription` durumu kontrol edilmeli.

## 2. Push (FCM) — ÖNEMLİ
Admin panel, `platform/push` altında saklanan service account JSON'u (private key) tarayıcıdan okuyup
FCM v1 ile doğrudan push atıyor. Bu key'e okuma izni olan herkes Firebase projeniz adına push
gönderebilir. Öneri: Cloud Function/Apps Script ile bir "gateway" kurun, panelde `gatewayUrl`
ayarını doldurun (kodda `AppPushConfig.gatewayUrl` ve gateway transport zaten destekleniyor) ve
service account JSON'u veritabanından silin. Key'in veritabanında bulunduğu süre boyunca yenileyin (rotate).

## 3. Cloudinary
- Müşteri uygulamasında eski `api_secret` koddan kaldırıldı. Bu secret açığa çıktığı için
  Cloudinary panelinden **yenileyin (Regenerate API secret)**.
- Araç fotoğrafı yüklemesi artık imzasız (unsigned) preset ile yapılıyor: `revline_logos`
  (adminin logo yüklemesindeki preset). İsterseniz araç fotoğrafları için ayrı bir unsigned preset
  (ör. `revline_cars`, klasör `revline/cars`) açıp `vehicles_screen.dart` içindeki `_cloudPreset`
  değerini değiştirin.
