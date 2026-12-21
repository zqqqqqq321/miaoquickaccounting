import 'package:flutter/material.dart';

/// Unified semantic color tokens across 记账页 / 报表页 / 记一笔页 / 设置页.
/// Income = Mint Green (#2BB69B), Expense = Coral Red (#F26C57).
class AppColors {
  static const Color income = Color(0xFF2BB69B);
  static const Color expense = Color(0xFFF26C57);
  static const Color warning = Color(0xFFE89A1C);
  static const Color ink = Color(0xFF2B2E34);
  static const Color muted = Color(0xFF8A9099);
  static const Color border = Color(0xFFECEEF2);
  static const Color surfaceSubtle = Color(0xFFF8F9FB);
}

const double defaultUsdToCnyRate = 7.20;

/// Converts [amount] in [currency] into CNY using the user's [usdToCnyRate]
/// (plus sensible fallback reference factors for other currencies if present).
double convertToCny(double amount, String currency, double usdToCnyRate) {
  switch (currency) {
    case 'CNY':
      return amount;
    case 'USD':
      return amount * usdToCnyRate;
    case 'HKD':
      return amount * (usdToCnyRate / 7.80);
    case 'EUR':
      return amount * (usdToCnyRate * 1.08);
    case 'JPY':
      return amount * (usdToCnyRate / 150.0);
    default:
      return amount;
  }
}
