class AppConstants {
  AppConstants._();

  static const String appTitle = 'Shooboosha FireBot';

  // Exact Wi-Fi SoftAP & HTTP Server settings from ESP-01 sketch
  static const String robotWifiSsid = 'Robot_Cuu_Hoa';
  static const String robotWifiPass = '12345678';
  static const String defaultIp = '192.168.4.1';
  static const int defaultPort = 80;

  // HTTP & Polling timings matched to ESP8266WebServer(80) + SoftwareSerial(9600)
  static const Duration connectTimeout = Duration(milliseconds: 3500);
  static const Duration commandTimeout = Duration(milliseconds: 2000);
  static const Duration statusPollInterval = Duration(milliseconds: 800);
  static const int maxConsecutivePollFailures = 3;

  // Control throttling & deadzones
  static const Duration servoThrottleInterval = Duration(milliseconds: 70);
  static const double joystickDeadzone = 0.28;

  static const int defaultNozzleAngle = 90;
  static const int minNozzleAngle = 0;
  static const int maxNozzleAngle = 180;

  // SharedPreferences keys (v2 ensures old 8888 port doesn't override new port 80 default)
  static const String prefKeyIp = 'esp01_http_ip_v2';
  static const String prefKeyPort = 'esp01_http_port_v2';
  static const String prefKeyMockMode = 'esp01_http_mock_v2';
}
