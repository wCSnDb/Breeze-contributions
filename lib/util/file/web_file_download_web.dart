/// Web 端浏览器下载：`package:web` + `dart:js_interop`，WASM 安全。
///
/// 不使用 `dart:html` / `dart:js`，因此 `flutter build web --wasm` 可以直接
/// 编译；生成的 Blob URL 用完立即回收，避免长时间占用内存。
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// 触发一次浏览器下载；成功返回 true。
bool downloadBytesInBrowser(
  Uint8List bytes,
  String fileName, {
  String mimeType = 'application/octet-stream',
}) {
  final parts = <JSAny>[bytes.toJS].toJS;
  final blob = web.Blob(parts, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);

  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
  return true;
}
