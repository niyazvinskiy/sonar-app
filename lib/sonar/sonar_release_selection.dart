import 'package:version/version.dart';

Map<String, dynamic>? sonarReleaseAsset(Map<dynamic, dynamic> release, String assetName) {
  final assets = release['assets'];
  if (assets is! List) return null;
  final names = [assetName, if (assetName.startsWith('Sonar-Android-')) 'Sonar-Android-universal.apk'];
  for (final name in names) {
    for (final asset in assets) {
      if (asset is Map && asset['name'] == name) return asset.cast<String, dynamic>();
    }
  }
  return null;
}

/// GitHub's latest endpoint can point to a release for a different platform.
Future<Map<String, dynamic>?> findSonarRelease({
  required String assetName,
  required Future<dynamic> Function(String path) fetch,
}) async {
  Map<String, dynamic>? compatible(dynamic value) {
    if (value is! Map || value['draft'] == true || value['prerelease'] == true) return null;
    final tag = value['tag_name'];
    if (tag is! String || !RegExp(r'^(sonar-)?v?\d+\.\d+\.\d+(\+\d+)?$').hasMatch(tag)) return null;
    if (sonarReleaseAsset(value, assetName) == null) return null;
    return value.cast<String, dynamic>();
  }

  final latest = compatible(await fetch('/releases/latest'));
  if (latest != null) return latest;
  Map<String, dynamic>? best;
  Version? bestVersion;
  // Bounded history covers releases split by platform without an endless scan.
  for (var page = 1; page <= 3; page++) {
    final response = await fetch('/releases?per_page=30&page=$page');
    if (response is! List) throw const FormatException('GitHub не вернул список выпусков');
    for (final item in response) {
      final candidate = compatible(item);
      if (candidate == null) continue;
      final version = Version.parse((candidate['tag_name'] as String).replaceFirst(RegExp('^(sonar-)?v?'), ''));
      if (bestVersion == null || version > bestVersion) {
        best = candidate;
        bestVersion = version;
      }
    }
    if (response.length < 30) break;
  }
  return best;
}
