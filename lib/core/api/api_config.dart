class ApiConfig {
  /// Backend address. Defaults to the live server on Render, so web, phones
  /// and APKs work from anywhere.
  ///
  /// To use a backend running on this computer instead, build with e.g.
  ///   flutter run --dart-define=API_BASE_URL=http://localhost:8000/api/v1
  /// (Android emulator: http://10.0.2.2:8000/api/v1)
  static const baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://meetmyproduct-api.onrender.com/api/v1',
  );
}
