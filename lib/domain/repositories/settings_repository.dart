import '../entities/connection_config.dart';

abstract interface class SettingsRepository {
  Future<ConnectionConfig> loadConnectionConfig();

  Future<void> saveConnectionConfig(ConnectionConfig config);
}
