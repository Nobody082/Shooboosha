class AppConstants {
  AppConstants._();

  static const String appTitle = 'Shooboosha FireBot';

  // Bluetooth Classic SPP (HC-06 <-> Arduino Uno RoverKit 9600 baud 8N1)
  static const String defaultBluetoothName = 'HC-06';
  static const String defaultBluetoothPin = '1234';
  static const String bluetoothSppUuid = '00001101-0000-1000-8000-00805F9B34FB';
  static const int bluetoothBaudRate = 9600;

  static const Duration bluetoothConnectTimeout = Duration(seconds: 15);
  static const Duration bluetoothAutoResolveScanTimeout = Duration(seconds: 8);
  static const Duration bluetoothHeartbeatInterval = Duration(
    milliseconds: 450,
  );
  static const Duration serialPartialLineFlushDelay = Duration(
    milliseconds: 140,
  );
  static const int maxSerialLogLines = 12;

  // Arduino Uno R3 sensor thresholds (synced with uno_r3_robot.ino)
  static const int flameThreshold = 450; // < 450 => fire detected
  static const int smokeThreshold = 550; // > 550 => smoke detected
  static const int safeDistanceCm = 25; // <= 25cm => obstacle detected
  static const int maxValidDistanceCm = 400;

  // Legacy Wi-Fi SoftAP & HTTP Server settings (retained for HTTP transport compatibility)
  static const String robotWifiSsid = 'Robot_Cuu_Hoa';
  static const String robotWifiPass = '12345678';
  static const String defaultIp = '192.168.4.1';
  static const int defaultPort = 80;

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

  // SharedPreferences keys for Bluetooth HC-06 configuration
  static const String prefKeyBtAddress = 'hc06_bt_address_v1';
  static const String prefKeyBtName = 'hc06_bt_name_v1';
  static const String prefKeyBtMockMode = 'hc06_bt_mock_v1';

  // Legacy SharedPreferences keys
  static const String prefKeyIp = 'esp01_http_ip_v2';
  static const String prefKeyPort = 'esp01_http_port_v2';
  static const String prefKeyMockMode = 'esp01_http_mock_v2';
}
