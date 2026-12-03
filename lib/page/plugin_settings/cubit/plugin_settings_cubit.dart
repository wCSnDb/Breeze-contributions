import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:zephyr/i18n/strings.g.dart';
import 'package:zephyr/network/http/plugin/unified_plugin_envelope.dart';
import 'package:zephyr/network/http/plugin/unified_comic_plugin.dart';
import 'package:zephyr/network/http/plugin/unauthorized_payload.dart';
import 'package:zephyr/util/error/error_filter.dart';
import 'package:zephyr/util/json/json_value.dart';
import 'package:zephyr/main.dart';

enum PluginAccountStatus { unspecified, checking, loggedIn, loggedOut }

// 两个内置插件都只返回已登录用户的资料。哔咔还会用 unauthorized 明确区分游客。
const _bikaPluginId = '0a0e5858-a467-4702-994a-79e608a4589d';
const _jmPluginId = 'bf99008d-010b-4f17-ac7c-61a9b57dc3d9';

class PluginSettingsState {
  const PluginSettingsState({
    this.loading = true,
    this.error = '',
    this.sections = const <Map<String, dynamic>>[],
    this.actions = const <Map<String, dynamic>>[],
    this.values = const <String, dynamic>{},
    this.userInfo = const <String, dynamic>{},
    this.canShowUserInfo = false,
    this.loginSupported = false,
    this.accountStatus = PluginAccountStatus.unspecified,
    this.loggingOut = false,
    this.loginTitle = '',
    this.loginSubtitle = '',
    this.detailSupported = false,
    this.loadingUserInfo = false,
    this.userInfoError = '',
  });

  final bool loading;
  final String error;
  final List<Map<String, dynamic>> sections;
  final List<Map<String, dynamic>> actions;
  final Map<String, dynamic> values;
  final Map<String, dynamic> userInfo;
  final bool canShowUserInfo;
  final bool loginSupported;
  final PluginAccountStatus accountStatus;
  final bool loggingOut;

  static bool isLogoutAction(Map<String, dynamic> action) =>
      action['key'] == 'logout' || action['fnPath'] == 'clearPluginSession';

  Map<String, dynamic>? get logoutAction {
    final callable = actions.where(
      (action) => action['fnPath'] is String &&
          (action['fnPath'] as String).trim().isNotEmpty,
    );
    return callable.where((action) => action['key'] == 'logout').firstOrNull ??
        callable.where(isLogoutAction).firstOrNull;
  }

  final String loginTitle;
  final String loginSubtitle;
  final bool detailSupported;
  final bool loadingUserInfo;
  final String userInfoError;
  PluginSettingsState copyWith({
    bool? loading,
    String? error,
    List<Map<String, dynamic>>? sections,
    List<Map<String, dynamic>>? actions,
    Map<String, dynamic>? values,
    Map<String, dynamic>? userInfo,
    bool? canShowUserInfo,
    bool? loginSupported,
    PluginAccountStatus? accountStatus,
    bool? loggingOut,
    String? loginTitle,
    String? loginSubtitle,
    bool? detailSupported,
    bool? loadingUserInfo,
    String? userInfoError,
  }) {
    return PluginSettingsState(
      loading: loading ?? this.loading,
      error: error ?? this.error,
      sections: sections ?? this.sections,
      actions: actions ?? this.actions,
      values: values ?? this.values,
      userInfo: userInfo ?? this.userInfo,
      canShowUserInfo: canShowUserInfo ?? this.canShowUserInfo,
      loginSupported: loginSupported ?? this.loginSupported,
      accountStatus: accountStatus ?? this.accountStatus,
      loggingOut: loggingOut ?? this.loggingOut,
      loginTitle: loginTitle ?? this.loginTitle,
      loginSubtitle: loginSubtitle ?? this.loginSubtitle,
      detailSupported: detailSupported ?? this.detailSupported,
      loadingUserInfo: loadingUserInfo ?? this.loadingUserInfo,
      userInfoError: userInfoError ?? this.userInfoError,
    );
  }
}

typedef SettingsPluginCall = Future<UnifiedPluginResult> Function(
  String from,
  String fnPath, {
  bool suppressNeedLoginEvent,
});

Future<UnifiedPluginResult> _callSettingsPlugin(
  String from,
  String fnPath, {
  bool suppressNeedLoginEvent = false,
}) => callUnifiedComicPlugin(
  from: from,
  fnPath: fnPath,
  core: const {},
  suppressNeedLoginEvent: suppressNeedLoginEvent,
);

class PluginSettingsCubit extends Cubit<PluginSettingsState> {
  PluginSettingsCubit({SettingsPluginCall callPlugin = _callSettingsPlugin})
    : _callPlugin = callPlugin, super(const PluginSettingsState());

  final SettingsPluginCall _callPlugin;
  int _revision = 0;

  Future<void> load(String from, {bool afterLogout = false}) async {
    final revision = ++_revision;
    emit(state.copyWith(loading: true, error: ''));

    try {
      final settingsResponse = await _callPlugin(from, 'getSettingsBundle');
      final settingsEnvelope = UnifiedPluginEnvelope.fromMap(
        settingsResponse.data,
        source: settingsResponse.source,
      );
      final settingsSections = asJsonList(settingsEnvelope.scheme['sections'])
          .map((item) => asJsonMap(item))
          .toList();
      final values = asJsonMap(settingsEnvelope.data['values']);
      final canShowUserInfo = settingsEnvelope.data['canShowUserInfo'] == true;
      final loginSupported = await _resolveLoginSupported(
        from,
        settingsEnvelope.data,
      );

      List<Map<String, dynamic>> actions = const [];
      try {
        final capabilityResponse = await _callPlugin(from, 'getCapabilitiesBundle');
        final capabilityEnvelope = UnifiedPluginEnvelope.fromMap(
          capabilityResponse.data,
          source: capabilityResponse.source,
        );
        actions = asJsonList(capabilityEnvelope.scheme['actions'])
            .map((item) => asJsonMap(item))
            .where((item) => item['fnPath']?.toString() != 'dumpRuntimeInfo')
            .toList();
      } catch (_) {}

      if (isClosed || revision != _revision) return;
      final status = afterLogout
          ? PluginAccountStatus.loggedOut
          : switch (settingsEnvelope.data['loggedIn']) {
              true => PluginAccountStatus.loggedIn,
              false => PluginAccountStatus.loggedOut,
              _ when from == _bikaPluginId && canShowUserInfo =>
                PluginAccountStatus.checking,
              _ => PluginAccountStatus.unspecified,
            };
      final showProfile = canShowUserInfo && status != PluginAccountStatus.loggedOut;
      emit(
        state.copyWith(
          loading: false,
          error: '',
          sections: settingsSections,
          values: values,
          userInfo: const <String, dynamic>{},
          canShowUserInfo: showProfile,
          loadingUserInfo: false,
          accountStatus: status,
          loginSupported: loginSupported,
          loginTitle: _resolveLoginText(settingsEnvelope.data['loginTitle']),
          loginSubtitle: _resolveLoginText(
            settingsEnvelope.data['loginSubtitle'],
          ),
          detailSupported: settingsEnvelope.data['canShowDetail'] == true,
          userInfoError: '',
          actions: actions,
        ),
      );

      if (showProfile) {
        await loadUserInfo(from);
      }
    } catch (e) {
      logger.e(e);
      if (isClosed || revision != _revision) {
        return;
      }
      emit(
        state.copyWith(loading: false, error: normalizeSearchErrorMessage(e)),
      );
    }
  }

  /// 登录入口文案：插件可经 `loginTitle` / `loginSubtitle` 自定义，空白回退宿主默认。
  String _resolveLoginText(dynamic value) => value?.toString().trim() ?? '';

  /// 插件在 getSettingsBundle 的 data 中声明 `canLogin: true` 即支持登录。
  Future<bool> _resolveLoginSupported(
    String from,
    Map<String, dynamic> data,
  ) async {
    if (data['canLogin'] == true) {
      return true;
    }
    if (data.containsKey('canLogin')) {
      return false;
    }
    try {
      await _callPlugin(from, 'getLoginBundle');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> loadUserInfo(String from) async {
    if (state.loadingUserInfo) {
      return;
    }
    final revision = _revision;
    emit(state.copyWith(loadingUserInfo: true, userInfoError: ''));
    try {
      final response = await _callPlugin(
        from,
        'getUserInfoBundle',
        suppressNeedLoginEvent: state.loginSupported,
      );
      if (isClosed || revision != _revision) return;
      final envelope = UnifiedPluginEnvelope.fromMap(
        response.data,
        source: response.source,
      );
      final profileStatus = envelope.data['loggedIn'] ??
          asJsonMap(envelope.data['extern'])['loggedIn'];
      final status = switch (profileStatus) {
        true => PluginAccountStatus.loggedIn,
        false => PluginAccountStatus.loggedOut,
        _ when state.accountStatus == PluginAccountStatus.checking ||
            (from == _jmPluginId && state.accountStatus == PluginAccountStatus.unspecified) =>
          PluginAccountStatus.loggedIn,
        _ => state.accountStatus,
      };
      emit(
        state.copyWith(
          userInfo: asJsonMap(envelope.data),
          accountStatus: status,
          loadingUserInfo: false,
          userInfoError: '',
        ),
      );
    } on PluginUnauthorizedException catch (e) {
      if (isClosed || revision != _revision) return;
      emit(state.copyWith(
        loadingUserInfo: false,
        canShowUserInfo: !state.loginSupported,
        userInfo: const {},
        userInfoError: state.loginSupported ? '' : e.message,
        accountStatus: PluginAccountStatus.loggedOut,
      ));
    } catch (e, st) {
      logger.e(e, stackTrace: st);
      if (isClosed || revision != _revision) {
        return;
      }
      emit(
        state.copyWith(
          loadingUserInfo: false,
          userInfoError: t.plugin.userInfoLoadFailed,
        ),
      );
    }
  }

  Future<void> logout(String from) async {
    final action = state.logoutAction;
    if (action == null || state.loggingOut ||
        (state.loginSupported && state.accountStatus == PluginAccountStatus.loggedOut)) return;
    emit(state.copyWith(loggingOut: true));
    try {
      final result = await _callPlugin(
        from, action['fnPath'] as String, suppressNeedLoginEvent: true,
      );
      final data = asJsonMap(result.data['data']);
      if (result.data['ok'] == false || data['ok'] == false) {
        throw StateError((data['message'] ?? result.data['message'] ??
            t.plugin.accountLogout).toString());
      }
      if (!isClosed) await load(from, afterLogout: true);
    } finally {
      if (!isClosed) emit(state.copyWith(loggingOut: false));
    }
  }

  void saveFieldValue(String key, dynamic value) {
    if (key.isEmpty) {
      return;
    }
    emit(
      state.copyWith(
        values: Map<String, dynamic>.from(state.values)..[key] = value,
      ),
    );
  }
}
