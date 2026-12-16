import 'package:flutter/material.dart';

/// "Ink & Indigo" palette — every colour in the app comes from here.
class AppColors {
  AppColors._();

  static const Color primary = Color(0xFF4F46E5); // indigo
  static const Color primarySoft = Color(0xFFEEF0FF);
  static const Color ink = Color(0xFF14151F); // dark hero cards
  static const Color inkRaised = Color(0xFF23253A);
  static const Color inkMuted = Color(0xFF9497B8);

  static const Color background = Color(0xFFF3F4F8);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color textPrimary = Color(0xFF14151F);
  static const Color textSecondary = Color(0xFF6B6F85);
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE6E7EF);
  static const Color divider = Color(0xFFEFF0F5);

  static const Color error = Color(0xFFE11D48);
  static const Color success = Color(0xFF10B981);
  static const Color warning = Color(0xFFF59E0B);
  static const Color mint = Color(0xFF34D399);

  // attendance statuses
  static const Color onTime = success;
  static const Color late = warning;
  static const Color halfDay = Color(0xFFCA8A04);
  static const Color absent = error;
  static const Color leave = Color(0xFF0EA5E9);
  static const Color wfh = Color(0xFF14B8A6); // teal: present, from home
  static const Color holiday = Color(0xFFA855F7);
  static const Color weeklyOff = Color(0xFFA1A4B8);
  static const Color notMarked = Color(0xFF8A8DA3);
}
