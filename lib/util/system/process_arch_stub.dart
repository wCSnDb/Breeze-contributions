/// Web：`dart:ffi` 不可用，WASM 线性内存按 32 位指针描述。
library;

/// 浏览器里 `dart2wasm` 的线性内存是 32 位寻址。
bool get is64BitProcess => false;
