/// Single source of truth for Timbre application metadata, repository links,
/// versioning, licensing, and legal notices.
class AppMetadata {
  AppMetadata._();

  static const String appName = 'Timbre';
  static const String packageName = 'timbre';
  static const String version = '1.0.0';
  static const String versionTag = 'v$version';
  static const String author = 'Ming';
  static const String copyrightYear = '2026';
  static const String licenseName = 'MIT License';

  static const String githubOwner = 'ximmmi';
  static const String githubRepo = 'timbre';
  static const String repositoryUrl = 'https://github.com/$githubOwner/$githubRepo';
  static const String releasesUrl = '$repositoryUrl/releases';
  static const String issuesUrl = '$repositoryUrl/issues';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';

  static const String userAgent = '$appName/$version (+$repositoryUrl)';

  static const String taglineZh = '跨平台漫步者桌面蓝牙音箱控制端';
  static const String taglineEn = 'Cross-platform desktop BLE controller for Edifier speakers';

  static const String disclaimerZh =
      'Timbre 是独立的第三方开源项目（MIT 许可），与漫步者（Edifier）官方无任何隶属、赞助或授权关系。'
      'Bluetooth®、LDAC™ 与 Hi-Res Audio™ 商标归各自权利人所有。'
      '本应用仅通过本地 BLE 进行常规音频参数控制，不涉及固件刷写与云端数据采集。';

  static const String disclaimerEn =
      'Timbre is an independent third-party open-source project (MIT License) and is not affiliated with, '
      'endorsed by, or sponsored by Edifier. Bluetooth®, LDAC™, and Hi-Res Audio™ trademarks belong to '
      'their respective owners. Timbre performs local BLE audio control only without firmware flashing or telemetry.';
}
