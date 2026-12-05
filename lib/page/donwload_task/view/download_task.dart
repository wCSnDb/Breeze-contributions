import 'package:auto_route/annotations.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:zephyr/object_box/model.dart';
import 'package:zephyr/page/search/widget/searchable_list_scaffold.dart';
import 'package:zephyr/page/donwload_task/bloc/dowload_task_bloc.dart';
import 'package:zephyr/i18n/strings.g.dart';
import 'package:zephyr/service/download/download_queue_manager.dart';
import 'package:zephyr/service/download/download_task_progress.dart';
import 'package:zephyr/ui/ui.dart';
import 'package:zephyr/widgets/toast.dart';
import 'package:zephyr/main.dart';

@RoutePage()
class DownloadTaskPage extends StatelessWidget {
  const DownloadTaskPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => DowloadTaskBloc()..add(DowloadTaskEvent.started()),
      child: const _DownloadTaskView(),
    );
  }
}

enum _TaskSort {
  oldest(Icons.arrow_upward_rounded),
  newest(Icons.arrow_downward_rounded),
  title(Icons.sort_by_alpha_rounded);

  const _TaskSort(this.icon);
  final IconData icon;
}

class _DownloadTaskView extends StatefulWidget {
  const _DownloadTaskView();
  @override
  State<_DownloadTaskView> createState() => _DownloadTaskViewState();
}

class _DownloadTaskViewState extends State<_DownloadTaskView> {
  _TaskSort _queueSort = _TaskSort.oldest;
  _TaskSort _historySort = _TaskSort.newest;
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final labels = {
      _TaskSort.oldest: t.searchBookmark.sortOldest,
      _TaskSort.newest: t.searchBookmark.sortNewest,
      _TaskSort.title: t.download.sortComicName,
    };
    return SearchableListScaffold(
      title: t.download.title,
      builder: (context, query) => CalmControlledTabs(
        length: 2,
        index: _tab,
        builder: (context, controller) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    CalmSegmentedTabBar<int>(
                      controller: controller,
                      options: [
                        (
                          value: 0,
                          label: t.download.queue,
                          icon: Icons.download_rounded,
                        ),
                        (
                          value: 1,
                          label: t.download.completed,
                          icon: Icons.history_rounded,
                        ),
                      ],
                      onChanged: (index) => setState(() => _tab = index),
                    ),
                    CalmSortMenu<_TaskSort>(
                      label: labels[_tab == 0 ? _queueSort : _historySort]!,
                      entries: [
                        for (final sort in _TaskSort.values)
                          CalmPopupMenuEntry.item(
                            value: sort,
                            label: labels[sort]!,
                            icon: sort.icon,
                          ),
                      ],
                      onSelected: (sort) => setState(() {
                        if (_tab == 0) {
                          _queueSort = sort;
                        } else {
                          _historySort = sort;
                        }
                      }),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: controller,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  BlocBuilder<DowloadTaskBloc, DowloadTaskState>(
                    builder: (context, state) => state.when(
                      initial: () => const Center(child: CalmLoading()),
                      loaded: (tasks, _) => _TaskList(
                        tasks: tasks,
                        sort: _queueSort,
                        query: query,
                      ),
                    ),
                  ),
                  _CompletedTasks(sort: _historySort, query: query),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompletedTasks extends StatefulWidget {
  const _CompletedTasks({required this.sort, required this.query});
  final _TaskSort sort;
  final String query;
  @override
  State<_CompletedTasks> createState() => _CompletedTasksState();
}

class _CompletedTasksState extends State<_CompletedTasks> {
  late final _history = database.downloadTasks.watchCompleted();

  @override
  Widget build(BuildContext context) => StreamBuilder<List<DownloadTask>>(
    stream: _history,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: CalmEmptyState(
            icon: Icons.error_outline_rounded,
            title: t.common.loadingFailed,
          ),
        );
      }
      if (!snapshot.hasData) return const Center(child: CalmLoading());
      // 取消中的任务也会暂时设置 isCompleted，不能作为成功记录展示。
      return _TaskList(
        tasks: snapshot.requireData
            .where((task) => task.taskInfo?.stateCode == 'completed')
            .toList(),
        sort: widget.sort,
        query: widget.query,
        history: true,
      );
    },
  );
}

class _TaskList extends StatelessWidget {
  const _TaskList({
    required this.tasks,
    required this.sort,
    required this.query,
    this.history = false,
  });
  final List<DownloadTask> tasks;
  final _TaskSort sort;
  final String query;
  final bool history;

  @override
  Widget build(BuildContext context) {
    final visible =
        tasks
            .where(
              (task) =>
                  query.isEmpty ||
                  _chapterTaskTitle(task).toLowerCase().contains(query),
            )
            .toList()
          ..sort((a, b) {
            if (a.isDownloading != b.isDownloading) {
              return a.isDownloading ? -1 : 1;
            }
            if (sort == _TaskSort.title) {
              final byTitle = a.comicName.toLowerCase().compareTo(
                b.comicName.toLowerCase(),
              );
              if (byTitle != 0) return byTitle;
            }
            return sort == _TaskSort.newest
                ? b.id.compareTo(a.id)
                : a.id.compareTo(b.id);
          });
    if (visible.isEmpty) {
      return Center(
        child: CalmEmptyState(
          icon: query.isNotEmpty
              ? Icons.search_off_rounded
              : Icons.download_outlined,
          title: query.isNotEmpty
              ? t.search.noResults
              : history
              ? t.download.noCompletedTasks
              : t.download.noTasks,
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: visible.length,
      itemBuilder: (context, i) {
        final task = visible[i];
        if (task.isDownloading) {
          return _DownloadingTaskTile(key: ValueKey(task.id), task: task);
        }
        return _InactiveTaskTile(
          key: ValueKey(task.id),
          task: task,
          onRetry: task.taskInfo?.stateCode == 'failed'
              ? () => DownloadQueueManager.instance.retryTask(task.id)
              : null,
          onDelete: () {
            context.read<DowloadTaskBloc>().add(
              DowloadTaskEvent.taskDeleted(task.id),
            );
            showInfoToast(t.download.taskDeleted);
          },
        );
      },
    ).withWindowsWheel();
  }
}

class _DownloadingTaskTile extends StatelessWidget {
  final DownloadTask task;

  const _DownloadingTaskTile({required super.key, required this.task});

  @override
  Widget build(BuildContext context) {
    final c = context.calm;
    final m = context.calmMetrics;
    final payload = task.taskInfo;
    final progress = payload == null
        ? null
        : downloadTaskPayloadProgressFraction(payload);
    final progressMessage = payload == null
        ? ''
        : downloadTaskPayloadProgressMessage(payload);
    // 任务状态和 checkpoint 进度是分开写入的。下载中只显示结构化进度，
    // 避免两次数据库更新之间蓝色状态文字短暂出现造成闪烁。
    final statusMessage = progressMessage.isEmpty ? task.status : '';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 5, 16, 5),
      child: CalmCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: m.isMobile ? 36 : 32,
              height: m.isMobile ? 36 : 32,
              decoration: BoxDecoration(
                color: c.accentSoft,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: SizedBox(
                width: m.isMobile ? 18 : 15,
                height: m.isMobile ? 18 : 15,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  strokeCap: StrokeCap.round,
                  value: progress,
                  valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                  backgroundColor: c.accent.withValues(alpha: 0.18),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _taskTitle(context, task),
                  if (statusMessage.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      statusMessage,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textHeightBehavior: kCalmTextHeightBehavior,
                      strutStyle: calmStrut(m.caption),
                      style: TextStyle(
                        fontSize: m.caption,
                        color: c.accent,
                        height: 1.2,
                        leadingDistribution: TextLeadingDistribution.even,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                  if (progressMessage.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      progressMessage,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textHeightBehavior: kCalmTextHeightBehavior,
                      strutStyle: calmStrut(m.caption),
                      style: TextStyle(
                        fontSize: m.caption,
                        color: c.text2,
                        height: 1.2,
                        leadingDistribution: TextLeadingDistribution.even,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                  if (progress != null) ...[
                    const SizedBox(height: 7),
                    CalmProgressBar(value: progress, height: 4),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            CalmIconButton(
              icon: Icons.close_rounded,
              tooltip: t.download.cancelTask,
              onPressed: () => _confirmCancel(context),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmCancel(BuildContext context) async {
    final bloc = context.read<DowloadTaskBloc>();
    final confirmed = await showCalmDialog<bool>(
      context,
      title: t.download.cancelTask,
      icon: Icons.cancel_outlined,
      tone: CalmTone.danger,
      bodyBuilder: (dialogContext) => Text(
        t.download.cancelTaskConfirm(comicName: task.comicName),
        style: TextStyle(
          fontSize: dialogContext.calmMetrics.body,
          color: dialogContext.calm.text2,
          height: 1.5,
        ),
      ),
      actionsBuilder: (dialogContext) => [
        CalmButton(
          label: t.common.cancel,
          variant: CalmButtonVariant.ghost,
          onPressed: () => Navigator.of(dialogContext).pop(false),
        ),
        CalmButton(
          label: t.common.ok,
          variant: CalmButtonVariant.danger,
          onPressed: () => Navigator.of(dialogContext).pop(true),
        ),
      ],
    );
    if (confirmed == true) {
      bloc.add(const DowloadTaskEvent.cancelCurrentTask());
    }
  }
}

class _InactiveTaskTile extends StatelessWidget {
  final DownloadTask task;
  final VoidCallback? onRetry;
  final VoidCallback onDelete;

  const _InactiveTaskTile({
    required super.key,
    required this.task,
    this.onRetry,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.calm;
    final m = context.calmMetrics;
    final payload = task.taskInfo;
    final completed = task.isCompleted;
    final progressMessage = completed || payload == null
        ? ''
        : downloadTaskPayloadProgressMessage(payload);
    final statusMessage = completed
        ? t.download.completed
        : task.status == progressMessage
        ? ''
        : task.status;
    final failed = payload?.stateCode == 'failed';
    final failureMessage = failed ? payload?.lastErrorMessage.trim() ?? '' : '';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 5, 16, 5),
      child: CalmCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: m.isMobile ? 36 : 32,
              height: m.isMobile ? 36 : 32,
              decoration: BoxDecoration(
                color: completed
                    ? c.accentSoft
                    : failed
                    ? c.dangerSoft
                    : c.warningSoft,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                completed
                    ? Icons.check_rounded
                    : failed
                    ? Icons.error_outline_rounded
                    : Icons.hourglass_empty_rounded,
                size: m.isMobile ? 20 : 16,
                color: completed
                    ? c.accent
                    : failed
                    ? c.danger
                    : c.warning,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _taskTitle(context, task),
                  if (statusMessage.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      statusMessage,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textHeightBehavior: kCalmTextHeightBehavior,
                      strutStyle: calmStrut(m.caption),
                      style: TextStyle(
                        fontSize: m.caption,
                        color: c.text3,
                        height: 1.2,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ],
                  if (progressMessage.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      progressMessage,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textHeightBehavior: kCalmTextHeightBehavior,
                      strutStyle: calmStrut(m.caption),
                      style: TextStyle(
                        fontSize: m.caption,
                        color: c.text2,
                        height: 1.2,
                        leadingDistribution: TextLeadingDistribution.even,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                  if (failureMessage.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _showDownloadFailureDetails(
                          context,
                          failureMessage,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CalmBadge(
                              label: t.common.detail,
                              tone: CalmBadgeTone.danger,
                              icon: Icons.info_outline_rounded,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                failureMessage,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: m.caption,
                                  color: c.danger,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (onRetry != null)
              CalmIconButton(
                icon: Icons.refresh_rounded,
                tooltip: t.common.retry,
                onPressed: onRetry,
              ),
            const SizedBox(width: 4),
            CalmIconButton(
              icon: Icons.delete_outline_rounded,
              tooltip: t.common.delete,
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

/// 单行任务标题：漫画名 + 章节名（宽度不足时省略，不再撑高整张卡片）。
Widget _taskTitle(BuildContext context, DownloadTask task) {
  final c = context.calm;
  final m = context.calmMetrics;
  return Text(
    _chapterTaskTitle(task),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    textHeightBehavior: kCalmTextHeightBehavior,
    strutStyle: calmStrut(m.bodyLarge),
    style: TextStyle(
      fontSize: m.bodyLarge,
      fontWeight: FontWeight.w600,
      color: c.text,
      height: 1.25,
      leadingDistribution: TextLeadingDistribution.even,
    ),
  );
}

/// 单章节任务标题：漫画名 + 章节名（老任务无章节名时只显示漫画名）。
String _chapterTaskTitle(DownloadTask task) {
  String? chapterTitle;
  try {
    chapterTitle = task.taskInfo?.chapterRef.title.trim();
  } catch (e, st) {
    logger.e(e, stackTrace: st);
    chapterTitle = null;
  }
  if (chapterTitle == null || chapterTitle.isEmpty) return task.comicName;
  return '${task.comicName} $chapterTitle';
}

void _showDownloadFailureDetails(BuildContext context, String message) {
  showCalmDialog<void>(
    context,
    title: t.download.notificationFailedTitle,
    icon: Icons.error_outline_rounded,
    tone: CalmTone.danger,
    maxWidth: 720,
    bodyBuilder: (dialogContext) => SelectableText(
      message,
      style: TextStyle(
        fontSize: dialogContext.calmMetrics.bodyCompact,
        color: dialogContext.calm.text2,
        height: 1.5,
      ),
    ),
    actionsBuilder: (dialogContext) => [
      CalmButton(
        label: t.common.ok,
        variant: CalmButtonVariant.primary,
        onPressed: () => Navigator.of(dialogContext).pop(),
      ),
    ],
  );
}
