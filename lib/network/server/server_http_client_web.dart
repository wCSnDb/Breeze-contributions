/// Web：浏览器自带网络栈与 CORS 策略，直接用标准 `http.Client()`。
library;

import 'package:http/http.dart' as http;

/// 创建服务端 API 客户端。
///
/// 浏览器不允许脚本控制代理 / TLS，也不允许自定义禁止头，因此这里不做包装。
http.Client createServerHttpClient({required String baseUrl}) => http.Client();
