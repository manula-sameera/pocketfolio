/// A version as written in `pubspec.yaml`, such as `0.1.2+3`. The build number after the plus sign is for Android.
class AppVersion implements Comparable<AppVersion> {
  const AppVersion(this.major, this.minor, this.patch, [this.build = 0]);

  factory AppVersion.parse(String text) {
    final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?$').firstMatch(text);
    if (match == null) throw FormatException('Not a version', text);
    int part(int group) => int.parse(match[group] ?? '0');
    return AppVersion(part(1), part(2), part(3), part(4));
  }

  factory AppVersion.fromPubspec(String pubspec) {
    final line = RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec);
    return AppVersion.parse(line?[1] ?? '');
  }

  final int major, minor, patch, build;

  /// The version without its build number, as shown to the user.
  String get name => '$major.$minor.$patch';

  /// Compares what the user sees. The build number does not count.
  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  bool operator >(AppVersion other) => compareTo(other) > 0;

  @override
  String toString() => '$name+$build';
}
