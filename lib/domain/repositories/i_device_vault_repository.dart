import '../../core/result/result.dart';
import '../entities/local_scene.dart';
import '../entities/switch_device.dart';

abstract interface class IDeviceVaultRepository {
  Future<Result<List<SwitchDevice>>> loadSavedSwitches();
  Future<Result<void>> upsertSwitch(SwitchDevice device);
  Future<Result<void>> removeSwitch(String deviceId);

  Future<Result<List<LocalScene>>> loadSavedScenes();
  Future<Result<void>> saveScenes(List<LocalScene> scenes);

  /// Borra TODO el vault local (equipos + escenas) — incluidas las claves
  /// sensibles `deviceKey`/`selfApiKey`. Se invoca al cerrar sesión para que la
  /// siguiente cuenta en el mismo teléfono no herede los equipos de la anterior.
  Future<Result<void>> wipeAll();
}
