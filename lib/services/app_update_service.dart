import 'dart:convert';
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

  const AppUpdateInfo({
    required this.version,
    required this.releaseTitle,
    required this.notes,
    required this.apkDownloadUrl,
    required this.apkFileName,
    required this.apkSizeBytes,
  });
}

class AppUpdateService {
  static const String _repoOwner = 'ngoctusl';
  static const String _repoName = 'Chu-Thai-S-n-La-DNT';
  static const String _skippedVersionKey = 'dnt_skipped_update_version';
  static const String _autoDownloadKey = 'dnt_auto_download_update_v1';

  static Uri get _latestReleaseApi =>
      Uri.parse('https://api.github.com/repos/$_repoOwner/$_repoName/releases/latest');

  /// Công tắc tự động tải bản cập nhật mới nhất (kích hoạt sẵn = true)
  static Future<bool> isAutoDownloadEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_autoDownloadKey) ?? true;
  }

  static Future<void> setAutoDownloadEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoDownloadKey, enabled);
  }

  /// So sánh 2 chuỗi phiên bản dạng x.y.z (trả về > 0 nếu remote > local)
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
    final clean = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first;
    return clean
        .split('.')
        .map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
  }

  /// Loại bỏ toàn bộ đường dẫn URL / liên kết Markdown khỏi ghi chú phát hành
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
        .where((l) =>
            l.isNotEmpty &&
            !l.toLowerCase().contains('tải trực tiếp file') &&
            !l.toLowerCase().contains('.apk'))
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

  /// Kiểm tra bản mới từ máy chủ phát hành. Trả về null nếu đã mới nhất hoặc không có mạng.
  static Future<AppUpdateInfo?> checkForUpdate({bool ignoreSkipped = false}) async {
    try {
      final resp = await http
          .get(
            _latestReleaseApi,
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'ChuThaiSonLaDNT/$kAppVersion',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode != 200) return null;
      final data = jsonDecode(resp.body);
      if (data is! Map<String, dynamic>) return null;

      final tag = (data['tag_name'] ?? '').toString().trim();
      final remoteVer = tag.replaceFirst(RegExp(r'^[vV]'), '');
      if (remoteVer.isEmpty || compareVersions(remoteVer, kAppVersion) <= 0) {
        return null;
      }

      if (!ignoreSkipped) {
        final skipped = await getSkippedVersion();
        if (skipped == remoteVer) return null;
      }

      String apkUrl = '';
      String apkName = 'Chu-Thai-Son-La-DNT-v$remoteVer-Android.apk';
      int apkSize = 0;

      final assets = data['assets'];
      if (assets is List) {
        for (final item in assets) {
          if (item is Map) {
            final name = (item['name'] ?? '').toString();
            final dl = (item['browser_download_url'] ?? '').toString();
            if (name.toLowerCase().endsWith('.apk') && dl.isNotEmpty) {
              apkUrl = dl;
              apkName = name;
              apkSize = (item['size'] is num) ? (item['size'] as num).toInt() : 0;
              break;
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
      );
    } catch (_) {
      return null;
    }
  }

  /// Tự động tải sẵn gói APK ở chế độ nền (không mở trình cài đặt ngay)
  static Future<bool> prepareAutoDownload(AppUpdateInfo info) async {
    try {
      final alreadyReady = await NativeBridgeService.hasDownloadedApk(
        fileName: info.apkFileName,
        expectedSize: info.apkSizeBytes,
      );
      final verTag = 'v${info.version}';
      if (alreadyReady) {
        await NativeBridgeService.showUpdateReadyNotification(
          fileName: info.apkFileName,
          version: verTag,
        );
        return true;
      }
      await NativeBridgeService.downloadApkOnly(
        url: info.apkDownloadUrl,
        fileName: info.apkFileName,
        version: verTag,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Hiển thị hộp thoại thông báo & cài đặt trực tiếp (không hiển thị bất kỳ link nào)
  static Future<void> showUpdateDialog(
    BuildContext context,
    AppUpdateInfo info, {
    bool isDownloaded = false,
  }) async {
    if (!context.mounted) return;
    bool ready = isDownloaded;
    if (!ready) {
      ready = await NativeBridgeService.hasDownloadedApk(
        fileName: info.apkFileName,
        expectedSize: info.apkSizeBytes,
      );
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _AppUpdateDialog(info: info, initiallyDownloaded: ready),
    );
  }
}

class _AppUpdateDialog extends StatefulWidget {
  final AppUpdateInfo info;
  final bool initiallyDownloaded;

  const _AppUpdateDialog({
    required this.info,
    required this.initiallyDownloaded,
  });

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  bool _downloading = false;
  late bool _readyToInstall;
  int _percent = 0;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _statusMessage;
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    _readyToInstall = widget.initiallyDownloaded;
    _totalBytes = widget.info.apkSizeBytes;
    if (_readyToInstall) {
      _percent = 100;
    }
    NativeBridgeService.setApkDownloadProgressListener(_onProgress);
  }

  @override
  void dispose() {
    NativeBridgeService.setApkDownloadProgressListener(null);
    super.dispose();
  }

  void _onProgress(int percent, int received, int total) {
    if (!mounted) return;
    setState(() {
      _percent = percent.clamp(0, 100);
      _receivedBytes = received;
      if (total > 0) _totalBytes = total;
    });
  }

  String _formatMb(int bytes) {
    if (bytes <= 0) return '';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _startUpdate() async {
    if (_readyToInstall) {
      setState(() {
        _statusMessage = 'Đang mở trình cài đặt...';
        _isError = false;
      });
      try {
        final msg = await NativeBridgeService.installDownloadedApk(
          fileName: widget.info.apkFileName,
        );
        if (!mounted) return;
        setState(() {
          _statusMessage = msg;
          _isError = false;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _statusMessage = e.toString().replaceFirst('Exception: ', '');
          _isError = true;
        });
      }
      return;
    }

    setState(() {
      _downloading = true;
      _percent = 0;
      _receivedBytes = 0;
      _statusMessage = 'Đang tải gói cập nhật...';
      _isError = false;
    });
    try {
      final msg = await NativeBridgeService.downloadAndInstallApk(
        url: widget.info.apkDownloadUrl,
        fileName: widget.info.apkFileName,
        version: 'v${widget.info.version}',
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _readyToInstall = true;
        _percent = 100;
        _statusMessage = msg;
        _isError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _statusMessage = e.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sizeText = _totalBytes > 0 ? _formatMb(_totalBytes) : '';
    final progressDetail = _totalBytes > 0
        ? '${_formatMb(_receivedBytes)} / ${_formatMb(_totalBytes)} ($_percent%)'
        : '$_percent%';

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _readyToInstall ? const Color(0xFFE6F4EA) : const Color(0xFFE8EEF8),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              _readyToInstall ? Icons.download_done_rounded : Icons.system_update_rounded,
              color: _readyToInstall ? const Color(0xFF1E7E34) : const Color(0xFF1E3A5F),
              size: 24,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _readyToInstall ? 'Bản mới đã sẵn sàng' : 'Có phiên bản mới',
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
                Text(
                  'v$kAppVersion',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Colors.black54,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.arrow_forward_rounded, size: 16, color: Color(0xFF1E3A5F)),
                ),
                Text(
                  'v${widget.info.version}',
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
          if (_readyToInstall) ...[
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
                  Icon(Icons.check_circle_rounded, size: 18, color: Color(0xFF1E7E34)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Gói cập nhật đã được tải sẵn về máy. Hãy bấm nút Cập nhật bên dưới để cài đặt ngay.',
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
                widget.info.notes,
                style: const TextStyle(fontSize: 13.5, height: 1.45),
              ),
            ),
          ),
          if (_downloading) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: _percent > 0 ? _percent / 100.0 : null,
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
            ),
            const SizedBox(height: 6),
            Text(
              'Đang tải bản cập nhật: $progressDetail',
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF1E3A5F)),
            ),
          ] else if (_statusMessage != null) ...[
            const SizedBox(height: 12),
            Text(
              _statusMessage!,
              style: TextStyle(
                fontSize: 12.5,
                color: _isError ? Colors.red.shade700 : Colors.green.shade800,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
      actions: [
        if (_downloading)
          TextButton.icon(
            onPressed: () {
              if (context.mounted) Navigator.of(context).pop();
            },
            icon: const Icon(Icons.open_in_new_off_rounded, size: 16),
            label: const Text('Ẩn chạy ngầm'),
          )
        else
          TextButton(
            onPressed: () async {
              await AppUpdateService.setSkippedVersion(widget.info.version);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Để sau'),
          ),
        ElevatedButton.icon(
          onPressed: _downloading ? null : _startUpdate,
          icon: Icon(
            _downloading
                ? Icons.downloading_rounded
                : (_readyToInstall ? Icons.install_mobile_rounded : Icons.download_rounded),
            size: 18,
          ),
          label: Text(
            _downloading
                ? 'Đang tải...'
                : (_readyToInstall ? 'Cập nhật ngay' : 'Tải & Cập nhật'),
          ),
        ),
      ],
    );
  }
}
