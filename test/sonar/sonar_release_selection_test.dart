import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/sonar/sonar_release_selection.dart';

Map<String, dynamic> release(String tag, List<String> assets, {bool draft = false, bool prerelease = false}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': prerelease,
  'html_url': 'https://github.com/example/sonar/releases/tag/$tag',
  'published_at': '2026-11-23T12:00:00Z',
  'assets': [
    for (final name in assets)
      {
        'name': name,
        'size': 42,
        'state': 'uploaded',
        'digest': 'sha256:${'a' * 64}',
        'browser_download_url': 'https://github.com/example/sonar/releases/download/$tag/$name',
      },
  ],
};

void main() {
  const apk = 'Sonar-Android-arm64.apk';
  const exe = 'Sonar-Windows-Setup-x64.exe';
  test('Android finds its newest release behind a Windows-only latest release', () async {
    final requests = <String>[];
    final result = await findSonarRelease(
      assetName: apk,
      fetch: (path) async {
        requests.add(path);
        return path == '/releases/latest'
            ? release('sonar-v1.4.1', [exe])
            : [
                release('sonar-v1.4.1', [exe]),
                release('sonar-v1.4.0', [apk, exe]),
              ];
      },
    );
    expect(result?['tag_name'], 'sonar-v1.4.0');
    expect(requests, ['/releases/latest', '/releases?per_page=30&page=1']);
  });
  test('compatible latest needs no history request', () async {
    final result = await findSonarRelease(
      assetName: exe,
      fetch: (path) async {
        expect(path, '/releases/latest');
        return release('sonar-v1.4.1', [exe]);
      },
    );
    expect(result?['tag_name'], 'sonar-v1.4.1');
  });
  test('Android accepts a universal APK when the latest release has no ABI-specific APK', () async {
    final result = await findSonarRelease(
      assetName: apk,
      fetch: (path) async {
        if (path == '/releases/latest') return release('sonar-v1.5.0', ['Sonar-Android-universal.apk']);
        return [release('sonar-v1.4.0', [apk])];
      },
    );
    expect(result?['tag_name'], 'sonar-v1.5.0');
  });
  test('ignores draft, prerelease and malformed tags and chooses highest version', () async {
    final result = await findSonarRelease(
      assetName: apk,
      fetch: (path) async => path == '/releases/latest'
          ? release('sonar-v2.0.0', [exe])
          : [
              release('sonar-v9.0.0', [apk], draft: true),
              release('sonar-v8.0.0', [apk], prerelease: true),
              release('sonar-v7.0.0-beta.1', [apk]),
              release('draft', [apk]),
              release('sonar-v1.3.2', [apk]),
              release('sonar-v1.4.0', [apk]),
            ],
    );
    expect(result?['tag_name'], 'sonar-v1.4.0');
  });
  test('bounds history to 90 releases and finds releases on later pages', () async {
    final requests = <String>[];
    final result = await findSonarRelease(
      assetName: apk,
      fetch: (path) async {
        requests.add(path);
        if (path == '/releases/latest') return release('sonar-v2.0.0', [exe]);
        return [
          if (path.endsWith('page=3')) release('sonar-v1.4.0', [apk]),
          ...List.generate(path.endsWith('page=3') ? 29 : 30, (_) => release('sonar-v1.3.0', [exe])),
        ];
      },
    );
    expect(result?['tag_name'], 'sonar-v1.4.0');
    expect(requests, [
      '/releases/latest',
      '/releases?per_page=30&page=1',
      '/releases?per_page=30&page=2',
      '/releases?per_page=30&page=3',
    ]);
  });
  test('returns no release when the requested platform has no stable asset', () async {
    final result = await findSonarRelease(
      assetName: apk,
      fetch: (path) async => path == '/releases/latest' ? release('sonar-v2.0.0', [exe]) : [],
    );
    expect(result, isNull);
  });
  test('propagates failed history request so the updater retries another route', () async {
    await expectLater(
      findSonarRelease(
        assetName: apk,
        fetch: (path) async {
          if (path == '/releases/latest') return release('sonar-v2.0.0', [exe]);
          throw const FormatException('offline');
        },
      ),
      throwsFormatException,
    );
  });
}
