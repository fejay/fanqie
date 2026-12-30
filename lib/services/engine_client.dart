import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import '../models/job_event.dart';

class EngineException implements Exception {
  EngineException(this.message);
  final String message;

  @override
  String toString() => message;
}

class EngineClient {
  EngineClient({required this.baseUrl});

  final String baseUrl;
  // 自持底层 HttpClient，dispose 时可强制断开（SSE 长连接不能等它自然结束）
  final HttpClient _inner = HttpClient();
  late final http.Client _client = IOClient(_inner);
  // SSE 用独立 HttpClient：每条事件流独占一条连接，换流前可强制断开旧连接，
  // 避免 cancel() 因流未退出而永久挂起
  HttpClient? _sseInner;

  /// 强制断开当前 SSE 连接（先于 cancel 调用，cancel 才能立即完成）
  Future<void> closeEvents() async {
    final inner = _sseInner;
    _sseInner = null;
    inner?.close(force: true);
  }

  Future<Map<String, dynamic>> getJson(String path) async {
    final response = await _client
        .get(Uri.parse('$baseUrl$path'))
        .timeout(const Duration(seconds: 40));
    return _decode(response);
  }

  Future<Map<String, dynamic>> postJson(
    String path, [
    Map<String, dynamic>? body,
    Duration? timeout,
  ]) async {
    final response = await _client
        .post(
          Uri.parse('$baseUrl$path'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body ?? const {}),
        )
        .timeout(timeout ?? const Duration(seconds: 60));
    return _decode(response);
  }

  Map<String, dynamic> _decode(http.Response response) {
    dynamic decoded;
    try {
      decoded = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    } catch (_) {
      decoded = <String, dynamic>{};
    }
    if (response.statusCode >= 400) {
      final message = decoded is Map && decoded['error'] != null
          ? decoded['error'].toString()
          : '引擎请求失败（HTTP ${response.statusCode}）';
      throw EngineException(message);
    }
    if (decoded is! Map<String, dynamic>) {
      throw EngineException('引擎返回了无法解析的数据');
    }
    return decoded;
  }

  Stream<JobEvent> jobEvents() async* {
    // 独立 HttpClient，断开时 force close 即可立刻终止流
    final inner = _sseInner = HttpClient();
    final request = await inner.getUrl(Uri.parse('$baseUrl/api/job/events'));
    final response = await request.close();
    try {
      final lines = response.transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final raw = line.substring(5).trim();
        if (raw.isEmpty) continue;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            yield JobEvent.fromJson(decoded);
          }
        } catch (_) {
          // 忽略无法解析的事件行
        }
      }
    } finally {
      // 流退出（被 cancel / 出错 / 结束）后立即释放连接
      if (identical(_sseInner, inner)) {
        _sseInner = null;
      }
      inner.close(force: true);
    }
  }

  void dispose() {
    // force: 立即终止 SSE 等活动连接，否则 close 会一直等长连接结束导致卡死
    closeEvents();
    _inner.close(force: true);
  }
}
