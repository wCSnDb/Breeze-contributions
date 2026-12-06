/// Web（`dart2wasm`）：插件执行全部转发给 `breeze-server`。
library;

import 'package:zephyr/plugin/plugin_runtime_bridge.dart';
import 'package:zephyr/plugin/plugin_runtime_bridge_server.dart';

PluginRuntimeBridge createBridge() => const ServerPluginRuntimeBridge();
