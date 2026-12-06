// lib/core/router/registration_flow.dart
//
// Kayıt sırasında Firebase kullanıcıyı hemen oturum açmış sayar; router normalde
// /register'dan panele yönlendirir. "Deneme başladı" ekranı gösterilirken bu
// yönlendirmeyi beklemeye almak için kullanılan basit bayrak.
abstract final class RegistrationFlow {
  static bool pending = false;
}
