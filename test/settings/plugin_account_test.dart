import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/i18n/strings.g.dart';
import 'package:zephyr/network/http/plugin/unauthorized_payload.dart';
import 'package:zephyr/network/http/plugin/unified_comic_plugin.dart';
import 'package:zephyr/page/plugin_settings/cubit/plugin_settings_cubit.dart';
import 'package:zephyr/page/plugin_settings/widgets/plugin_settings_content.dart';

const _bika = '0a0e5858-a467-4702-994a-79e608a4589d';

class _AccountPlugin {
  var authenticated = true;
  var logoutCalls = 0;
  var rejectLogout = false;
  var offline = false;
  bool? reportedLogin;
  final profileRequests = <bool>[];
  Completer<void>? pendingLogout;

  Future<UnifiedPluginResult> call(
    String from, String fnPath, {bool suppressNeedLoginEvent = false}
  ) async {
    final Map<String, dynamic> result;
    switch (fnPath) {
      case 'getSettingsBundle':
        result = {'data': {
          'canLogin': true,
          'canShowUserInfo': true,
          if (reportedLogin != null) 'loggedIn': reportedLogin,
        }};
      case 'getCapabilitiesBundle':
        result = {'scheme': {'actions': [
          {'key': 'clear_cache', 'fnPath': 'clearPluginSession', 'title': '清理插件会话'},
        ]}};
      case 'getUserInfoBundle':
        profileRequests.add(suppressNeedLoginEvent);
        if (offline) throw StateError('Network unavailable');
        if (!authenticated) {
          throw PluginUnauthorizedException(pluginId: from, message: '401');
        }
        result = {'data': {'lines': ['reader'], 'extern': {'isPunched': false}}};
      case 'clearPluginSession':
        logoutCalls++;
        await pendingLogout?.future;
        if (rejectLogout) {
          result = {'data': {'ok': false, 'message': 'could not clear session'}};
        } else {
          authenticated = false;
          result = {'ok': true};
        }
      default:
        throw UnsupportedError(fnPath);
    }
    return UnifiedPluginResult(source: from, data: result);
  }
}

void main() {
  late _AccountPlugin plugin;
  late PluginSettingsCubit settings;

  setUp(() {
    plugin = _AccountPlugin();
    settings = PluginSettingsCubit(callPlugin: plugin.call);
  });
  tearDown(() => settings.close());

  testWidgets('退出需要确认，成功后可重新登录', (tester) async {
    var loginCalls = 0;
    await settings.load(_bika);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BlocBuilder<PluginSettingsCubit, PluginSettingsState>(
          bloc: settings,
          builder: (_, state) => PluginSettingsContent(
            from: _bika,
            pluginRuntimeName: _bika,
            state: state,
            debugEnabled: false,
            debugUrl: '',
            deleted: false,
            pluginVersion: '1',
            onUpdateDebugConfig: ({required enabled, required url}) async {},
            onConfirmDeletePlugin: () async {},
            onUpdatePlugin: () async {},
            onOpenLoginPage: () async {
              loginCalls++;
              plugin.authenticated = true;
              await settings.load(_bika);
            },
            onOpenDetailPage: () async {},
            onCommitField: (_, _) async {},
            onRunAction: (_) => settings.logout(_bika),
          ),
        ),
      ),
    ));
    expect(find.text('reader'), findsOneWidget);
    expect(find.text(t.plugin.accountLogin), findsNothing);
    expect(find.text('清理插件会话'), findsNothing);
    await tester.tap(find.text(t.plugin.accountLogout));
    await tester.pumpAndSettle();
    expect(find.text(t.plugin.confirmAccountLogout), findsOneWidget);
    await tester.tap(find.text(t.common.cancel));
    await tester.pumpAndSettle();
    expect(plugin.logoutCalls, 0);
    expect(find.text('reader'), findsOneWidget);
    await tester.tap(find.text(t.plugin.accountLogout));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.confirm));
    await tester.pumpAndSettle();
    expect(plugin.logoutCalls, 1);
    expect(loginCalls, 0);
    expect(find.text('reader'), findsNothing);
    expect(find.text(t.plugin.accountLogout), findsNothing);
    await tester.tap(find.text(t.plugin.accountLogin));
    await tester.pumpAndSettle();
    expect(loginCalls, 1);
    expect(find.text(t.plugin.accountLogout), findsOneWidget);
  });

  test('过期会话回到登录入口，读取资料时不跳转', () async {
    plugin.authenticated = false;
    await settings.load(_bika);
    expect(settings.state.accountStatus, PluginAccountStatus.loggedOut);
    expect(settings.state.userInfoError, isEmpty);
    expect(plugin.profileRequests, [true]);
  });

  test('网络错误可重试，不把账号标成已退出', () async {
    plugin.offline = true;
    await settings.load(_bika);
    expect(settings.state.accountStatus, PluginAccountStatus.checking);
    expect(settings.state.userInfoError, isNotEmpty);
    plugin.offline = false;
    await settings.loadUserInfo(_bika);
    expect(settings.state.accountStatus, PluginAccountStatus.loggedIn);
  });

  test('重复点击只退出一次，失败保留资料和登录状态', () async {
    await settings.load(_bika);
    plugin.pendingLogout = Completer<void>();
    plugin.rejectLogout = true;
    final first = settings.logout(_bika);
    await settings.logout(_bika);
    expect(plugin.logoutCalls, 1);
    plugin.pendingLogout!.complete();
    await expectLater(first, throwsStateError);
    expect(settings.state.loggingOut, isFalse);
    expect(settings.state.userInfo['lines'], ['reader']);
    expect(settings.state.accountStatus, PluginAccountStatus.loggedIn);
    plugin.rejectLogout = false;
    await settings.logout(_bika);
    expect(settings.state.accountStatus, PluginAccountStatus.loggedOut);
  });

  test('其他插件的展示资料本身不能证明已登录', () async {
    await settings.load('guest-profile');
    expect(settings.state.accountStatus, PluginAccountStatus.unspecified);
  });

  test('内置禁漫成功读取账号资料时显示退出入口', () async {
    await settings.load('bf99008d-010b-4f17-ac7c-61a9b57dc3d9');
    expect(settings.state.accountStatus, PluginAccountStatus.loggedIn);
  });

  test('支持登录状态字段的插件可以直接切换账号按钮', () async {
    plugin.reportedLogin = false;
    await settings.load('explicit-status');
    expect(settings.state.accountStatus, PluginAccountStatus.loggedOut);
    expect(plugin.profileRequests, isEmpty);
    plugin.reportedLogin = true;
    await settings.load('explicit-status');
    expect(settings.state.accountStatus, PluginAccountStatus.loggedIn);
    expect(plugin.profileRequests, [true]);
  });
}
