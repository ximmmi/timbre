import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app_metadata.dart';

/// Lifecycle phase of an in-app GitHub Releases update check/download.
enum UpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  downloaded,
  applying,
  error,
}

/// Downloadable binary asset attached to a GitHub Release.
@immutable
class ReleaseAssetInfo {
  const ReleaseAssetInfo({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
    this.contentType = 'application/octet-stream',
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;
  final String contentType;

  factory ReleaseAssetInfo.fromGitHubJson(Map<String, dynamic> json) {
    return ReleaseAssetInfo(
      name: (json['name'] ?? '').toString(),
      downloadUrl: (json['browser_download_url'] ?? '').toString(),
      sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
      contentType: (json['content_type'] ?? 'application/octet-stream').toString(),
    );
  }
}

/// Parsed metadata from GitHub `/releases/latest`.
@immutable
class ReleaseInfo {
  const ReleaseInfo({
    required this.tagName,
    required this.version,
    required this.name,
    required this.body,
    required this.htmlUrl,
    required this.assets,
    this.publishedAt,
    this.recommendedAsset,
  });

  final String tagName;
  final String version;
  final String name;
  final String body;
  final String htmlUrl;
  final DateTime? publishedAt;
  final List<ReleaseAssetInfo> assets;
  final ReleaseAssetInfo? recommendedAsset;

  factory ReleaseInfo.fromGitHubJson(
    Map<String, dynamic> json, {
    bool? isWindowsOverride,
    bool? isMacOsOverride,
  }) {
    final tag = (json['tag_name'] ?? '').toString().trim();
    final cleanVersion = UpdateService.normalizeVersion(tag);
    final rawAssets = (json['assets'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ReleaseAssetInfo.fromGitHubJson)
        .where((a) => a.name.isNotEmpty && a.downloadUrl.startsWith('https://'))
        .toList(growable: false);

    final selected = UpdateService.selectAssetForPlatform(
      rawAssets,
      isWindowsOverride: isWindowsOverride,
      isMacOsOverride: isMacOsOverride,
    );

    return ReleaseInfo(
      tagName: tag.isEmpty ? 'v$cleanVersion' : tag,
      version: cleanVersion,
      name: (json['name'] ?? tag).toString().trim(),
      body: (json['body'] ?? '').toString().trim(),
      htmlUrl: (json['html_url'] ?? AppMetadata.releasesUrl).toString().trim(),
      publishedAt: DateTime.tryParse((json['published_at'] ?? '').toString()),
      assets: rawAssets,
      recommendedAsset: selected,
    );
  }
}

/// Reactive update status exposed by `AppController.updateState`.
@immutable
class UpdateState {
  const UpdateState({
    this.phase = UpdatePhase.idle,
    this.currentVersion = AppMetadata.version,
    this.latestRelease,
    this.downloadProgress = 0.0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.downloadedFilePath,
    this.errorMessage,
    this.checkedAt,
    this.dismissedTag,
  });

  final UpdatePhase phase;
  final String currentVersion;
  final ReleaseInfo? latestRelease;
  final double downloadProgress;
  final int receivedBytes;
  final int totalBytes;
  final String? downloadedFilePath;
  final String? errorMessage;
  final DateTime? checkedAt;
  final String? dismissedTag;

  bool get hasUpdate =>
      latestRelease != null &&
      UpdateService.compareSemVer(latestRelease!.version, currentVersion) > 0;

  bool get showBadge =>
      hasUpdate && dismissedTag != latestRelease?.tagName;

  bool get isBusy =>
      phase == UpdatePhase.checking ||
      phase == UpdatePhase.downloading ||
      phase == UpdatePhase.applying;

  UpdateState copyWith({
    UpdatePhase? phase,
    String? currentVersion,
    ReleaseInfo? latestRelease,
    bool clearRelease = false,
    double? downloadProgress,
    int? receivedBytes,
    int? totalBytes,
    String? downloadedFilePath,
    bool clearDownloadedFile = false,
    String? errorMessage,
    bool clearError = false,
    DateTime? checkedAt,
    String? dismissedTag,
  }) {
    return UpdateState(
      phase: phase ?? this.phase,
      currentVersion: currentVersion ?? this.currentVersion,
      latestRelease: clearRelease ? null : (latestRelease ?? this.latestRelease),
      downloadProgress: (downloadProgress ?? this.downloadProgress).clamp(0.0, 1.0),
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadedFilePath:
          clearDownloadedFile ? null : (downloadedFilePath ?? this.downloadedFilePath),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      checkedAt: checkedAt ?? this.checkedAt,
      dismissedTag: dismissedTag ?? this.dismissedTag,
    );
  }
}

/// Outcome of querying GitHub Releases.
@immutable
class UpdateCheckResult {
  const UpdateCheckResult({
    required this.isSuccess,
    this.hasUpdate = false,
    this.release,
    this.errorMessage,
  });

  final bool isSuccess;
  final bool hasUpdate;
  final ReleaseInfo? release;
  final String? errorMessage;
}

/// GitHub Releases auto-update client & safe cross-platform installer/link launcher.
class UpdateService {
  UpdateService({
    http.Client? client,
    this.currentVersion = AppMetadata.version,
    this.latestReleaseApiUrl = AppMetadata.latestReleaseApiUrl,
    this.requestTimeout = const Duration(seconds: 12),
    Directory? downloadDirectory,
  })  : _injectedClient = client,
        _overrideDownloadDir = downloadDirectory;

  final http.Client? _injectedClient;
  http.Client? _ownedClient;
  final String currentVersion;
  final String latestReleaseApiUrl;
  final Duration requestTimeout;
  final Directory? _overrideDownloadDir;

  bool _downloadCancelled = false;
  StreamSubscription<List<int>>? _activeDownloadSub;
  IOSink? _activeFileSink;
  Completer<String?>? _activeDownloadCompleter;
  File? _activePartFile;

  http.Client get _client => _injectedClient ?? (_ownedClient ??= http.Client());

  /// Strips optional leading `v`/`V` and build metadata (`+...`) from a version string.
  static String normalizeVersion(String raw) {
    final trimmed = raw.trim();
    final noPrefix =
        (trimmed.startsWith('v') || trimmed.startsWith('V')) ? trimmed.substring(1) : trimmed;
    final plusIdx = noPrefix.indexOf('+');
    return plusIdx >= 0 ? noPrefix.substring(0, plusIdx) : noPrefix;
  }

  /// Compares two SemVer strings (`a > b` -> `> 0`, `a == b` -> `0`, `a < b` -> `< 0`).
  /// Pre-release versions (`1.0.0-beta.1`) sort lower than final (`1.0.0`).
  static int compareSemVer(String a, String b) {
    final normA = normalizeVersion(a);
    final normB = normalizeVersion(b);

    final partsA = normA.split('-');
    final partsB = normB.split('-');

    final coreA = partsA.first.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final coreB = partsB.first.split('.').map((s) => int.tryParse(s) ?? 0).toList();

    final maxLen = coreA.length > coreB.length ? coreA.length : coreB.length;
    for (var i = 0; i < maxLen; i++) {
      final va = i < coreA.length ? coreA[i] : 0;
      final vb = i < coreB.length ? coreB[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }

    final preA = partsA.length > 1 ? partsA.sublist(1).join('-') : '';
    final preB = partsB.length > 1 ? partsB.sublist(1).join('-') : '';
    if (preA.isEmpty && preB.isEmpty) return 0;
    if (preA.isEmpty) return 1; // Final > pre-release
    if (preB.isEmpty) return -1;
    return preA.compareTo(preB);
  }

  /// Picks the best release binary asset for the current desktop OS.
  static ReleaseAssetInfo? selectAssetForPlatform(
    List<ReleaseAssetInfo> assets, {
    bool? isWindowsOverride,
    bool? isMacOsOverride,
  }) {
    if (assets.isEmpty) return null;
    final isWin = isWindowsOverride ?? (!kIsWeb && Platform.isWindows);
    final isMac = isMacOsOverride ?? (!kIsWeb && Platform.isMacOS);

    if (isWin) {
      return _firstMatch(assets, (n) => n.endsWith('.exe') && (n.contains('setup') || n.contains('win') || n.contains('x64'))) ??
          _firstMatch(assets, (n) => n.endsWith('.exe')) ??
          _firstMatch(assets, (n) => n.endsWith('.zip') && (n.contains('win') || n.contains('x64'))) ??
          _firstMatch(assets, (n) => n.endsWith('.zip') && !n.contains('mac') && !n.contains('darwin') && !n.contains('linux'));
    }

    if (isMac) {
      return _firstMatch(assets, (n) => n.endsWith('.dmg') && (n.contains('mac') || n.contains('darwin') || n.contains('osx'))) ??
          _firstMatch(assets, (n) => n.endsWith('.dmg')) ??
          _firstMatch(assets, (n) => n.endsWith('.zip') && (n.contains('mac') || n.contains('darwin') || n.contains('osx')));
    }

    return null;
  }

  static ReleaseAssetInfo? _firstMatch(
    List<ReleaseAssetInfo> assets,
    bool Function(String lowerName) test,
  ) {
    for (final a in assets) {
      if (test(a.name.toLowerCase())) return a;
    }
    return null;
  }

  /// Queries GitHub `/releases/latest`. HTTP 404 (no published releases yet) resolves cleanly as up-to-date.
  Future<UpdateCheckResult> checkLatestRelease() async {
    final uri = Uri.tryParse(latestReleaseApiUrl);
    if (uri == null || !uri.isScheme('https')) {
      return const UpdateCheckResult(isSuccess: false, errorMessage: 'Invalid release URL');
    }

    try {
      final response = await _client
          .get(
            uri,
            headers: const <String, String>{
              'Accept': 'application/vnd.github+json',
              'User-Agent': AppMetadata.userAgent,
            },
          )
          .timeout(requestTimeout);

      if (response.statusCode == 404) {
        return const UpdateCheckResult(isSuccess: true, hasUpdate: false);
      }

      if (response.statusCode != 200) {
        return UpdateCheckResult(
          isSuccess: false,
          errorMessage: 'HTTP ${response.statusCode}',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const UpdateCheckResult(
          isSuccess: false,
          errorMessage: 'Unexpected release payload',
        );
      }

      final release = ReleaseInfo.fromGitHubJson(decoded);
      if (release.version.isEmpty) {
        return const UpdateCheckResult(isSuccess: true, hasUpdate: false);
      }

      final newer = compareSemVer(release.version, currentVersion) > 0;
      return UpdateCheckResult(
        isSuccess: true,
        hasUpdate: newer,
        release: release,
      );
    } on TimeoutException {
      return const UpdateCheckResult(isSuccess: false, errorMessage: 'Request timed out');
    } catch (e) {
      return UpdateCheckResult(isSuccess: false, errorMessage: e.toString());
    }
  }

  /// Streams [asset] to a local temporary file while reporting progress, supporting [cancelDownload].
  Future<String?> downloadAsset(
    ReleaseAssetInfo asset, {
    required void Function(int receivedBytes, int totalBytes) onProgress,
  }) async {
    final uri = Uri.tryParse(asset.downloadUrl);
    if (uri == null || !uri.isScheme('https')) {
      throw ArgumentError('Only HTTPS release download URLs are allowed');
    }

    _downloadCancelled = false;
    final dir = await _ensureDownloadDir();
    final safeName = asset.name.replaceAll(RegExp(r'[^A-Za-z0-9._\-]'), '_');
    final finalPath = p.join(dir.path, safeName);
    final partFile = File('$finalPath.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final request = http.Request('GET', uri)
      ..headers['User-Agent'] = AppMetadata.userAgent
      ..headers['Accept'] = 'application/octet-stream';

    final response = await _client.send(request).timeout(const Duration(seconds: 30));
    if (_downloadCancelled) {
      await response.stream.listen((_) {}).cancel();
      return null;
    }
    if (response.statusCode != 200) {
      throw HttpException('Download failed with HTTP ${response.statusCode}');
    }

    final total = response.contentLength ?? asset.sizeBytes;
    var received = 0;
    final sink = partFile.openWrite();
    final completer = Completer<String?>();
    _activeFileSink = sink;
    _activePartFile = partFile;
    _activeDownloadCompleter = completer;

    _activeDownloadSub = response.stream.listen(
      (chunk) {
        if (_downloadCancelled) return;
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, total);
      },
      onError: (Object err) async {
        await _cleanupActiveDownload(deletePart: partFile);
        if (!completer.isCompleted) {
          completer.completeError(err);
        }
      },
      onDone: () async {
        try {
          await sink.flush();
          await sink.close();
          _activeFileSink = null;
          _activeDownloadSub = null;
          _activePartFile = null;
          _activeDownloadCompleter = null;
          if (_downloadCancelled) {
            if (await partFile.exists()) await partFile.delete();
            if (!completer.isCompleted) completer.complete(null);
            return;
          }
          final target = File(finalPath);
          if (await target.exists()) await target.delete();
          await partFile.rename(finalPath);
          if (!completer.isCompleted) completer.complete(finalPath);
        } catch (err) {
          if (await partFile.exists()) {
            try {
              await partFile.delete();
            } catch (_) {}
          }
          if (!completer.isCompleted) completer.completeError(err);
        }
      },
      cancelOnError: true,
    );

    return completer.future;
  }

  Future<void> cancelDownload() async {
    _downloadCancelled = true;
    final completer = _activeDownloadCompleter;
    final partFile = _activePartFile;
    await _cleanupActiveDownload(deletePart: partFile);
    if (completer != null && !completer.isCompleted) {
      completer.complete(null);
    }
  }

  Future<void> _cleanupActiveDownload({File? deletePart}) async {
    final sub = _activeDownloadSub;
    final sink = _activeFileSink;
    _activeDownloadSub = null;
    _activeFileSink = null;
    _activeDownloadCompleter = null;
    _activePartFile = null;
    await sub?.cancel();
    try {
      await sink?.close();
    } catch (_) {}
    if (deletePart != null && await deletePart.exists()) {
      try {
        await deletePart.delete();
      } catch (_) {}
    }
  }

  /// Launches the downloaded update package (Windows `.exe` Inno Setup installer,
  /// portable Windows `.zip` fallback, or macOS `.dmg`/`.zip` open).
  Future<bool> applyDownloadedUpdate({
    required String filePath,
    required Future<void> Function() onBeforeExit,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) return false;
    final lower = filePath.toLowerCase();

    if (!kIsWeb && Platform.isWindows) {
      if (lower.endsWith('.exe')) {
        await Process.start(
          file.path,
          const <String>['/CLOSEAPPLICATIONS'],
          mode: ProcessStartMode.detached,
        );
        await onBeforeExit();
        return true;
      }
      if (lower.endsWith('.zip')) {
        return _applyWindowsPortableZip(
          zipPath: file.path,
          onBeforeExit: onBeforeExit,
        );
      }
      return false;
    }

    if (!kIsWeb && Platform.isMacOS) {
      await Process.start('open', <String>[file.path], mode: ProcessStartMode.detached);
      return true;
    }

    return false;
  }

  Future<bool> _applyWindowsPortableZip({
    required String zipPath,
    required Future<void> Function() onBeforeExit,
  }) async {
    final exePath = Platform.resolvedExecutable;
    final installDir = p.dirname(exePath);
    final exeName = p.basename(exePath);
    final updateRoot = await _ensureDownloadDir();
    final stagingDir = p.join(updateRoot.path, 'staging_${DateTime.now().millisecondsSinceEpoch}');
    final scriptFile = File(p.join(updateRoot.path, 'timbre_apply_update.ps1'));

    const scriptContent = r'''
param(
  [Parameter(Mandatory = $true)][int]$AppPid,
  [Parameter(Mandatory = $true)][string]$ZipPath,
  [Parameter(Mandatory = $true)][string]$StagingDir,
  [Parameter(Mandatory = $true)][string]$InstallDir,
  [Parameter(Mandatory = $true)][string]$ExeName
)

$ErrorActionPreference = 'Stop'

# Wait for the running Timbre process to exit cleanly (up to 15s)
for ($i = 0; $i -lt 60; $i++) {
  if (-not (Get-Process -Id $AppPid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 250
}
Start-Sleep -Milliseconds 300

if (Test-Path -LiteralPath $StagingDir) {
  Remove-Item -LiteralPath $StagingDir -Recurse -Force -ErrorAction SilentlyContinue
}
Expand-Archive -LiteralPath $ZipPath -DestinationPath $StagingDir -Force

# Locate the extracted directory containing the new executable
$foundExe = Get-ChildItem -LiteralPath $StagingDir -Filter $ExeName -Recurse -File | Select-Object -First 1
if (-not $foundExe) {
  $foundExe = Get-ChildItem -LiteralPath $StagingDir -Filter '*.exe' -Recurse -File | Select-Object -First 1
}
if (-not $foundExe) {
  exit 1
}

$sourceDir = $foundExe.DirectoryName
Get-ChildItem -LiteralPath $sourceDir | Copy-Item -Destination $InstallDir -Recurse -Force

$targetExe = Join-Path $InstallDir $foundExe.Name
if (Test-Path -LiteralPath $targetExe) {
  Start-Process -FilePath $targetExe -WorkingDirectory $InstallDir
}

Remove-Item -LiteralPath $StagingDir -Recurse -Force -ErrorAction SilentlyContinue
''';

    await scriptFile.writeAsString(scriptContent, flush: true);

    await Process.start(
      'powershell.exe',
      <String>[
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        scriptFile.path,
        '-AppPid',
        '$pid',
        '-ZipPath',
        zipPath,
        '-StagingDir',
        stagingDir,
        '-InstallDir',
        installDir,
        '-ExeName',
        exeName,
      ],
      mode: ProcessStartMode.detached,
    );

    await onBeforeExit();
    return true;
  }

  Future<Directory> _ensureDownloadDir() async {
    if (_overrideDownloadDir != null) {
      if (!await _overrideDownloadDir.exists()) {
        await _overrideDownloadDir.create(recursive: true);
      }
      return _overrideDownloadDir;
    }
    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, 'timbre_updates'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Opens a validated `https://` URL in the OS default browser without invoking a shell.
  static Future<bool> openExternalUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return false;
    }
    if (kIsWeb) return false;
    try {
      if (Platform.isWindows) {
        await Process.start(
          'explorer.exe',
          <String>[uri.toString()],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start(
          'open',
          <String>[uri.toString()],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      if (Platform.isLinux) {
        await Process.start(
          'xdg-open',
          <String>[uri.toString()],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
    } catch (e) {
      debugPrint('UpdateService.openExternalUrl failed: $e');
    }
    return false;
  }

  void dispose() {
    unawaited(cancelDownload());
    _ownedClient?.close();
    _ownedClient = null;
  }
}
