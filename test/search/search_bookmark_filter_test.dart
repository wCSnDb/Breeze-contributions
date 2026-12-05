import 'package:flutter_test/flutter_test.dart';
import 'package:zephyr/object_box/model.dart';
import 'package:zephyr/page/search_bookmark/cubit/search_bookmark_cubit.dart';

void main() {
  test('本地搜索可匹配保存的词和锚点标题，并与图源筛选叠加', () {
    SearchBookmark bookmark(String source) => SearchBookmark(
      source: source,
      uniqueKey: source,
      keyword: 'Blue',
      anchorTitle: 'Summer',
      anchorComicId: '1',
      anchorPage: 1,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final first = bookmark('a');
    final state = SearchBookmarkState(
      items: [first, bookmark('b')],
      selectedSources: {'a'},
    );
    expect(state.visibleItems('blue'), [first]);
    expect(state.visibleItems('summer'), [first]);
    expect(state.visibleItems('missing'), isEmpty);
    expect(state.visibleItems(''), [first]);
  });
}
