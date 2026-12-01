import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import '../platform/native_channel.dart';

enum AppPermissionResult { granted, denied, permanentlyDenied }

final permissionServiceProvider = Provider<PermissionService>((ref) {
  return PermissionService(ref.watch(nativeChannelProvider));
});

/// Handles Android runtime permission checks and just-in-time requests
/// with Android version awareness (e.g., NEARBY_WIFI_DEVICES on API 33+).
class PermissionService {
  PermissionService(this._native);

  final NativeChannelService _native;

  Future<AppPermissionResult> requestWifiPermissions() async {
    final sdk = await _native.getSdkInt();
    final locationStatus = await Permission.locationWhenInUse.request();
    if (sdk >= 33) {
      final nearbyStatus = await Permission.nearbyWifiDevices.request();
      if (nearbyStatus.isPermanentlyDenied || locationStatus.isPermanentlyDenied) {
        return AppPermissionResult.permanentlyDenied;
      }
      if (nearbyStatus.isGranted && locationStatus.isGranted) {
        return AppPermissionResult.granted;
      }
      return AppPermissionResult.denied;
    }
    if (locationStatus.isPermanentlyDenied) return AppPermissionResult.permanentlyDenied;
    return locationStatus.isGranted ? AppPermissionResult.granted : AppPermissionResult.denied;
  }

  Future<AppPermissionResult> requestPhoneStatePermission() async {
    final status = await Permission.phone.request();
    if (status.isPermanentlyDenied) return AppPermissionResult.permanentlyDenied;
    return status.isGranted ? AppPermissionResult.granted : AppPermissionResult.denied;
  }

  Future<AppPermissionResult> requestLocationPermission() async {
    final status = await Permission.locationWhenInUse.request();
    if (status.isPermanentlyDenied) return AppPermissionResult.permanentlyDenied;
    return status.isGranted ? AppPermissionResult.granted : AppPermissionResult.denied;
  }

  Future<bool> hasWifiPermissions() async {
    final sdk = await _native.getSdkInt();
    final loc = await Permission.locationWhenInUse.isGranted;
    if (sdk >= 33) {
      return loc && await Permission.nearbyWifiDevices.isGranted;
    }
    return loc;
  }

  Future<bool> hasPhoneStatePermission() => Permission.phone.isGranted;

  Future<bool> openSystemSettings() => openAppSettings();
}
