import 'package:flutter/material.dart';

import 'ui/game_screen.dart';
import 'ui/hex_board.dart';

void main() => runApp(const MainApp());

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CheDuk · 체둑',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accentColor,
        surface: const Color(0xFFFBFCF8),
      ),
      scaffoldBackgroundColor: const Color(0xFFF2F4ED),
      fontFamily: 'Malgun Gothic',
      textTheme: const TextTheme(
        bodyMedium: TextStyle(color: inkColor, height: 1.6),
        bodySmall: TextStyle(color: Color(0xFF64746E), height: 1.5),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    ),
    home: const GameScreen(),
  );
}
