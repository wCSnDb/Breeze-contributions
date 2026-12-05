import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/i18n/strings.g.dart';
import 'package:zephyr/page/plugin_store/cubit/plugin_store_cubit.dart';
import 'package:zephyr/page/plugin_store/models/cloud_plugin_item.dart';
import 'package:zephyr/page/plugin_store/view/plugin_store_page.dart';
import 'package:zephyr/page/plugin_store/widgets/cloud_plugin_card.dart';
import 'package:zephyr/ui/ui.dart';

class _StoreCubit extends PluginStoreCubit {
  @override
  Future<void> loadCloudPlugins() async => setLoading(true);

  void setLoading(bool loading) => emit(state.copyWith(cloudLoading: loading));

  _StoreCubit() {
    emit(
      PluginStoreState(
        cloudPlugins: [
          for (var i = 0; i < 12; i++)
            CloudPluginItem.fromJson({'repo': 'owner/plugin-$i'}),
        ],
      ),
    );
  }
}

void main() {
  testWidgets('云端插件刷新时保留标题行和首张卡片的位置', (tester) async {
    final cubit = _StoreCubit();
    addTearDown(cubit.close);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<PluginStoreCubit>.value(
          value: cubit,
          child: const PluginStorePageContent(),
        ),
      ),
    );
    final refresh = find.descendant(
      of: find.byType(CalmSectionHeader),
      matching: find.byType(CalmIconButton),
    );
    final card = find.byType(CloudPluginCard).first;
    final bounds = tester.getRect(refresh);
    final offset = tester.getTopLeft(card);
    await tester.tap(refresh);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      find.descendant(
        of: refresh,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(tester.getRect(refresh), bounds);
    expect(tester.getTopLeft(card), offset);
    cubit.setLoading(false);
    await tester.pumpAndSettle();
    expect(tester.getRect(refresh), bounds);
    expect(tester.getTopLeft(card), offset);
  });

  testWidgets('插件商店列表延伸到屏幕底边，末项停在安全区上方', (tester) async {
    await LocaleSettings.setLocale(AppLocale.zhCn);
    addTearDown(LocaleSettings.useDeviceLocale);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<PluginStoreCubit>(
          create: (_) => _StoreCubit(),
          child: const PluginStorePageContent(),
        ),
      ),
    );

    final list = find.byType(ListView);
    expect(tester.getRect(list).bottom, 844);
    expect(tester.getRect(list).top, greaterThan(47));
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    expect(
      tester.getRect(find.byType(CloudPluginCard).last).bottom,
      lessThanOrEqualTo(844 - 34),
    );
  });
}
