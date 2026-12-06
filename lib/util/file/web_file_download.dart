/// 浏览器文件下载门面（WASM 安全）。
///
/// Web 走 `package:web` + `dart:js_interop` 生成 Blob 并触发下载，原生平台
/// 直接返回 false，由调用方走 `file_selector` / 文件系统写入。
library;

export 'web_file_download_stub.dart'
    if (dart.library.js_interop) 'web_file_download_web.dart';
