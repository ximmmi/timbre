import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';

/// Opens the reactive GitHub Releases update modal for [controller].
Future<void> showTimbreUpdateDialog(
  BuildContext context, {
  required AppController controller,
}) {
  return showShadDialog<void>(
    context: context,
    builder: (_) => UpdateDialog(controller: controller),
  );
}

/// Interactive GitHub Releases update modal showing version delta, release notes,
/// live streaming download progress with MB readout, and 1-click install / Releases fallback.
class UpdateDialog extends StatelessWidget {
  const UpdateDialog({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final theme = ShadTheme.of(context);
        final tokens = StudioThemeTokens.of(context);
        final s = controller.strings;
        final state = controller.updateState;
        final release = state.latestRelease;
        final asset = release?.recommendedAsset;
        final phase = state.phase;
        final isDownloading = phase == UpdatePhase.downloading;
        final isDownloaded = phase == UpdatePhase.downloaded;
        final isApplying = phase == UpdatePhase.applying;

        final notesText = (release != null && release.body.trim().isNotEmpty)
            ? release.body.trim()
            : s.noReleaseNotes;
        final targetTag = release?.tagName ?? AppMetadata.versionTag;
        final releasesUrl = release?.htmlUrl ?? AppMetadata.releasesUrl;

        return ShadDialog(
          key: const Key('update_dialog'),
          constraints: const BoxConstraints(maxWidth: 500),
          title: Row(
            children: [
              Icon(
                LucideIcons.sparkles,
                size: 16,
                color: theme.colorScheme.foreground,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.updateDialogTitle,
                  style: theme.textTheme.h4.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: tokens.elevatedSurface,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: tokens.hairlineBorder, width: 1),
                ),
                child: Text(
                  'v${state.currentVersion} → $targetTag',
                  style: StudioUiHelpers.mono(
                    theme.textTheme.small,
                    fontSize: 11.5,
                    color: theme.colorScheme.foreground,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          actions: [
            ShadButton.outline(
              key: const Key('update_open_releases_button'),
              size: ShadButtonSize.sm,
              leading: const Icon(LucideIcons.externalLink, size: 13),
              onPressed: () => controller.openExternalUrl(releasesUrl),
              child: Text(
                s.aboutReleasesButton,
                style: const TextStyle(fontSize: 12),
              ),
            ),
            if (isDownloading)
              ShadButton.outline(
                key: const Key('update_cancel_download_button'),
                size: ShadButtonSize.sm,
                onPressed: controller.cancelUpdateDownload,
                child: Text(
                  s.cancelDownload,
                  style: const TextStyle(fontSize: 12),
                ),
              )
            else
              ShadButton.outline(
                key: const Key('update_close_button'),
                size: ShadButtonSize.sm,
                enabled: !isApplying,
                onPressed: () {
                  controller.dismissUpdate();
                  Navigator.of(context).pop();
                },
                child: Text(
                  s.cancel,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            if (isDownloaded)
              ShadButton(
                key: const Key('update_apply_button'),
                size: ShadButtonSize.sm,
                leading: const Icon(LucideIcons.rotateCw, size: 13),
                onPressed: controller.applyDownloadedUpdate,
                child: Text(
                  s.applyUpdateNow,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                ),
              )
            else if (asset != null)
              ShadButton(
                key: const Key('update_download_button'),
                size: ShadButtonSize.sm,
                enabled: !isDownloading && !isApplying,
                leading: Icon(
                  isDownloading || isApplying
                      ? LucideIcons.loaderCircle
                      : LucideIcons.download,
                  size: 13,
                ),
                onPressed: controller.downloadUpdate,
                child: Text(
                  isApplying
                      ? s.applyingUpdate
                      : (isDownloading ? s.downloadingUpdate : s.downloadAndInstall),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Release title + asset badge if present
                Row(
                  children: [
                    Text(
                      s.releaseNotesTitle,
                      style: theme.textTheme.small.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (asset != null) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${asset.name} (${StudioUiHelpers.formatBytes(asset.sizeBytes)})',
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: StudioUiHelpers.mono(
                            theme.textTheme.muted,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),

                // Scrollable release notes box
                Container(
                  constraints: const BoxConstraints(minHeight: 84, maxHeight: 200),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: tokens.canvasBackground,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: tokens.hairlineBorder, width: 1),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      notesText,
                      style: theme.textTheme.small.copyWith(
                        fontSize: 12.5,
                        height: 1.55,
                        color: theme.colorScheme.foreground,
                      ),
                    ),
                  ),
                ),

                // Live download / apply progress bar
                if (isDownloading || isDownloaded || isApplying) ...[
                  const SizedBox(height: 14),
                  _DownloadProgressBar(
                    state: state,
                    strings: s,
                  ),
                ],

                // Missing platform asset fallback notice
                if (release != null && asset == null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                    decoration: BoxDecoration(
                      color: tokens.subtleSurface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: tokens.hairlineBorder, width: 1),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.info,
                          size: 14,
                          color: theme.colorScheme.mutedForeground,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s.updateNoPlatformAsset,
                            style: theme.textTheme.muted.copyWith(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Error feedback strip
                if (phase == UpdatePhase.error) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('update_error_banner'),
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.destructive.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: theme.colorScheme.destructive.withValues(alpha: 0.35),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.circleAlert,
                          size: 14,
                          color: theme.colorScheme.destructive,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            state.errorMessage?.isNotEmpty == true
                                ? state.errorMessage!
                                : s.updateDownloadFailed,
                            style: theme.textTheme.small.copyWith(
                              fontSize: 11.5,
                              color: theme.colorScheme.destructive,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DownloadProgressBar extends StatelessWidget {
  const _DownloadProgressBar({
    required this.state,
    required this.strings,
  });

  final UpdateState state;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final progress = state.phase == UpdatePhase.downloaded ||
            state.phase == UpdatePhase.applying
        ? 1.0
        : state.downloadProgress.clamp(0.0, 1.0);
    final percent = (progress * 100).round();

    final statusLabel = switch (state.phase) {
      UpdatePhase.applying => strings.applyingUpdate,
      UpdatePhase.downloaded => strings.applyUpdateNow,
      _ => strings.downloadingUpdate,
    };

    final bytesLabel = state.totalBytes > 0
        ? '${StudioUiHelpers.formatBytes(state.receivedBytes)} / ${StudioUiHelpers.formatBytes(state.totalBytes)} · $percent%'
        : (state.receivedBytes > 0
            ? StudioUiHelpers.formatBytes(state.receivedBytes)
            : '$percent%');

    return Column(
      key: const Key('update_progress_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                statusLabel,
                style: theme.textTheme.small.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              bytesLabel,
              style: StudioUiHelpers.mono(
                theme.textTheme.muted,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        LayoutBuilder(
          builder: (context, constraints) {
            return Container(
              height: 6,
              decoration: BoxDecoration(
                color: tokens.elevatedSurface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: tokens.hairlineBorder, width: 0.7),
              ),
              alignment: Alignment.centerLeft,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                width: (constraints.maxWidth * progress).clamp(0.0, constraints.maxWidth),
                height: 6,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
