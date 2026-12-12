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
