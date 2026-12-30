import 'package:flutter/material.dart';

/// 设计基调：编辑部长卷 —— 墨黑侧栏、宣纸底色、朱砂印章红、楷体大字。
class Palette {
  static const ink = Color(0xFF221B15);
  static const inkSoft = Color(0xFF5A4F44);
  static const paper = Color(0xFFF5F0E6);
  static const paperDeep = Color(0xFFECE3D1);
  static const card = Color(0xFFFFFDF8);
  static const line = Color(0xFFE2D6C0);
  static const vermilion = Color(0xFFB93A1E);
  static const vermilionDark = Color(0xFF8C2811);
  static const vermilionSoft = Color(0xFFF7E4DD);
  static const gold = Color(0xFFA8842F);
  static const success = Color(0xFF3E7A4E);
  static const sidebar = Color(0xFF1A1410);
  static const sidebarLine = Color(0xFF332A20);
  static const sidebarText = Color(0xFFB3A48C);
  static const sidebarActive = Color(0xFF26201A);
}

const kDisplayFallback = ['KaiTi', 'STKaiti', 'SimSun', 'Microsoft YaHei'];
const kBodyFallback = ['Microsoft YaHei', 'PingFang SC', 'SimSun'];

TextStyle displayStyle({
  double size = 30,
  Color color = Palette.ink,
  FontWeight weight = FontWeight.w700,
  double? height,
}) {
  return TextStyle(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: 1.2,
    fontFamilyFallback: kDisplayFallback,
  );
}

ThemeData buildAppTheme() {
  final base = ThemeData(useMaterial3: true);
  final colorScheme = ColorScheme.fromSeed(
    seedColor: Palette.vermilion,
    brightness: Brightness.light,
  ).copyWith(
    primary: Palette.vermilion,
    onPrimary: Colors.white,
    secondary: Palette.gold,
    surface: Palette.card,
    onSurface: Palette.ink,
    surfaceContainerHighest: Palette.paperDeep,
    error: const Color(0xFFAE2E2E),
    outline: Palette.line,
  );

  return base.copyWith(
    colorScheme: colorScheme,
    scaffoldBackgroundColor: Palette.paper,
    splashFactory: InkSparkle.splashFactory,
    textTheme: base.textTheme
        .apply(
          bodyColor: Palette.ink,
          displayColor: Palette.ink,
          fontFamilyFallback: kBodyFallback,
        )
        .copyWith(
          titleMedium: base.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
          ),
        ),
    cardTheme: CardThemeData(
      color: Palette.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Palette.line),
      ),
    ),
    dividerTheme: const DividerThemeData(color: Palette.line, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.vermilion, width: 1.6),
      ),
      labelStyle: const TextStyle(color: Palette.inkSoft),
      hintStyle: TextStyle(color: Palette.inkSoft.withValues(alpha: 0.55)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Palette.vermilion,
        foregroundColor: Colors.white,
        disabledBackgroundColor: Palette.line,
        disabledForegroundColor: Palette.inkSoft,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0.6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Palette.ink,
        side: const BorderSide(color: Palette.line),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Palette.vermilion),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      side: BorderSide.none,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Palette.ink,
      contentTextStyle: TextStyle(color: Colors.white),
      behavior: SnackBarBehavior.floating,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Palette.vermilion,
      linearTrackColor: Palette.paperDeep,
    ),
    dropdownMenuTheme: const DropdownMenuThemeData(
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Palette.card),
      ),
    ),
  );
}

/// 朱砂印章方块：品牌标识与章节序号用。
class SealBox extends StatelessWidget {
  const SealBox({super.key, required this.text, this.size = 34, this.fontSize = 17, this.inverted = false});

  final String text;
  final double size;
  final double fontSize;
  final bool inverted;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: inverted ? Colors.transparent : Palette.vermilion,
        borderRadius: BorderRadius.circular(6),
        border: inverted ? Border.all(color: Palette.vermilion, width: 1.4) : null,
        boxShadow: inverted
            ? null
            : [BoxShadow(color: Palette.vermilion.withValues(alpha: 0.28), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Text(
        text,
        style: TextStyle(
          color: inverted ? Palette.vermilion : Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          fontFamilyFallback: kDisplayFallback,
        ),
      ),
    );
  }
}

/// 页面大标题：楷体大字 + 朱砂短杠 + 副题。
class PageHeading extends StatelessWidget {
  const PageHeading({super.key, required this.title, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: displayStyle(size: 30)),
              const SizedBox(height: 8),
              Container(width: 44, height: 3, color: Palette.vermilion),
              if (subtitle != null) ...[
                const SizedBox(height: 10),
                Text(
                  subtitle!,
                  style: const TextStyle(fontSize: 13.5, color: Palette.inkSoft, height: 1.5),
                ),
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// 状态小圆点 + 文案。
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.color, required this.label, this.textColor});

  final Color color;
  final String label;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6)],
          ),
        ),
        const SizedBox(width: 8),
        Text(label, style: TextStyle(fontSize: 12.5, color: textColor ?? Palette.inkSoft)),
      ],
    );
  }
}
