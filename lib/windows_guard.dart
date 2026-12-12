import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

Future<String> verifyKernel() async {
  final guard = DynamicLibrary.executable()
      .lookupFunction<Pointer<Utf16> Function(), Pointer<Utf16> Function()>(
        'KazenloVerifyKernel',
      );
  final result = guard();
  if (result == nullptr) {
    throw const FileSystemException('文件被修改或来源不可信，请重新安装 Kazenlo。');
  }
  return result.toDartString();
}

String windowsUserSid() {
  final sid = DynamicLibrary.executable()
      .lookupFunction<Pointer<Utf16> Function(), Pointer<Utf16> Function()>(
        'KazenloUserSid',
      )();
  if (sid == nullptr) throw const FileSystemException('无法识别当前账户。');
  return sid.toDartString();
}

bool verifyUpdate(String version) {
  if (!RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+$').hasMatch(version)) return false;
  final guard = DynamicLibrary.executable()
      .lookupFunction<
        Int32 Function(Pointer<Utf16>),
        int Function(Pointer<Utf16>)
      >('KazenloVerifyUpdate');
  final text = version.toNativeUtf16(allocator: calloc);
  try {
    return guard(text) == 1;
  } finally {
    calloc.free(text);
  }
}

bool windowsDevelopment() =>
    DynamicLibrary.executable()
        .lookupFunction<Int32 Function(), int Function()>('KazenloDevMode')() ==
    1;

bool windowsAccountChanged() =>
    DynamicLibrary.executable()
        .lookupFunction<Int32 Function(), int Function()>(
          'KazenloAccountChanged',
        )() ==
    1;

bool journalOwnerDead(int pid) {
  final dll = DynamicLibrary.open('kernel32.dll');
  final open = dll
      .lookupFunction<
        IntPtr Function(Uint32, Int32, Uint32),
        int Function(int, int, int)
      >('OpenProcess');
  final wait = dll
      .lookupFunction<Uint32 Function(IntPtr, Uint32), int Function(int, int)>(
        'WaitForSingleObject',
      );
  final close = dll.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
    'CloseHandle',
  );
  final error = dll.lookupFunction<Uint32 Function(), int Function()>(
    'GetLastError',
  );
  final handle = open(0x100000, 0, pid);
  if (handle == 0) return error() == 87;
  try {
    return wait(handle, 0) == 0;
  } finally {
    close(handle);
  }
}

bool windowsDropReady() =>
    DynamicLibrary.executable()
        .lookupFunction<Int32 Function(), int Function()>(
          'KazenloDropReady',
        )() ==
    1;

String windowsDevBanner() => DynamicLibrary.executable()
    .lookupFunction<Pointer<Utf16> Function(), Pointer<Utf16> Function()>(
      'KazenloDevBanner',
    )()
    .toDartString();

bool windowsPortableTest() =>
    DynamicLibrary.executable()
        .lookupFunction<Int32 Function(), int Function()>('KazenloPortableTest')() ==
    1;
