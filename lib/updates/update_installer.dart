import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('pocketfolio/updates');

/// The name that `update.json` uses for the kind of build that is running, or null if it has no updates.
/// The running kind is used, not the phone's best one, because Android does not install one over the other.
String? currentUpdateTarget() => switch (Abi.current()) {
  Abi.androidArm64 => 'android-arm64-v8a',
  Abi.androidArm => 'android-armeabi-v7a',
  Abi.windowsX64 => 'windows-x64',
  _ => null,
};

/// Starts installing [file]. On Windows the app closes, and the installer opens it again.
Future<void> installUpdate(File file) async {
  if (Platform.isAndroid) {
    await _channel.invokeMethod<void>('install', file.path);
    return;
  }
  await Process.start(file.path, const ['/SILENT', '/SP-', '/NORESTART'], mode: ProcessStartMode.detached);
  exit(0);
}
