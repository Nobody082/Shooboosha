import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../domain/entities/connection_config.dart';
import '../../domain/repositories/settings_repository.dart';

class SharedPrefsSettingsRepository implements SettingsRepository {
  SharedPrefsSettingsRepository(this._prefs);

  final SharedPreferences _prefs;

  @override
  Future<ConnectionConfig> loadConnectionConfig() async {
    final btName =
        _prefs.getString(AppConstants.prefKeyBtName) ??
        AppConstants.defaultBluetoothName;
    final btAddress = _prefs.getString(AppConstants.prefKeyBtAddress) ?? '';
    final useMock =
        _prefs.getBool(AppConstants.prefKeyBtMockMode) ??
        _prefs.getBool(AppConstants.prefKeyMockMode) ??
        false;

    final ip =
        _prefs.getString(AppConstants.prefKeyIp) ?? AppConstants.defaultIp;
    final port =
        _prefs.getInt(AppConstants.prefKeyPort) ?? AppConstants.defaultPort;

    return ConnectionConfig(
      deviceName: btName,
      deviceAddress: btAddress,
      useMockMode: useMock,
      ip: ip,
      port: port,
    );
  }

  @override
  Future<void> saveConnectionConfig(ConnectionConfig config) async {
    await Future.wait([
      _prefs.setString(AppConstants.prefKeyBtName, config.deviceName.trim()),
      _prefs.setString(
        AppConstants.prefKeyBtAddress,
        config.deviceAddress.trim().toUpperCase(),
      ),
      _prefs.setBool(AppConstants.prefKeyBtMockMode, config.useMockMode),
      _prefs.setString(AppConstants.prefKeyIp, config.ip.trim()),
      _prefs.setInt(AppConstants.prefKeyPort, config.port),
    ]);
  }
}
