import 'dart:io';

import 'package:sqflite_common_ffi/windows/sqflite_ffi_setup.dart';

// Resolve the pinned package's x64 DLL using its supported setup helper.
void main() {
  final path = findWindowsSqlite3DllPath();
  if (path == null || !File(path).existsSync()) {
    stderr.writeln('SQLite DLL not found; run flutter pub get first.');
    exitCode = 1;
    return;
  }
  stdout.write(path);
}
