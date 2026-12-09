import 'dart:ffi';
import 'dart:io';

/// File name of the engine library on each platform. The app bundles it next
/// to the executable (see windows/ and linux/ CMakeLists.txt).
String shamanLedgerLibPath() {
  if (Platform.isWindows) return 'shaman_ledger.dll';
  if (Platform.isMacOS) return 'libshaman_ledger.dylib';
  if (Platform.isIOS) return 'shaman_ledger.framework/shaman_ledger';
  return 'libshaman_ledger.so';
}

typedef _RunNative = Pointer<Char> Function(Pointer<Char>);
typedef _VersionNative = Pointer<Char> Function();
typedef _FreeNative = Void Function(Pointer<Char>);
typedef _FreeDart = void Function(Pointer<Char>);

/// Raw C functions exported by the engine (engine/src/ffi.rs).
class ShamanLedgerBindings {
  ShamanLedgerBindings(DynamicLibrary lib)
      : run = lib.lookupFunction<_RunNative, _RunNative>('shaman_ledger_run'),
        version = lib.lookupFunction<_VersionNative, _VersionNative>('shaman_ledger_version'),
        free = lib.lookupFunction<_FreeNative, _FreeDart>('shaman_ledger_free');

  final _RunNative run;
  final _VersionNative version;
  final _FreeDart free;
}
