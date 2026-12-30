import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:windows_single_instance/windows_single_instance.dart';

import 'app.dart';
import 'services/tray_service.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // 单实例保护：重复启动时激活已有窗口并退出，避免多实例争抢同一引擎
  // windows_single_instance 只支持 Windows，其它平台跳过
  if (Platform.isWindows) {
    await WindowsSingleInstance.ensureSingleInstance(args, 'FanqieUploader_2B7F5A21');
  }
  await windowManager.ensureInitialized();
  TrayService.init();
  const options = WindowOptions(
    title: '番茄小说批量上传',
    minimumSize: Size(1080, 680),
    titleBarStyle: TitleBarStyle.hidden,
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.show();
    await windowManager.focus();
  });
  runApp(const FanqieApp());
}
