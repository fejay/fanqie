import 'package:flutter/material.dart';

import 'ui/app_shell.dart';
import 'ui/theme.dart';

class FanqieApp extends StatelessWidget {
  const FanqieApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '番茄小说批量上传',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const AppShell(),
    );
  }
}
