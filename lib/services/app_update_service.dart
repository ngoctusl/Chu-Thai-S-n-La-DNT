import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../app_version.dart';
import 'native_bridge_service.dart';

class AppUpdateInfo {
  final String version;
  final String releaseTitle;
  final String notes;
  final String apkDownloadUrl;
  final String apkFileName;
  final int apkSizeBytes;
  final String expectedSha256;

  const AppUpdateInfo({
    required this.version,
    required this.releaseTitle,
    required this.notes,
    required this.apkDownloadUrl,
    required this.apkFileName,
    required this.apkSizeBytes,
    this.expectedSha256 = '',
  });
}

class AppUpdateDownloadState {
  final bool isDownloading;
  final bool isReady;
  final int percent;
  final int receivedBytes;
  final int totalBytes;
  final String version;
  final String? statusMessage;
  final bool isError;

  const AppUpdateDownloadState({
    this.isDownloading = false,
    this.isReady = false,
    this.percent = 0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.version = '',
    this.statusMessage,
    this.isError = false,
  });

  static const AppUpdateDownloadState idle = AppUpdateDownloadState();

  AppUpdateDownloadState copyWith({
    bool? isDownloading,
    bool? isReady,
    int? percent,
    int? receivedBytes,
    int? totalBytes,
    String? version,
    String? statusMessage,
    bool clearStatus = false,
    bool? isError,
  }) {
    return AppUpdateDownloadState(
      isDownloading: isDownloading ?? this.isDownloading,
      isReady: isReady ?? this.isReady,
      percent: percent ?? this.percent,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      version: version ?? this.version,
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
      isError: isError ?? this.isError,
    );
  }
}

class AppUpdateService {
  static const String _repoOwner = 'ngoctusl';
  static const String _repoName = 'Chu-Thai-S-n-La-DNT';
  static const String _skippedVersionKey = 'dnt_skipped_update_version';
  static const String _autoDownloadKey = 'dnt_auto_download_update_v1';
  static const String _etagKey = 'dnt_update_release_etag_v1';
  static const String _cachedJsonKey = 'dnt_update_release_json_v1';

  /// Trạng thái tải bản cập nhật dùng chung toàn app (Foreground + Background)
  static final ValueNotifier<AppUpdateDownloadState> downloadState =
      ValueNotifier<AppUpdateDownloadState>(AppUpdateDownloadState.idle);

  static Future<bool>? _activeDownloadTask;
  static String _activeDownloadVersion = '';

  static Uri get _latestReleaseApi =>
      Uri.parse('https://api.github.com/repos/$_repoOwner/$_repoName/releases/latest');

  static Uri get _latestReleaseWeb =>
      Uri.parse('https://github.com/$_repoOwner/$_repoName/releases/latest');

  /// Công tắc tự động tải phiên bản mới (mặc định BẬT = true, dùng chung với Native Worker)
  static Future<bool> isAutoDownloadEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_autoDownloadKey) ?? true;
  }

  static Future<void> setAutoDownloadEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoDownloadKey, enabled);
  }

  /// So sánh 2 chuỗi phiên bản SemVer (trả về > 0 nếu remote > local)
  static int compareVersions(String remote, String local) {
    final rParts = _parseParts(remote);
    final lParts = _parseParts(local);
    final len = rParts.length > lParts.length ? rParts.length : lParts.length;
    for (int i = 0; i < len; i++) {
      final rv = i < rParts.length ? rParts[i] : 0;
      final lv = i < lParts.length ? lParts[i] : 0;
      if (rv != lv) return rv - lv;
    }
    return 0;
  }

  static List<int> _parseParts(String raw) {
    final clean = raw
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first
        .split('-')
        .first;
    return clean
        .split('.')
        .map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
  }

  static String _extractSha256(dynamic rawDigest) {
    if (rawDigest == null) return '';
    var s = rawDigest.toString().trim().toLowerCase();
    if (s.startsWith('sha256:')) {
      s = s.substring(7).trim();
    }
    return RegExp(r'^[0-9a-f]{64}$').hasMatch(s) ? s : '';
  }

  /// Loại bỏ toàn bộ đường dẫn URL / liên kết Markdown / boilerplate khỏi changelog
  static String _sanitizeNotes(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return '';
    text = text.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)'),
      (m) => m.group(1) ?? '',
    );
    text = text.replaceAll(RegExp(r'https?:\/\/\S+'), '');
    final lines = text
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'^[#>*\-\s]+'), '').trim())
        .where((l) {
          if (l.isEmpty) return false;
          final lower = l.toLowerCase();
          if (lower.contains('tải trực tiếp file')) return false;
          if (lower.contains('.apk')) return false;
          if (lower.startsWith('full changelog')) return false;
          if (lower.startsWith('**full changelog')) return false;
          if (lower.startsWith('sha256:') || lower.startsWith('sha-256')) return false;
          if (lower.contains('github.com/')) return false;
          return true;
        })
        .toList();
    return lines.join('\n').trim();
  }

  static Future<String?> getSkippedVersion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_skippedVersionKey);
  }

  static Future<void> setSkippedVersion(String version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_skippedVersionKey, version);
  }

  /// Chấm điểm ưu tiên file APK (arm64-v8a / arm64 > universal > apk thường)
  static int _scoreApkAsset(String name) {
    final lower = name.toLowerCase();
    if (!lower.endsWith('.apk')) return -1;
    if (lower.contains('arm64-v8a') || lower.contains('arm64')) return 30;
    if (lower.contains('universal')) return 20;
    if (lower.contains('android')) return 15;
    if (lower.contains('armeabi') || lower.contains('x86')) return 5;
    return 10;
  }

  static AppUpdateInfo? _parseReleaseJson(Map<String, dynamic> data) {
    final tag = (data['tag_name'] ?? '').toString().trim();
    final remoteVer = tag.replaceFirst(RegExp(r'^[vV]'), '');
    if (remoteVer.isEmpty || compareVersions(remoteVer, kAppVersion) <= 0) {
      return null;
    }

    String apkUrl = '';
    String apkName = 'Chu-Thai-Son-La-DNT-v$remoteVer-Android.apk';
    int apkSize = 0;
    String apkSha256 = '';
    int bestScore = -1;

    final assets = data['assets'];
    if (assets is List) {
      for (final item in assets) {
        if (item is Map) {
          final name = (item['name'] ?? '').toString().trim();
          final dl = (item['browser_download_url'] ?? '').toString().trim();
          final score = _scoreApkAsset(name);
          if (score > bestScore && dl.isNotEmpty) {
            bestScore = score;
            apkUrl = dl;
            apkName = name;
            apkSize = (item['size'] is num) ? (item['size'] as num).toInt() : 0;
            apkSha256 = _extractSha256(item['digest']);
          }
        }
      }
    }

    if (apkUrl.isEmpty) return null;

    final rawTitle = (data['name'] ?? '').toString().trim();
    final cleanNotes = _sanitizeNotes((data['body'] ?? '').toString());

    return AppUpdateInfo(
      version: remoteVer,
      releaseTitle: rawTitle.isNotEmpty ? rawTitle : 'Phiên bản v$remoteVer',
      notes: cleanNotes.isNotEmpty
          ? cleanNotes
          : 'Bản cập nhật mới đã sẵn sàng với các cải tiến và sửa lỗi mới nhất.',
      apkDownloadUrl: apkUrl,
      apkFileName: apkName,
      apkSizeBytes: apkSize,
      expectedSha256: apkSha256,
    );
  }

  /// Dự phòng khi gặp 403/429 Rate Limit: gọi /releases/latest với followRedirects = false,
  /// đọc Location lấy tag /releases/tag/vX.Y.Z, dựng URL APK và gọi HEAD lấy Content-Length.
  static Future<AppUpdateInfo?> _checkViaWebRedirectFallback() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(_latestReleaseWeb);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, 'ChuThaiSonLaDNT/$kAppVersion');
      final resp = await req.close().timeout(const Duration(seconds: 10));
      await resp.drain<void>();

      final loc = resp.headers.value(HttpHeaders.locationHeader) ?? '';
      final match = RegExp(r'/releases/tag/([^/?#]+)').firstMatch(loc);
      if (match == null) return null;

      final tag = Uri.decodeComponent(match.group(1) ?? '').trim();
      final remoteVer = tag.replaceFirst(RegExp(r'^[vV]'), '');
      if (remoteVer.isEmpty || compareVersions(remoteVer, kAppVersion) <= 0) {
        return null;
      }

      final apkName = 'Chu-Thai-Son-La-DNT-v$remoteVer-Android.apk';
      final apkUrl =
          'https://github.com/$_repoOwner/$_repoName/releases/download/$tag/$apkName';

      int apkSize = 0;
      try {
        final headReq = await client.headUrl(Uri.parse(apkUrl));
        headReq.followRedirects = true;
        headReq.maxRedirects = 5;
        headReq.headers.set(HttpHeaders.userAgentHeader, 'ChuThaiSonLaDNT/$kAppVersion');
        final headResp = await headReq.close().timeout(const Duration(seconds: 10));
        await headResp.drain<void>();
        if (headResp.statusCode == 200 && headResp.contentLength > 0) {
          apkSize = headResp.contentLength;
        }
      } catch (_) {}

      return AppUpdateInfo(
        version: remoteVer,
        releaseTitle: 'Phiên bản v$remoteVer',
        notes: 'Bản cập nhật mới v$remoteVer đã sẵn sàng với các cải tiến và sửa lỗi mới nhất.',
        apkDownloadUrl: apkUrl,
        apkFileName: apkName,
        apkSizeBytes: apkSize,
        expectedSha256: '',
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Kiểm tra bản mới từ GitHub Releases (ETag + Cache JSON + 403 Redirect Fallback).
  static Future<AppUpdateInfo?> checkForUpdate({bool ignoreSkipped = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedEtag = prefs.getString(_etagKey) ?? '';
      final cachedJson = prefs.getString(_cachedJsonKey) ?? '';

      final headers = <String, String>{
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'ChuThaiSonLaDNT/$kAppVersion',
      };
      if (savedEtag.isNotEmpty && cachedJson.isNotEmpty) {
        headers['If-None-Match'] = savedEtag;
      }

      AppUpdateInfo? parsed;

      final resp = await http
          .get(_latestReleaseApi, headers: headers)
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode == 304 && cachedJson.isNotEmpty) {
        final decoded = jsonDecode(cachedJson);
        if (decoded is Map<String, dynamic>) {
          parsed = _parseReleaseJson(decoded);
        }
      } else if (resp.statusCode == 200) {
        final newEtag = resp.headers['etag'] ?? '';
        if (newEtag.isNotEmpty) {
          await prefs.setString(_etagKey, newEtag);
        }
        await prefs.setString(_cachedJsonKey, resp.body);
        final decoded = jsonDecode(resp.body);
        if (decoded is Map<String, dynamic>) {
          parsed = _parseReleaseJson(decoded);
        }
      } else if (resp.statusCode == 403 || resp.statusCode == 429) {
        parsed = await _checkViaWebRedirectFallback();
        if (parsed == null && cachedJson.isNotEmpty) {
          final decoded = jsonDecode(cachedJson);
          if (decoded is Map<String, dynamic>) {
            parsed = _parseReleaseJson(decoded);
          }
        }
      } else {
        parsed = await _checkViaWebRedirectFallback();
      }

      if (parsed == null) return null;

      if (!ignoreSkipped) {
        final skipped = await getSkippedVersion();
        if (skipped == parsed.version) return null;
      }

      return parsed;
    } catch (_) {
      final fallback = await _checkViaWebRedirectFallback();
      if (fallback == null) return null;
      if (!ignoreSkipped) {
        final skipped = await getSkippedVersion();
        if (skipped == fallback.version) return null;
      }
      return fallback;
    }
  }

  /// Đồng bộ trạng thái file APK đã tải trên máy với ValueNotifier dùng chung
  static Future<bool> syncDownloadState(AppUpdateInfo info) async {
    final cur = downloadState.value;
    if (cur.isDownloading && cur.version == info.version) {
      return false;
    }
    final ready = await NativeBridgeService.hasDownloadedApk(
      fileName: info.apkFileName,
      expectedSize: info.apkSizeBytes,
      expectedSha256: info.expectedSha256,
    );
    downloadState.value = AppUpdateDownloadState(
      isDownloading: false,
      isReady: ready,
      percent: ready ? 100 : 0,
      receivedBytes: ready ? info.apkSizeBytes : 0,
      totalBytes: info.apkSizeBytes,
      version: info.version,
      statusMessage: null,
      isError: false,
    );
    return ready;
  }

  static void _attachProgressListener(AppUpdateInfo info) {
    NativeBridgeService.setApkDownloadProgressListener((percent, received, total) {
      final cur = downloadState.value;
      if (!cur.isDownloading || cur.version != info.version) return;
      downloadState.value = cur.copyWith(
        percent: percent.clamp(0, 100),
        receivedBytes: received,
        totalBytes: total > 0 ? total : cur.totalBytes,
      );
    });
  }

  /// Tải APK dùng chung 1 trạng thái toàn app (hỗ trợ thu gọn hộp thoại chạy ngầm)
  static Future<bool> startDownload(
    AppUpdateInfo info, {
    bool autoInstall = false,
  }) async {
    if (_activeDownloadTask != null && _activeDownloadVersion == info.version) {
      return _activeDownloadTask!;
    }

    final future = _runDownload(info, autoInstall: autoInstall);
    _activeDownloadVersion = info.version;
    _activeDownloadTask = future;
    try {
      return await future;
    } finally {
      if (identical(_activeDownloadTask, future)) {
        _activeDownloadTask = null;
        _activeDownloadVersion = '';
      }
    }
  }

  static Future<bool> _runDownload(
    AppUpdateInfo info, {
    required bool autoInstall,
  }) async {
    final verTag = 'v${info.version}';
    _attachProgressListener(info);
    downloadState.value = AppUpdateDownloadState(
      isDownloading: true,
      isReady: false,
      percent: 0,
      receivedBytes: 0,
      totalBytes: info.apkSizeBytes,
      version: info.version,
      statusMessage: 'Đang tải và xác thực gói cập nhật...',
      isError: false,
    );

    try {
      if (autoInstall) {
        final msg = await NativeBridgeService.downloadAndInstallApk(
          url: info.apkDownloadUrl,
          fileName: info.apkFileName,
          version: verTag,
          expectedSize: info.apkSizeBytes,
          expectedSha256: info.expectedSha256,
        );
        downloadState.value = AppUpdateDownloadState(
          isDownloading: false,
          isReady: true,
          percent: 100,
          receivedBytes: info.apkSizeBytes,
          totalBytes: info.apkSizeBytes,
          version: info.version,
          statusMessage: msg,
          isError: false,
        );
      } else {
        await NativeBridgeService.downloadApkOnly(
          url: info.apkDownloadUrl,
          fileName: info.apkFileName,
          version: verTag,
          expectedSize: info.apkSizeBytes,
          expectedSha256: info.expectedSha256,
        );
        downloadState.value = AppUpdateDownloadState(
          isDownloading: false,
          isReady: true,
          percent: 100,
          receivedBytes: info.apkSizeBytes,
          totalBytes: info.apkSizeBytes,
          version: info.version,
          statusMessage: 'Đã tải xong bản cập nhật $verTag — sẵn sàng cài đặt.',
          isError: false,
        );
      }
      return true;
    } catch (e) {
      downloadState.value = downloadState.value.copyWith(
        isDownloading: false,
        isReady: false,
        statusMessage: e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
      return false;
    } finally {
      NativeBridgeService.setApkDownloadProgressListener(null);
    }
  }

  /// Tự động tải sẵn gói APK ở chế độ nền (không mở trình cài đặt ngay)
  static Future<bool> prepareAutoDownload(AppUpdateInfo info) async {
    try {
      final cur = downloadState.value;
      if (cur.isDownloading && cur.version == info.version && _activeDownloadTask != null) {
        return await _activeDownloadTask!;
      }

      final alreadyReady = await NativeBridgeService.hasDownloadedApk(
        fileName: info.apkFileName,
        expectedSize: info.apkSizeBytes,
        expectedSha256: info.expectedSha256,
      );
      final verTag = 'v${info.version}';
      if (alreadyReady) {
        downloadState.value = AppUpdateDownloadState(
          isDownloading: false,
          isReady: true,
          percent: 100,
          receivedBytes: info.apkSizeBytes,
          totalBytes: info.apkSizeBytes,
          version: info.version,
          statusMessage: null,
          isError: false,
        );
        await NativeBridgeService.showUpdateReadyNotification(
          fileName: info.apkFileName,
          version: verTag,
          expectedSize: info.apkSizeBytes,
          expectedSha256: info.expectedSha256,
        );
        return true;
      }

      return await startDownload(info, autoInstall: false);
    } catch (_) {
      return false;
    }
  }

  /// Cài đặt file APK đã tải sẵn; nếu file bị thiếu hoặc lỗi toàn vẹn thì tự tải lại ngay
  static Future<void> installOrDownload(AppUpdateInfo info) async {
    final cur = downloadState.value;
    if (cur.isDownloading && cur.version == info.version) return;

    if (cur.isReady && cur.version == info.version) {
      downloadState.value = cur.copyWith(
        statusMessage: 'Đang kiểm tra toàn vẹn & mở trình cài đặt...',
        isError: false,
      );
      try {
        final msg = await NativeBridgeService.installDownloadedApk(
          fileName: info.apkFileName,
          expectedSize: info.apkSizeBytes,
          expectedSha256: info.expectedSha256,
        );
        downloadState.value = downloadState.value.copyWith(
          isReady: true,
          statusMessage: msg,
          isError: false,
        );
        return;
      } catch (e) {
        final errText = e.toString().replaceFirst('Exception: ', '');
        if (errText.contains('chưa có sẵn') ||
            errText.contains('APK_MISSING') ||
            errText.contains('lỗi') ||
            errText.contains('không toàn vẹn')) {
          downloadState.value = downloadState.value.copyWith(
            isReady: false,
            clearStatus: true,
            isError: false,
          );
          // Tự động chuyển sang tải lại sạch từ đầu
        } else {
          downloadState.value = downloadState.value.copyWith(
            statusMessage: errText,
            isError: true,
          );
          return;
        }
      }
    }

    await startDownload(info, autoInstall: true);
  }

  /// Hiển thị hộp thoại thông báo & cài đặt trực tiếp (không hiển thị bất kỳ link nào)
  static Future<void> showUpdateDialog(
    BuildContext context,
    AppUpdateInfo info, {
    bool isDownloaded = false,
  }) async {
    if (!context.mounted) return;
    await syncDownloadState(info);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _AppUpdateDialog(info: info),
    );
  }
}

class _AppUpdateDialog extends StatelessWidget {
  final AppUpdateInfo info;

  const _AppUpdateDialog({required this.info});

  String _formatMb(int bytes) {
    if (bytes <= 0) return '';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppUpdateDownloadState>(
      valueListenable: AppUpdateService.downloadState,
      builder: (context, rawState, _) {
        final isSameVer = rawState.version == info.version;
        final downloading = isSameVer && rawState.isDownloading;
        final readyToInstall = isSameVer && rawState.isReady && !downloading;
        final percent = isSameVer ? rawState.percent : 0;
        final receivedBytes = isSameVer ? rawState.receivedBytes : 0;
        final totalBytes =
            (isSameVer && rawState.totalBytes > 0) ? rawState.totalBytes : info.apkSizeBytes;
        final statusMessage = isSameVer ? rawState.statusMessage : null;
        final isError = isSameVer && rawState.isError;

        final sizeText = totalBytes > 0 ? _formatMb(totalBytes) : '';
        final progressDetail = totalBytes > 0
            ? '${_formatMb(receivedBytes)} / ${_formatMb(totalBytes)} ($percent%)'
            : '$percent%';

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: readyToInstall ? const Color(0xFFE6F4EA) : const Color(0xFFE8EEF8),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  readyToInstall ? Icons.download_done_rounded : Icons.system_update_rounded,
                  color: readyToInstall ? const Color(0xFF1E7E34) : const Color(0xFF1E3A5F),
                  size: 24,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  readyToInstall ? 'Bản mới đã sẵn sàng' : 'Có phiên bản mới',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F6FB),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Text(
                      'v$kAppVersion',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Colors.black54,
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Icon(Icons.arrow_forward_rounded, size: 16, color: Color(0xFF1E3A5F)),
                    ),
                    Text(
                      'v${info.version}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1E3A5F),
                      ),
                    ),
                    if (sizeText.isNotEmpty) ...[
                      const Spacer(),
                      Text(
                        sizeText,
                        style: const TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ],
                  ],
                ),
              ),
              if (readyToInstall) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE6F4EA),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.verified_rounded, size: 18, color: Color(0xFF1E7E34)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Gói cập nhật đã được tải sẵn và xác thực toàn vẹn. Bấm Cài đặt ngay để cập nhật.',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1E7E34),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: SingleChildScrollView(
                  child: Text(
                    info.notes,
                    style: const TextStyle(fontSize: 13.5, height: 1.45),
                  ),
                ),
              ),
              if (downloading) ...[
                const SizedBox(height: 14),
                LinearProgressIndicator(
                  value: percent > 0 ? percent / 100.0 : null,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(4),
                ),
                const SizedBox(height: 6),
                Text(
                  'Đang tải bản cập nhật: $progressDetail',
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF1E3A5F)),
                ),
              ] else if (statusMessage != null && statusMessage.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  statusMessage,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isError ? Colors.red.shade700 : Colors.green.shade800,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            if (downloading)
              TextButton.icon(
                onPressed: () {
                  if (context.mounted) Navigator.of(context).pop();
                },
                icon: const Icon(Icons.unfold_less_rounded, size: 17),
                label: const Text('Thu gọn'),
              )
            else
              TextButton(
                onPressed: () async {
                  await AppUpdateService.setSkippedVersion(info.version);
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text('Để sau'),
              ),
            ElevatedButton.icon(
              onPressed: downloading ? null : () => AppUpdateService.installOrDownload(info),
              icon: Icon(
                downloading
                    ? Icons.downloading_rounded
                    : (readyToInstall ? Icons.install_mobile_rounded : Icons.download_rounded),
                size: 18,
              ),
              label: Text(
                downloading
                    ? 'Đang tải...'
                    : (readyToInstall ? 'Cài đặt ngay' : 'Tải & Cập nhật'),
              ),
            ),
          ],
        );
      },
    );
  }
}
