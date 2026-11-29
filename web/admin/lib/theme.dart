import 'package:flutter/material.dart';

/// رموز ألوان لوحة الإدارة بالمظهرين (القيم من docs/DESIGN.md — نفس رموز التطبيق).
/// المظهر يُختار بـ ‎?theme=ocean‎ في الرابط أو بزر التبديل في الشريط الجانبي.
@immutable
class AdminTheme extends ThemeExtension<AdminTheme> {
  const AdminTheme({
    required this.id,
    required this.nameAr,
    required this.primary,
    required this.primaryDark,
    required this.primaryLight,
    required this.header,
    required this.onHeader,
    required this.onHeaderMuted,
    required this.accent,
    required this.text,
    required this.textMuted,
    required this.background,
    required this.surface,
    required this.border,
    required this.debt,
    required this.debtBg,
    required this.paid,
    required this.paidBg,
    required this.warn,
    required this.warnBg,
    required this.info,
    required this.infoBg,
    required this.headerDeep,
  });

  final String id;
  final String nameAr;
  final Color primary, primaryDark, primaryLight;
  final Color header, onHeader, onHeaderMuted, accent;
  final Color text, textMuted, background, surface, border;
  final Color debt, debtBg, paid, paidBg, warn, warnBg, info, infoBg;
  /// الطرف الداكن لتدرج الشريط الجانبي
  final Color headerDeep;

  static const classic = AdminTheme(
    id: 'classic',
    nameAr: 'الأخضر الكلاسيكي',
    primary: Color(0xFF0F6E56),
    primaryDark: Color(0xFF085041),
    primaryLight: Color(0xFFE1F5EE),
    header: Color(0xFF0F6E56),
    onHeader: Color(0xFFFFFFFF),
    onHeaderMuted: Color(0xFFCDE9DF),
    accent: Color(0xFF0F6E56),
    text: Color(0xFF1F2A2E),
    textMuted: Color(0xFF5B6B70),
    background: Color(0xFFF5F7F6),
    surface: Color(0xFFFFFFFF),
    border: Color(0xFFD5DDDB),
    debt: Color(0xFFB03224),
    debtBg: Color(0xFFFCEDEB),
    paid: Color(0xFF1E7A43),
    paidBg: Color(0xFFE6F4EA),
    warn: Color(0xFF9A6200),
    warnBg: Color(0xFFFDF3DC),
    info: Color(0xFF1F5F99),
    infoBg: Color(0xFFE6F0FA),
    headerDeep: Color(0xFF063D31),
  );

  static const ocean = AdminTheme(
    id: 'ocean',
    nameAr: 'فيروزي وكحلي',
    primary: Color(0xFF11856F),
    primaryDark: Color(0xFF0D7A66),
    primaryLight: Color(0xFFE3F6F1),
    header: Color(0xFF16324F),
    onHeader: Color(0xFFFFFFFF),
    onHeaderMuted: Color(0xFFC6D5E4),
    accent: Color(0xFF16A085),
    text: Color(0xFF16324F),
    textMuted: Color(0xFF5B7183),
    background: Color(0xFFF4F7FA),
    surface: Color(0xFFFFFFFF),
    border: Color(0xFFCFDBE4),
    debt: Color(0xFFC0392B),
    debtBg: Color(0xFFFBEDEB),
    paid: Color(0xFF1E7A43),
    paidBg: Color(0xFFE6F4EA),
    warn: Color(0xFF9A6200),
    warnBg: Color(0xFFFDF3DC),
    info: Color(0xFF1F5F99),
    infoBg: Color(0xFFE6F0FA),
    headerDeep: Color(0xFF0B1F33),
  );

  static AdminTheme byId(String? id) => id == ocean.id ? ocean : classic;

  @override
  AdminTheme copyWith() => this;

  @override
  AdminTheme lerp(AdminTheme? other, double t) => t < .5 ? this : (other ?? this);

  ThemeData toThemeData() => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primary,
          primary: primary,
          onPrimary: surface,
          error: debt,
          surface: surface,
          onSurface: text,
        ),
        fontFamily: 'Tajawal',
        scaffoldBackgroundColor: background,
        dividerColor: border,
        cardTheme: CardTheme(
          color: surface,
          elevation: 0,
          margin: const EdgeInsets.symmetric(vertical: 6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: border)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: surface,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: border)),
          focusedBorder:
              OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: primary, width: 1.6)),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 46),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700, fontSize: 15),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 46),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            side: BorderSide(color: border),
          ),
        ),
        dialogTheme: DialogTheme(
          backgroundColor: surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
        chipTheme: ChipThemeData(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          side: BorderSide(color: border),
          selectedColor: primaryLight,
          labelStyle: TextStyle(fontFamily: 'Tajawal', color: text),
        ),
        dataTableTheme: DataTableThemeData(
          headingTextStyle: TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700, color: textMuted, fontSize: 13),
          headingRowColor: WidgetStatePropertyAll(background),
          dividerThickness: .6,
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        navigationRailTheme: NavigationRailThemeData(
          backgroundColor: header,
          indicatorColor: onHeader.withOpacity(.16),
          selectedIconTheme: IconThemeData(color: onHeader),
          unselectedIconTheme: IconThemeData(color: onHeaderMuted),
          selectedLabelTextStyle: TextStyle(color: onHeader, fontFamily: 'Tajawal', fontWeight: FontWeight.w700),
          unselectedLabelTextStyle: TextStyle(color: onHeaderMuted, fontFamily: 'Tajawal'),
        ),
        extensions: [this],
      );
}

extension AdminThemeContext on BuildContext {
  AdminTheme get adm => Theme.of(this).extension<AdminTheme>() ?? AdminTheme.classic;
}

/// المظهر الحالي للوحة — يبدأ من ‎?theme=‎ في الرابط
final adminTheme = ValueNotifier<AdminTheme>(AdminTheme.byId(Uri.base.queryParameters['theme']));
