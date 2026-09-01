/// ISIS MARKET — Structured Application Logger
///
/// Provides a centralized, structured logging service. All modules
/// use [AppLogger] instead of raw print() statements.
/// In production, logs are written to the app data directory.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Application-wide logger singleton.
class AppLogger {
  AppLogger._();

  static AppLogger? _instance;
  static AppLogger get instance => _instance ??= AppLogger._();

  late final Logger _logger;
  File? _logFile;
  IOSink? _logSink;

  bool _initialized = false;

  /// Initialize the logger. Call once at app startup.
  Future<void> initialize() async {
    if (_initialized) return;

    // Create log directory
    final appDir = await getApplicationSupportDirectory();
    final logDir = Directory(p.join(appDir.path, 'logs'));
    if (!logDir.existsSync()) {
      logDir.createSync(recursive: true);
    }

    // Create daily log file
    final now = DateTime.now();
    final fileName = 'isis_market_${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.log';
    _logFile = File(p.join(logDir.path, fileName));
    _logSink = _logFile!.openWrite(mode: FileMode.append);

    _logger = Logger(
      filter: ProductionFilter(),
      printer: PrettyPrinter(
        methodCount: 0,
        errorMethodCount: 5,
        lineLength: 100,
        colors: true,
        printEmojis: true,
        dateTimeFormat: DateTimeFormat.onlyTimeAndSinceStart,
      ),
      output: _MultiOutput([
        ConsoleOutput(),
        _FileOutput(_logSink!),
      ]),
      level: kDebugMode ? Level.debug : Level.info,
    );

    _initialized = true;
    info('AppLogger initialized. Log file: ${_logFile!.path}');
  }

  // ---------------------------------------------------------------------------
  // Public logging methods
  // ---------------------------------------------------------------------------

  /// Log a debug message (development only).
  void debug(String message, {String? tag}) {
    _ensureInitialized();
    _logger.d(_format(message, tag));
  }

  /// Log an informational message.
  void info(String message, {String? tag}) {
    _ensureInitialized();
    _logger.i(_format(message, tag));
  }

  /// Log a warning.
  void warning(String message, {String? tag, Object? error}) {
    _ensureInitialized();
    _logger.w(_format(message, tag), error: error);
  }

  /// Log an error with optional exception and stack trace.
  void error(
    String message, {
    String? tag,
    Object? error,
    StackTrace? stackTrace,
  }) {
    _ensureInitialized();
    _logger.e(_format(message, tag), error: error, stackTrace: stackTrace);
  }

  /// Log a fatal/critical error.
  void fatal(
    String message, {
    String? tag,
    Object? error,
    StackTrace? stackTrace,
  }) {
    _ensureInitialized();
    _logger.f(_format(message, tag), error: error, stackTrace: stackTrace);
  }

  /// Get the path to the current log file.
  String? get logFilePath => _logFile?.path;

  /// Get the log directory path.
  Future<String> get logDirectoryPath async {
    final appDir = await getApplicationSupportDirectory();
    return p.join(appDir.path, 'logs');
  }

  /// Clean up old log files (keep last N days).
  Future<void> cleanOldLogs({int keepDays = 30}) async {
    final logDir = Directory(await logDirectoryPath);
    if (!logDir.existsSync()) return;

    final cutoff = DateTime.now().subtract(Duration(days: keepDays));
    final entries = logDir.listSync();

    for (final entry in entries) {
      if (entry is File && entry.path.endsWith('.log')) {
        final stat = entry.statSync();
        if (stat.modified.isBefore(cutoff)) {
          try {
            entry.deleteSync();
            info('Deleted old log file: ${p.basename(entry.path)}');
          } catch (e) {
            // Ignore deletion failures for log cleanup
          }
        }
      }
    }
  }

  /// Close the logger and flush pending writes.
  Future<void> dispose() async {
    await _logSink?.flush();
    await _logSink?.close();
    _logSink = null;
    _initialized = false;
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  void _ensureInitialized() {
    if (!_initialized) {
      // Fall back to simple print if not initialized yet
      return;
    }
  }

  String _format(String message, String? tag) {
    if (tag != null) return '[$tag] $message';
    return message;
  }
}

/// Writes log output to a file.
class _FileOutput extends LogOutput {
  _FileOutput(this._sink);
  final IOSink _sink;

  @override
  void output(OutputEvent event) {
    final timestamp = DateTime.now().toIso8601String();
    for (final line in event.lines) {
      // Strip ANSI color codes for file output
      final clean = line.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');
      _sink.writeln('$timestamp $clean');
    }
  }
}

/// Combines multiple log outputs.
class _MultiOutput extends LogOutput {
  _MultiOutput(this._outputs);
  final List<LogOutput> _outputs;

  @override
  void output(OutputEvent event) {
    for (final output in _outputs) {
      output.output(event);
    }
  }
}
