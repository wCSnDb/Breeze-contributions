import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zephyr/ui/ui.dart';

class MobileTabScaffold extends StatefulWidget {
  const MobileTabScaffold({
    super.key,
    required this.pages,
    required this.items,
    required this.index,
    required this.onChanged,
    required this.exitOnBack,
  }) : assert(items.length == pages.length);

  final List<Widget> pages;
  final List<CalmNavItem> items;
  final int index;
  final ValueChanged<int> onChanged;
  final bool exitOnBack;

  @override
  State<MobileTabScaffold> createState() => _MobileTabScaffoldState();
}

class _MobileTabScaffoldState extends State<MobileTabScaffold> {
  late final _pages = PageController(initialPage: widget.index, keepPage: false);
  late final _navigators = List.generate(
    widget.pages.length,
    (_) => GlobalKey<NavigatorState>(),
  );

  @override
  void didUpdateWidget(MobileTabScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(widget.index);
    } else {
      _pages.animateToPage(widget.index, duration: kTabScrollDuration, curve: Curves.ease);
    }
  }

  void _select(int index) {
    if (index == widget.index) {
      _navigators[index].currentState?.popUntil(ModalRoute.withName(Navigator.defaultRouteName));
    } else {
      widget.onChanged(index);
    }
  }

  Future<void> _back() async {
    final index = widget.index;
    final navigator = _navigators[index].currentState;
    if (navigator != null && await navigator.maybePop()) return;
    if (!mounted || index != widget.index) return;
    if (index != 0) {
      widget.onChanged(0);
    } else if (widget.exitOnBack) {
      await SystemNavigator.pop();
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.calm;
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : kTabScrollDuration;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: c.bg,
        body: PageView.builder(
          controller: _pages,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: widget.pages.length,
          itemBuilder: (context, index) => ExcludeFocus(
            excluding: index != widget.index,
            child: TickerMode(
              enabled: index == widget.index,
              child: _TabNavigator(
                navigatorKey: _navigators[index],
                child: widget.pages[index],
              ),
            ),
          ),
        ),
        bottomNavigationBar: ColoredBox(
          color: c.surface,
          child: Stack(
            children: [
              BottomNavigationBar(
                type: BottomNavigationBarType.fixed,
                elevation: 0,
                backgroundColor: c.surface,
                selectedItemColor: c.accent,
                unselectedItemColor: c.text3,
                selectedFontSize: 12,
                unselectedFontSize: 12,
                currentIndex: widget.index,
                onTap: _select,
                items: [
                  for (final item in widget.items)
                    BottomNavigationBarItem(
                      icon: Icon(item.icon),
                      activeIcon: Icon(item.activeIcon ?? item.icon),
                      label: item.label,
                    ),
                ],
              ),
              IgnorePointer(
                child: AnimatedAlign(
                  duration: duration,
                  curve: Curves.ease,
                  heightFactor: 1,
                  alignment: AlignmentDirectional(
                    2 * widget.index / (widget.items.length - 1) - 1, -1,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: 1 / widget.items.length,
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: c.accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Keep each visited tab's routes, scroll position and local history on return.
class _TabNavigator extends StatefulWidget {
  const _TabNavigator({required this.navigatorKey, required this.child});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<_TabNavigator> createState() => _TabNavigatorState();
}

class _TabNavigatorState extends State<_TabNavigator>
    with AutomaticKeepAliveClientMixin {
  late final _heroController = MaterialApp.createMaterialHeroController();

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return MediaQuery.removePadding(
      context: context,
      removeBottom: true,
      child: HeroControllerScope(
        controller: _heroController,
        child: Navigator(
          key: widget.navigatorKey,
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => widget.child,
          ),
        ),
      ),
    );
  }
}
