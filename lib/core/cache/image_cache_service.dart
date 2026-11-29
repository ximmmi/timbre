import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app_metadata.dart';

/// Disk-backed + in-memory LRU image cache for on-demand official Edifier speaker photos.
class ImageCacheService {
  ImageCacheService({
    http.Client? client,
    Directory? cacheDirectory,
    this.maxMemoryEntries = 48,
    this.requestTimeout = const Duration(seconds: 10),
  })  : _injectedClient = client,
        _overrideDirectory = cacheDirectory;

  final http.Client? _injectedClient;
  http.Client? _ownedClient;
  final Directory? _overrideDirectory;
  final int maxMemoryEntries;
  final Duration requestTimeout;

  http.Client get _client => _injectedClient ?? (_ownedClient ??= http.Client());

  final LinkedHashMap<String, Uint8List> _memoryCache =
      LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List?>> _inFlight = <String, Future<Uint8List?>>{};
  Directory? _resolvedDir;

  Future<Directory?> _ensureCacheDir() async {
    if (_resolvedDir != null) return _resolvedDir;
    if (_overrideDirectory != null) {
      if (!await _overrideDirectory.exists()) {
        await _overrideDirectory.create(recursive: true);
      }
      _resolvedDir = _overrideDirectory;
      return _resolvedDir;
    }
    try {
      final supportDir = await getApplicationSupportDirectory();
      final dir = Directory(p.join(supportDir.path, 'image_cache'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _resolvedDir = dir;
      return dir;
    } catch (_) {
      // Gracefully fall back to in-memory cache in headless/widget-test environments.
      return null;
    }
  }

  /// Synchronously returns cached bytes if already resident in memory.
  Uint8List? peekMemory(String? url) {
    if (url == null || url.isEmpty) return null;
    final bytes = _memoryCache.remove(url);
    if (bytes != null) {
      _memoryCache[url] = bytes;
    }
    return bytes;
  }

  /// Fetches image bytes from memory -> local disk -> HTTP (with 1 automatic retry).
  Future<Uint8List?> getImageBytes(String? url) {
    if (url == null || url.trim().isEmpty) {
      return Future<Uint8List?>.value(null);
    }
    final cleanUrl = url.trim();
    final cached = peekMemory(cleanUrl);
    if (cached != null) {
      return Future<Uint8List?>.value(cached);
    }
    return _inFlight.putIfAbsent(cleanUrl, () async {
      try {
        return await _loadOrDownload(cleanUrl);
      } finally {
        _inFlight.remove(cleanUrl);
      }
    });
  }

  /// Pre-warms a list of URLs silently in the background.
  Future<void> prefetchUrls(Iterable<String?> urls) async {
    final unique = urls.whereType<String>().where((u) => u.isNotEmpty).toSet();
    await Future.wait(unique.map((u) => getImageBytes(u).catchError((_) => null)));
  }

  Future<Uint8List?> _loadOrDownload(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      return null;
    }

    final file = await _cacheFileForUrl(url);
    if (file != null && await file.exists()) {
      try {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) {
          _rememberInMemory(url, bytes);
          return bytes;
        }
      } catch (_) {
        // Corrupt file; re-download below.
      }
    }

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _client
            .get(
              uri,
              headers: const {
                'Accept': 'image/webp,image/png,image/jpeg,*/*',
                'User-Agent': AppMetadata.userAgent,
              },
            )
            .timeout(requestTimeout);
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          final bytes = response.bodyBytes;
          _rememberInMemory(url, bytes);
          if (file != null) {
            try {
              final tmp = File('${file.path}.tmp');
              await tmp.writeAsBytes(bytes, flush: true);
              await tmp.rename(file.path);
            } catch (_) {
              // Best-effort disk write.
            }
          }
          return bytes;
        }
        // Do not retry definitive 4xx responses.
        if (response.statusCode >= 400 && response.statusCode < 500) {
          return null;
        }
      } catch (_) {
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      }
    }
    return null;
  }

  Future<File?> _cacheFileForUrl(String url) async {
    final dir = await _ensureCacheDir();
    if (dir == null) return null;
    final digest = sha1.convert(utf8.encode(url)).toString();
    final ext = _inferExtension(url);
    return File(p.join(dir.path, '$digest$ext'));
  }

  String _inferExtension(String url) {
    final pathLower = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (pathLower.endsWith('.png')) return '.png';
    if (pathLower.endsWith('.webp')) return '.webp';
    if (pathLower.endsWith('.jpg') || pathLower.endsWith('.jpeg')) return '.jpg';
    return '.img';
  }

  void _rememberInMemory(String url, Uint8List bytes) {
    _memoryCache.remove(url);
    _memoryCache[url] = bytes;
    while (_memoryCache.length > maxMemoryEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
  }

  Future<int> getCacheSizeBytes() async {
    final dir = await _ensureCacheDir();
    if (dir == null || !await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  Future<void> clearCache() async {
    _memoryCache.clear();
    final dir = await _ensureCacheDir();
    if (dir == null || !await dir.exists()) return;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  }

  void dispose() {
    _ownedClient?.close();
    _ownedClient = null;
  }
}
