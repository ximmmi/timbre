import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';

/// Collapsible monospace Live BLE Connection & Packet Log panel with timestamps,
/// color-coded packet level tags (TX/RX/PING/INFO/WARN/ERR), RSSI, and Clear action.
class BleLogPanel extends StatefulWidget {
  const BleLogPanel({
    super.key,
    required this.controller,
    this.initiallyExpanded = true,
  });

  final AppController controller;
  final bool initiallyExpanded;

  @override
  State<BleLogPanel> createState() => _BleLogPanelState();
}

class _BleLogPanelState extends State<BleLogPanel> {
  late bool _expanded;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = widget.controller.strings;
    final logs = widget.controller.logs;

    return Container(
      key: const Key('ble_log_panel'),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairlineBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header bar (click to collapse / expand)
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.terminal,
                      size: 15,
                      color: theme.colorScheme.foreground,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.bleDiagnostics,
                        style: theme.textTheme.small.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: tokens.elevatedSurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: tokens.hairlineBorder),
                      ),
                      child: Text(
                        '${logs.length}',
                        style: StudioUiHelpers.tabular(
                          theme.textTheme.muted.copyWith(fontSize: 11),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (logs.isNotEmpty)
                      ShadButton.ghost(
                        key: const Key('clear_ble_logs_button'),
                        size: ShadButtonSize.sm,
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        onPressed: widget.controller.clearBleLogs,
                        child: Text(
                          s.clearLogs,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Icon(
                      _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                      size: 16,
                      color: theme.colorScheme.mutedForeground,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Collapsible monospace terminal log list
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            sizeCurve: Curves.easeOutCubic,
            crossFadeState: _expanded
                ? CrossFadeState.showFirst
                : CrossFadeState.showSecond,
            secondChild: const SizedBox.shrink(),
            firstChild: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Container(
                height: 224,
                decoration: BoxDecoration(
                  color: tokens.canvasBackground,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: tokens.hairlineBorder, width: 1),
                ),
                child: logs.isEmpty
                    ? Center(
                        child: Text(
                          s.noLogsYet,
                          style: theme.textTheme.muted.copyWith(fontSize: 12),
                        ),
                      )
                    : ListView.separated(
                        controller: _scrollController,
                        padding: const EdgeInsets.all(10),
                        itemCount: logs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 5),
                        itemBuilder: (context, index) {
                          // Show newest entries first so live packet activity is always immediately visible.
                          final entry = logs[logs.length - 1 - index];
                          return _BleLogRow(entry: entry);
                        },
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BleLogRow extends StatelessWidget {
  const _BleLogRow({required this.entry});

  final BleLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final tagColor = switch (entry.level) {
      BleLogLevel.tx => isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
      BleLogLevel.rx => tokens.connectedStatus,
      BleLogLevel.heartbeat => tokens.demoAccent,
      BleLogLevel.warn => tokens.reconnectingStatus,
      BleLogLevel.error => theme.colorScheme.destructive,
      BleLogLevel.info => theme.colorScheme.mutedForeground,
    };

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Timestamp
        Text(
          entry.formattedTime,
          style: StudioUiHelpers.mono(
            theme.textTheme.muted,
            fontSize: 11,
            color: theme.colorScheme.mutedForeground.withValues(alpha: 0.78),
          ),
        ),
        const SizedBox(width: 8),

        // Level Tag
        Container(
          width: 40,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 1),
          decoration: BoxDecoration(
            color: tagColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            entry.levelTag,
            style: StudioUiHelpers.mono(
              theme.textTheme.small,
              fontSize: 10,
              color: tagColor,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 8),

        // Message + optional Hex payload & RSSI
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      entry.message,
                      style: StudioUiHelpers.mono(
                        theme.textTheme.small,
                        fontSize: 11.5,
                        color: theme.colorScheme.foreground,
                      ),
                    ),
                  ),
                  if (entry.rssi != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${entry.rssi} dBm',
                      style: StudioUiHelpers.mono(
                        theme.textTheme.muted,
                        fontSize: 10.5,
                        color: theme.colorScheme.mutedForeground,
                      ),
                    ),
                  ],
                ],
              ),
              if (entry.hexPayload != null && entry.hexPayload!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    entry.hexPayload!,
                    style: StudioUiHelpers.mono(
                      theme.textTheme.muted,
                      fontSize: 10.5,
                      color: theme.colorScheme.mutedForeground.withValues(alpha: 0.85),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
