import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../core/core.dart';
import 'views/console_view.dart';
import 'views/eq_studio_view.dart';
import 'views/settings_view.dart';
import 'widgets/device_sidebar.dart';
import 'widgets/studio_titlebar.dart';

/// Top-level Timbre desktop shell.
/// Composes the custom frameless titlebar, collapsible left device sidebar,
/// animated studio workspace tabs (Console / EQ Studio / Settings),
/// and [ShadToaster] feedback listener.
class EdifierStudioShell extends StatefulWidget {
  const EdifierStudioShell({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<EdifierStudioShell> createState() => _EdifierStudioShellState();
}

class _EdifierStudioShellState extends State<EdifierStudioShell> {
  StreamSubscription<AppNotice>? _noticeSub;

  @override
  void initState() {
    super.initState();
    _subscribeNotices();
  }

  @override
  void didUpdateWidget(covariant EdifierStudioShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _noticeSub?.cancel();
      _subscribeNotices();
    }
  }

  void _subscribeNotices() {
    _noticeSub = widget.controller.noticeStream.listen(_handleNotice);
  }

  void _handleNotice(AppNotice notice) {
    if (!mounted) return;
    final toaster = ShadToaster.maybeOf(context);
    if (toaster == null) return;

    final title = widget.controller.strings.appName;

    if (notice.severity == AppNoticeSeverity.error) {
      toaster.show(
        ShadToast.destructive(
          title: Text(title),
          description: Text(notice.message),
          duration: const Duration(seconds: 4),
        ),
      );
    } else {
      toaster.show(
        ShadToast(
          title: Text(title),
          description: Text(notice.message),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  void dispose() {
    _noticeSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final tokens = StudioThemeTokens.of(context);
        final isMaximized = widget.controller.windowService.isMaximized;
        final isWindows = widget.controller.windowService.isWindows;

        return Scaffold(
          backgroundColor: tokens.canvasBackground,
          body: Container(
            decoration: isWindows && !isMaximized
                ? BoxDecoration(
                    color: tokens.canvasBackground,
                    border: Border.all(color: tokens.hairlineBorder, width: 1),
                  )
                : BoxDecoration(color: tokens.canvasBackground),
            child: Column(
              children: [
                // Custom Frameless Desktop Titlebar
                StudioTitlebar(controller: widget.controller),

                // Main Studio Workspace (Sidebar + Active View)
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DeviceSidebar(controller: widget.controller),
                      Expanded(
                        child: ColoredBox(
                          color: tokens.canvasBackground,
                          // Zero-jump IndexedStack + hidden scrollbar gutter prevents any
                          // horizontal or vertical layout shift when switching studio tabs.
                          child: ScrollConfiguration(
                            behavior: ScrollConfiguration.of(context).copyWith(
                              scrollbars: false,
                            ),
                            child: IndexedStack(
                              index: widget.controller.activeTab.index,
                              children: <Widget>[
                                ConsoleView(
                                  key: const ValueKey<StudioTab>(StudioTab.console),
                                  controller: widget.controller,
                                ),
                                EqStudioView(
                                  key: const ValueKey<StudioTab>(StudioTab.eq),
                                  controller: widget.controller,
                                ),
                                SettingsView(
                                  key: const ValueKey<StudioTab>(StudioTab.settings),
                                  controller: widget.controller,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
