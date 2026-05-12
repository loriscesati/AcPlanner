import 'package:flutter/foundation.dart';

class AppLogger {
  static void trace(String module, String message) {
    if (kDebugMode) debugPrint('[TRACE][$module] $message');
  }

  static void info(String module, String message) {
    if (kDebugMode) debugPrint('[INFO][$module] $message');
  }

  static void warn(String module, String message) {
    if (kDebugMode) debugPrint('[WARN][$module] $message');
  }

  static void error(String module, String message) {
    // ERROR è sempre visibile, anche in release
    debugPrint('[ERROR][$module] $message');
  }
}
