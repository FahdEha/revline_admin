class ShellInfo {
  final String merchantId;
  final String merchantName;
  final String ownerName;
  final String merchantLogo;
  final String centerCode;
  final String planName; // trial, standard, premium, enterprise
  final int daysLeft;
  final bool isTrial;
  final bool isExpired;
  final bool isSubActive;
  final double trialProgress; // 0.0 ile 1.0 arası (Sadece 3 günlük trial için)

  /// AppSubscription.state: trial | trial_expired | active | verifying | cancelling | expired | inactive
  /// Boş: henüz yüklenmedi.
  final String subState;

  /// Abonelik / deneme bitiş tarihi kayıtlı mı? (false ise kalan gün bilinmiyor)
  final bool hasEndDate;

  ShellInfo({
    required this.merchantId,
    required this.merchantName,
    required this.ownerName,
    required this.merchantLogo,
    required this.centerCode,
    required this.planName,
    required this.daysLeft,
    required this.isTrial,
    required this.isExpired,
    required this.isSubActive,
    required this.trialProgress,
    this.subState = '',
    this.hasEndDate = false,
  });

  bool get isLoaded => subState.isNotEmpty;
  bool get isVerifying => subState == 'verifying';
  bool get isCancelling => subState == 'cancelling';

  /// Yükleniyor / oturum yok. Önceki merkezin adı veya sabit örnek isimler gösterilmez.
  factory ShellInfo.empty({String merchantId = ''}) {
    return ShellInfo(
      merchantId: merchantId,
      merchantName: '',
      ownerName: '',
      merchantLogo: '',
      centerCode: '------',
      planName: '',
      daysLeft: 0,
      isTrial: false,
      isExpired: false,
      isSubActive: false,
      trialProgress: 0.0,
    );
  }
}
