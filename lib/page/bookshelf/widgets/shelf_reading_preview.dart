import 'package:material_ui/material_ui.dart';
import 'package:zephyr/i18n/strings.g.dart';
import 'package:zephyr/main.dart';
import 'package:zephyr/service/download/download_task_repository.dart';
import 'package:zephyr/service/reader/comic_read_chapter_repository.dart';
import 'package:zephyr/ui/ui.dart';
import 'package:zephyr/widgets/comic_simplify_entry/comic_simplify_entry.dart';
import 'package:zephyr/widgets/comic_simplify_entry/comic_simplify_entry_info.dart';

typedef _ReadingSummary = ({
  int read, int? total, int? chapterPercent, DateTime? lastRead, String chapter,
});

/// 仅菜单打开时挂载；不在书架滚动或构建网格时查询历史。
class ShelfReadingPreview extends StatefulWidget {
  const ShelfReadingPreview({
    super.key, required this.source, required this.comicId,
    required this.downloaded, required this.detailed,
  });

  final String source;
  final String comicId;
  final bool downloaded;
  final bool detailed;

  @override
  State<ShelfReadingPreview> createState() => _ShelfReadingPreviewState();
}

class _ShelfReadingPreviewState extends State<ShelfReadingPreview> {
  late final _summary = _load();

  Future<_ReadingSummary> _load() async {
    final downloaded = widget.downloaded;
    final source = widget.source;
    final id = widget.comicId;
    final key = '$source:$id';
    final (record, progress) = await (
      database.histories.getByKey(key),
      database.readChapters.readProgress(source, id),
    ).wait;
    final history = record?.deleted == false ? record : null;
    var read = progress.length;
    var total = history?.chapterCount;
    if (downloaded) {
      final chapters = await const DownloadTaskRepository().downloadedChapterIds(from: source, comicId: id);
      total = chapters.length;
      read = chapters.where(progress.containsKey).length;
    } else if (total == null && history != null) {
      final follow = await database.follows.getByKey(key);
      if (follow != null && !follow.deleted) {
        total = follow.detectedChapterCount > 0 ? follow.detectedChapterCount : follow.lastChapterCount;
      }
    }
    return (
      read: read,
      total: total != null && total > 0 && total >= read ? total : null,
      chapterPercent: progress[history?.chapterId],
      lastRead: history?.lastReadAt,
      chapter: history?.chapterTitle.trim() ?? '',
    );
  }

  double _readFraction(_ReadingSummary data) {
    if (data.total case final total?) {
      return data.read / total;
    }
    return (data.chapterPercent ?? 0) / 100;
  }

  String _progressLabel(_ReadingSummary data) {
    if (data.total case final total?) {
      return t.comicInfo.readPercent(percent: formatReadPercent(data.read, total));
    }
    if (data.chapterPercent case final percent?) {
      return t.comicInfo.chapterReadPercent(percent: percent == 0 ? '<1' : percent);
    }
    return t.comicInfo.readChapterCount(count: data.read);
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.detailed;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: compact ? kDetailRowMaxWidth : double.infinity),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(compact ? 14 : kComicCardBorderRadius),
          child: FutureBuilder<_ReadingSummary>(
            future: _summary,
            builder: (context, snapshot) {
              final data = snapshot.data;
              final lastRead = data?.lastRead?.toLocal();
              final locale = MaterialLocalizations.of(context);
              return ColoredBox(
                color: Colors.black.withValues(alpha: .56),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: data == null ? 0 : _readFraction(data)),
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      builder: (_, width, fill) => FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: width,
                        child: fill,
                      ),
                      child: ColoredBox(color: context.calm.accent.withValues(alpha: .46)),
                    ),
                    if (data != null && (data.read > 0 || (data.total == null && data.lastRead != null)))
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Center(
                          child: Text(
                            [
                              _progressLabel(data),
                              if (lastRead != null)
                                '${t.comicFollow.lastRead}\n${locale.formatShortDate(lastRead)} ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(lastRead))}'
                              else
                                t.bookshelf.noHistory,
                              if (data.chapter.isNotEmpty) t.comicFollow.lastReadChapter(chapter: data.chapter),
                            ].join('\n'),
                            maxLines: 6,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white, height: 1.35,
                              fontSize: context.calmMetrics.caption,
                              fontWeight: FontWeight.w600,
                              shadows: const [Shadow(blurRadius: 3, color: Colors.black87)],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
