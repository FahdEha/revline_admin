// Arabic strings for XPay checkout, payment confirmation and payment methods.
// Spread into kArExact / kArPatterns (ar_dictionary.dart). Keys must not
// duplicate any key that already exists there.

const Map<String, String> kArBillingExact = {
  'Secure checkout': 'دفع آمن',
  'Payment confirmation': 'تأكيد الدفع',
  'Total due today': 'الإجمالي المستحق اليوم',
  'Includes all fees · charged in Egyptian pounds': 'شامل جميع الرسوم · يُخصم بالجنيه المصري',
  'Discount or coupon code': 'كود الخصم أو الكوبون',
  'Apply': 'تطبيق',
  'Restart': 'إعادة البدء',
  'Retry': 'إعادة المحاولة',
  'Processing payment…': 'جارٍ تنفيذ الدفع…',
  'Preparing secure checkout…': 'جارٍ تجهيز الدفع الآمن…',
  'This checkout expired for your security. Start a new one to continue.':
      'انتهت صلاحية عملية الدفع هذه حفاظًا على أمانك. ابدأ عملية جديدة للمتابعة.',
  'The secure payment form could not be loaded. Check your connection and try again.':
      'تعذّر تحميل نموذج الدفع الآمن. تحقق من اتصالك وحاول مرة أخرى.',
  'Back to subscription': 'العودة إلى الاشتراك',
  'Encrypted & secure': 'مشفّر وآمن',
  'XPay test mode': 'وضع الاختبار في XPay',
  'Your plan': 'باقتك',
  '/ month': '/ شهريًا',
  "What's included": 'ما الذي تتضمنه الباقة',
  'Billed monthly. Your plan activates as soon as XPay confirms the payment — no manual review.':
      'تُحتسب شهريًا. تُفعَّل باقتك فور تأكيد XPay للدفع — دون مراجعة يدوية.',
  'TLS encrypted': 'تشفير TLS',
  '3-D Secure': 'التحقق ثلاثي الأبعاد 3-D Secure',
  'Processed by XPay': 'تتم المعالجة عبر XPay',
  'Your card details are entered in XPay’s secure form and are never stored by REVLINE.':
      'تُدخل بيانات بطاقتك في نموذج XPay الآمن ولا تخزنها ريفلاين أبدًا.',
  'Nothing to pay by card right now': 'لا يوجد مبلغ مستحق للدفع بالبطاقة الآن',
  'Checkout unavailable': 'الدفع غير متاح',
  'Your card was declined. Try another card or contact your bank.': 'تم رفض بطاقتك. جرّب بطاقة أخرى أو تواصل مع البنك.',
  'This card has expired. Please use another card.': 'انتهت صلاحية هذه البطاقة. يرجى استخدام بطاقة أخرى.',
  'The security code (CVC) is incorrect.': 'رمز الأمان (CVC) غير صحيح.',
  'Insufficient funds on this card.': 'الرصيد غير كافٍ في هذه البطاقة.',
  'This checkout has expired. Start a new one to continue.': 'انتهت صلاحية عملية الدفع هذه. ابدأ عملية جديدة للمتابعة.',
  'Please complete your payment details.': 'يرجى استكمال بيانات الدفع.',
  'The payment was cancelled.': 'تم إلغاء الدفع.',
  'Network problem while contacting the payment provider. Please try again.':
      'حدثت مشكلة في الشبكة أثناء الاتصال بمزوّد الدفع. يرجى المحاولة مرة أخرى.',
  'The payment could not be completed. Please check your details and try again.':
      'تعذّر إتمام الدفع. يرجى مراجعة بياناتك والمحاولة مرة أخرى.',
  'Confirming your payment': 'جارٍ تأكيد الدفع',
  'We are verifying the payment directly with XPay. This usually takes a few seconds — please keep this page open.':
      'نتحقق من الدفع مباشرة مع XPay. يستغرق ذلك عادةً بضع ثوانٍ — يرجى إبقاء هذه الصفحة مفتوحة.',
  'Payment pending': 'الدفع قيد الانتظار',
  'Your payment has been started but is not confirmed yet (for example, a kiosk or wallet payment awaiting completion). Your plan activates automatically as soon as XPay confirms it.':
      'بدأت عملية الدفع لكنها لم تُؤكَّد بعد (مثل دفع عبر منفذ أو محفظة بانتظار الإتمام). ستُفعَّل باقتك تلقائيًا فور تأكيد XPay.',
  'Check again': 'التحقق مرة أخرى',
  'Payment not completed': 'لم يكتمل الدفع',
  'We have not received a confirmed payment for this checkout, so your plan has not changed. You can try again at any time.':
      'لم نستلم دفعة مؤكدة لعملية الدفع هذه، لذلك لم تتغير باقتك. يمكنك المحاولة مرة أخرى في أي وقت.',
  'Payment failed': 'فشل الدفع',
  'The payment could not be completed and you have not been charged by REVLINE. Please try again or use another payment method.':
      'تعذّر إتمام الدفع ولم تخصم ريفلاين أي مبلغ. يرجى المحاولة مرة أخرى أو استخدام وسيلة دفع أخرى.',
  'Checkout expired': 'انتهت صلاحية عملية الدفع',
  'Checkout cancelled': 'أُلغيت عملية الدفع',
  'This checkout expired before a payment was confirmed. Your plan has not changed.':
      'انتهت صلاحية عملية الدفع قبل تأكيد أي دفعة. لم تتغير باقتك.',
  'This checkout was cancelled before a payment was confirmed. Your plan has not changed.':
      'أُلغيت عملية الدفع قبل تأكيد أي دفعة. لم تتغير باقتك.',
  'Start a new checkout': 'بدء عملية دفع جديدة',
  'We received a payment that does not match this checkout exactly, so it needs a manual check before your plan is activated. The REVLINE team will follow up with you.':
      'استلمنا دفعة لا تطابق عملية الدفع هذه تمامًا، لذا تحتاج إلى مراجعة يدوية قبل تفعيل باقتك. سيتواصل معك فريق ريفلاين.',
  'We could not verify this payment': 'تعذّر التحقق من هذا الدفع',
  'Something went wrong. Please try again.': 'حدث خطأ ما. يرجى المحاولة مرة أخرى.',
  'Payment confirmed': 'تم تأكيد الدفع',
  'Congratulations': 'تهانينا',
  'Subscription status': 'حالة الاشتراك',
  'Activating…': 'جارٍ التفعيل…',
  'Starts': 'يبدأ في',
  'Renews / expires': 'التجديد / الانتهاء',
  'Go to the REVLINE console': 'الانتقال إلى لوحة ريفلاين',
  'View subscription & receipt': 'عرض الاشتراك والإيصال',
  'Card & wallets': 'البطاقات والمحافظ',
  'Secure online payment via XPay · monthly': 'دفع إلكتروني آمن عبر XPay · شهريًا',
  'Instant': 'فوري',
  'Loading payment methods…': 'جارٍ تحميل وسائل الدفع…',
  'No payment method is available right now.': 'لا توجد وسيلة دفع متاحة حاليًا.',
  'Choose an available payment method.': 'اختر وسيلة دفع متاحة.',
  'Online payments are billed monthly. Switch to monthly billing to pay by card.':
      'المدفوعات الإلكترونية شهرية. انتقل إلى الفوترة الشهرية للدفع بالبطاقة.',
  'Currently unavailable.': 'غير متاحة حاليًا.',
  'Pay securely with your card or wallet through XPay. Your plan activates as soon as the payment is confirmed.':
      'ادفع بأمان ببطاقتك أو محفظتك عبر XPay. تُفعَّل باقتك فور تأكيد الدفع.',
  'This payment method is not available right now.': 'وسيلة الدفع هذه غير متاحة حاليًا.',
  'valU': 'ڤاليو',
  'Fawry': 'فوري',
  'Apple Pay': 'Apple Pay',
  'Kiosk': 'منفذ دفع',
  'This coupon code is not valid.': 'كود الكوبون غير صالح.',
  'This coupon is no longer active.': 'هذا الكوبون لم يعد مفعّلًا.',
  'This coupon has expired.': 'انتهت صلاحية هذا الكوبون.',
  'This coupon is not active yet.': 'هذا الكوبون غير مفعّل بعد.',
  'You have already used this coupon.': 'لقد استخدمت هذا الكوبون من قبل.',
  'This coupon has reached its usage limit.': 'بلغ هذا الكوبون الحد الأقصى للاستخدام.',
  'This coupon does not apply to the selected plan.': 'هذا الكوبون لا ينطبق على الباقة المختارة.',
  'This coupon does not apply to this billing period.': 'هذا الكوبون لا ينطبق على مدة الفوترة هذه.',
  'This coupon is only valid on your first subscription payment.': 'هذا الكوبون صالح فقط لأول دفعة اشتراك.',
  'The amount due is too low for this coupon.': 'المبلغ المستحق أقل من أن يُطبَّق عليه هذا الكوبون.',
  'This coupon cannot be used with this currency.': 'لا يمكن استخدام هذا الكوبون بهذه العملة.',
  'A bank or InstaPay payment is still under review. You can pay by card once it is confirmed.':
      'لا تزال دفعة بنكية أو عبر إنستاباي قيد المراجعة. يمكنك الدفع بالبطاقة بعد تأكيدها.',
  'A payment for your subscription is still being processed. Please wait for it to finish.':
      'لا تزال دفعة لاشتراكك قيد المعالجة. يرجى الانتظار حتى تكتمل.',
  'Your unused credit covers this plan — nothing to pay by card.': 'رصيدك غير المستخدم يغطي هذه الباقة — لا يوجد مبلغ للدفع بالبطاقة.',
  'Online payments are not available right now.': 'المدفوعات الإلكترونية غير متاحة حاليًا.',
  'This plan cannot be purchased online right now.': 'لا يمكن شراء هذه الباقة إلكترونيًا حاليًا.',
  'We could not find this payment.': 'تعذّر العثور على هذا الدفع.',
  'Your session expired. Please sign in again.': 'انتهت جلستك. يرجى تسجيل الدخول مرة أخرى.',
  'Could not reach the payment service. Check your connection and try again.':
      'تعذّر الوصول إلى خدمة الدفع. تحقق من اتصالك وحاول مرة أخرى.',
  'The payment service is busy. Please try again in a moment.': 'خدمة الدفع مشغولة. يرجى المحاولة بعد قليل.',
  'Something went wrong with the payment service. Please try again.': 'حدث خطأ في خدمة الدفع. يرجى المحاولة مرة أخرى.',
  'REVLINE': 'REVLINE',
  // Yearly subscriptions
  '/ year': '/ سنويًا',
  'Billed yearly — 12 months of access. Your plan activates as soon as XPay confirms the payment — no manual review.':
      'تُحتسب سنويًا — وصول لمدة 12 شهرًا. تُفعَّل باقتك فور تأكيد XPay للدفع — دون مراجعة يدوية.',
  'Secure online payment via XPay · monthly or yearly': 'دفع إلكتروني آمن عبر XPay · شهريًا أو سنويًا',
  'Billed yearly · 12 months': 'فوترة سنوية · 12 شهرًا',
  'Subscription period': 'مدة الاشتراك',
  '12 months': '12 شهرًا',
};

const Map<String, String> kArBillingPatterns = {
  'Pay {0}': 'ادفع {0}',
  '{0} · Monthly': '{0} · شهريًا',
  'Coupon {0}': 'الكوبون {0}',
  '− {0}': '− {0}',
  'Coupon applied · you save {0}': 'تم تطبيق الكوبون · وفّرت {0}',
  'Selected: {0}': 'المختارة: {0}',
  'Congratulations, {0}': 'تهانينا، {0}',
  'Welcome to {0}. Your subscription is active and every feature of your plan is ready to use.':
      'مرحبًا بك في {0}. اشتراكك مفعّل وجميع مزايا باقتك جاهزة للاستخدام.',
  'Saved {0} · {1}': 'وفّرت {0} · {1}',
  'Saved {0}': 'وفّرت {0}',
  'Monthly · {0}': 'شهريًا · {0}',
  '{0} · Yearly': '{0} · سنويًا',
  'Yearly · {0}': 'سنويًا · {0}',
};
