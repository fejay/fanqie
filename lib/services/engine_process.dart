import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'engine_client.dart';

class EngineProcess {
  EngineProcess({required this.port});

  final int port;
  Process? _process;
  final StringBuffer _output = StringBuffer();

  String get baseUrl => 'http://127.0.0.1:$port';
  String get recentOutput => _output.toString();

  static Directory? resolveEngineDir() {
    final candidates = <String>[
      p.join(File(Platform.resolvedExecutable).parent.path, 'engine'),
      p.join(Directory.current.path, 'engine'),
    ];
    for (final candidate in candidates) {
      if (File(p.join(candidate, 'server.js')).existsSync()) {
        return Directory(candidate);
      }
    }
    return null;
  }

  Future<bool> healthCheck({Duration timeout = const Duration(seconds: 2)}) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/api/health'))
          .timeout(timeout);
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> ensureStarted() async {
    if (await healthCheck()) return;

    final engineDir = resolveEngineDir();
    if (engineDir == null) {
      throw EngineException('找不到 engine 目录（server.js），请确认安装包中的 engine 文件夹完整');
    }
    if (!Directory(p.join(engineDir.path, 'node_modules')).existsSync()) {
      throw EngineException('engine 依赖未安装：请在 ${engineDir.path} 目录执行 npm install');
    }

    // 优先使用安装包内嵌的 node 运行时，未打包（开发环境）时回退系统 PATH
    final bundledNode = File(
      p.join(engineDir.path, 'runtime', Platform.isWindows ? 'node.exe' : 'node'),
    );
    final nodeExecutable = bundledNode.existsSync() ? bundledNode.path : 'node';

    try {
      _process = await Process.start(
        nodeExecutable,
        ['server.js', '--port', '$port', '--watchdog-app'],
        workingDirectory: engineDir.path,
        runInShell: nodeExecutable == 'node',
      );
    } on ProcessException catch (err) {
      throw EngineException('无法启动 Node.js（${err.message}），请确认已安装 Node 且已加入 PATH');
    }

    _process!.stdout.transform(utf8.decoder).listen(_append);
    _process!.stderr.transform(utf8.decoder).listen(_append);

    final deadline = DateTime.now().add(const Duration(seconds: 25));
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (await healthCheck(timeout: const Duration(seconds: 1))) return;
      if (_process == null) break;
    }

    throw EngineException('引擎启动超时。\n${_tail()}');
  }

  void _append(String chunk) {
    _output.write(chunk);
    if (_output.length > 8000) {
      final text = _output.toString();
      _output
        ..clear()
        ..write(text.substring(text.length - 6000));
    }
  }

  String _tail() {
    final text = _output.toString().trim();
    if (text.isEmpty) return '（引擎没有任何输出，请检查 Node 环境或端口占用）';
    return text.length > 1200 ? text.substring(text.length - 1200) : text;
  }

  Future<void> stop() async {
    // kill 后不等待：引擎自带看门狗（父进程退出后自动自杀），应用即刻退出
    _process?.kill();
    _process = null;
  }
}
