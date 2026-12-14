/// Only rewrite the two Sonar origins. A subscription token must never
/// be forwarded from an unrelated provider.
abstract final class SonarEndpoint {
  static const legacy = '104-238-29-89.sslip.io';
  static const current = '31-77-240-8.sslip.io';
  static const refresh = Duration(minutes: 10);

  static bool owns(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.port == 443 &&
        uri.userInfo.isEmpty &&
        (uri.host == current || uri.host == legacy);
  }

  static String resolve(String url) {
    if (!owns(url)) return url;
    return Uri.parse(url).replace(host: current).toString();
  }

  static bool needsMigration(String url) => owns(url) && Uri.parse(url).host == legacy;

  static Duration? interval(String url, Duration? saved, {required bool disabled, int? overrideHours}) {
    if (disabled) return null;
    if ((overrideHours ?? 0) > 0) return Duration(hours: overrideHours!);
    return owns(url) ? refresh : saved;
  }
}
