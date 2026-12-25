import 'dart:io';

import 'package:pocketfolio/updates/app_version.dart';

/// Fails unless `pubspec.yaml` has a higher version and build number than the older `pubspec.yaml` given to it.
void main(List<String> arguments) {
  AppVersion read(String path) => AppVersion.fromPubspec(File(path).readAsStringSync());
  final before = read(arguments.single), now = read('pubspec.yaml');
  if (now > before && now.build > before.build) {
    stdout.writeln('Version $before is raised to $now.');
    return;
  }
  stderr.writeln('Raise both parts of "version" in pubspec.yaml above $before. It is $now.');
  exitCode = 1;
}
