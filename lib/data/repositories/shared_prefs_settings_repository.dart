import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../domain/entities/connection_config.dart';
import '../../domain/repositories/settings_repository.dart';

class SharedPrefsSettingsRepository implements SettingsRepository {
  SharedPrefsSettingsRepository(this._prefs);

  final SharedPreferences _prefs;

  @override
  Future<ConnectionConfig> loadConnectionConfig() async {
    final ip = _prefs.getString(AppConstants.prefKeyIp) ?? AppConstants.defaultIp;
    final port =
        _prefs.getInt(AppConstants.prefKeyPort) ?? AppConstants.defaultPort;
    final useMock = _prefs.getBool(AppConstants.prefKeyMockMode) ?? false;

    return ConnectionConfig(
      ip: ip,
      port: port,
      useMockMode: useMock,
    );
  }

  @override
  Future<void> saveConnectionConfig(ConnectionConfig config) async {
    await Future.wait([
      _prefs.setString(AppConstants.prefKeyIp, config.ip.trim()),
      _prefs.setInt(AppConstants.prefKeyPort, config.port),
      _prefs.setBool(AppConstants.prefKeyMockMode, config.useMockMode),
    ]);
  }
}
