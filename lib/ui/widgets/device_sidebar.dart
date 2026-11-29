import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';
import 'cached_speaker_image.dart';

/// Collapsible left device sidebar listing active, saved, and discovered Edifier speakers
/// with cached thumbnails, connection badges, RSSI signal indicators, single header Scan CTA,
/// and the single authoritative Live/Demo mode toggle in the footer.
class DeviceSidebar extends StatefulWidget {
  const DeviceSidebar({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<DeviceSidebar> createState() => _DeviceSidebarState();
}

class _DeviceSidebarState extends State<DeviceSidebar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scanSpin;
  final TextEditingController _filterController = TextEditingController();
  String _filterQuery = '';

  @override
  void initState() {
    super.initState();
    _scanSpin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _syncScanAnimation();
  }

  @override
  void didUpdateWidget(covariant DeviceSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncScanAnimation();
  }

  void _syncScanAnimation() {
    if (widget.controller.isScanning) {
      if (!_scanSpin.isAnimating) {
        _scanSpin.repeat();
      }
    } else {
      _scanSpin.stop();
      _scanSpin.value = 0;
    }
  }

  @override
  void dispose() {
    _scanSpin.dispose();
    _filterController.dispose();
    super.dispose();
  }

  /// Uses the controller's unified visibleDevices list (which always keeps
  /// connected and saved/known speakers visible even when not advertising).
  List<DiscoveredSpeaker> _resolveVisibleDevices() {
    return widget.controller.visibleDevices;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    _syncScanAnimation();

    final tokens = StudioThemeTokens.of(context);
    final collapsed = controller.settings.sidebarCollapsed;

    return AnimatedContainer(
      key: const Key('device_sidebar'),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: collapsed ? 68 : 252,
      decoration: BoxDecoration(
        color: tokens.sidebarBackground,
        border: Border(
          right: BorderSide(color: tokens.hairlineBorder, width: 1),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 150;
          return isCompact
              ? _buildCollapsedBody(context)
              : _buildExpandedBody(context);
        },
      ),
    );
  }

  Widget _buildCollapsedBody(BuildContext context) {
    final controller = widget.controller;
    final s = controller.strings;
    final devices = _resolveVisibleDevices();
    final activeId = controller.deviceState.device?.deviceId;
    final tokens = StudioThemeTokens.of(context);
    final theme = ShadTheme.of(context);

    return Column(
      children: [
        const SizedBox(height: 12),
        ShadTooltip(
          builder: (_) => Text(controller.isScanning ? s.stopScan : s.scanDevices),
          child: ShadIconButton.outline(
            key: const Key('sidebar_scan_button'),
            width: 40,
            height: 40,
            onPressed: controller.isScanning
                ? controller.stopScan
                : () => controller.startScan(),
            icon: RotationTransition(
              turns: _scanSpin,
              child: const Icon(LucideIcons.radar, size: 16),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
            itemCount: devices.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final device = devices[index];
              final model = controller.catalog.byId(device.matchedModelId);
              final savedColor = model != null
                  ? controller.settings.selectedColorByModel[model.id]
                  : null;
              final variant = model?.variantById(savedColor);
              final isSelected = activeId == device.deviceId;
              final isLiveConnected = controller.isDeviceConnected(device);
              final label = model?.localizedName(s.languageCode) ?? device.advertisedName;

              return ShadTooltip(
                builder: (_) => Text(label),
                child: _CollapsedDeviceTile(
                  key: Key('device_tile_${device.deviceId}'),
                  imageCache: controller.imageCache,
                  imageUrl: variant?.effectiveThumbnailUrl,
                  finishHex: variant?.hexColor,
                  shortName: model?.shortName ?? 'ED',
                  selected: isSelected,
                  connected: isLiveConnected,
                  onTap: () => controller.connectDevice(device),
                ),
              );
            },
          ),
        ),
        Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: ShadTooltip(
            builder: (_) => Text(
              controller.isDemoMode ? s.liveHardwareMode : s.demoMode,
            ),
            child: ShadIconButton.ghost(
              key: const Key('demo_mode_toggle'),
              width: 40,
              height: 36,
              onPressed: () => controller.setDemoMode(!controller.isDemoMode),
              icon: Icon(
                controller.isDemoMode ? LucideIcons.sparkles : LucideIcons.bluetooth,
                size: 16,
                color: controller.isDemoMode
                    ? tokens.demoAccent
                    : theme.colorScheme.mutedForeground,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildExpandedBody(BuildContext context) {
    final controller = widget.controller;
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = controller.strings;
    final allDevices = _resolveVisibleDevices();
    final query = _filterQuery.trim().toLowerCase();
    final devices = query.isEmpty
        ? allDevices
        : allDevices.where((d) {
            final model = controller.catalog.byId(d.matchedModelId);
            final hay = [
              d.advertisedName,
              d.displayAddress,
              model?.nameZh ?? '',
              model?.nameEn ?? '',
              model?.shortName ?? '',
              model?.series ?? '',
            ].join(' ').toLowerCase();
            return hay.contains(query);
          }).toList(growable: false);
    final activeDeviceId = controller.deviceState.device?.deviceId;
    final isConnected = controller.deviceState.isConnected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Sidebar Header (single authoritative Scan button)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  s.sidebarTitle,
                  style: theme.textTheme.small.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.foreground,
                  ),
                ),
              ),
              ShadButton.outline(
                key: const Key('sidebar_scan_button'),
                size: ShadButtonSize.sm,
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                leading: RotationTransition(
                  turns: _scanSpin,
                  child: const Icon(LucideIcons.radar, size: 13),
                ),
                onPressed: controller.isScanning
                    ? controller.stopScan
                    : () => controller.startScan(),
                child: Text(
                  controller.isScanning ? s.stopScan : s.scanDevices,
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),

        Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),

        // Quick search filter when catalog lists many speakers
        if (allDevices.length > 8)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 2),
            child: ShadInput(
              key: const Key('sidebar_filter_input'),
              controller: _filterController,
              placeholder: Text(
                s.isZh ? '筛选型号 (如 N300 / M60 / MR3)' : 'Filter models (N300, M60...)',
                style: const TextStyle(fontSize: 11.5),
              ),
              leading: Icon(
                LucideIcons.search,
                size: 13,
                color: theme.colorScheme.mutedForeground,
              ),
              trailing: _filterQuery.isNotEmpty
                  ? GestureDetector(
                      onTap: () {
                        _filterController.clear();
                        setState(() => _filterQuery = '');
                      },
                      child: Icon(
                        LucideIcons.x,
                        size: 13,
                        color: theme.colorScheme.mutedForeground,
                      ),
                    )
                  : null,
              onChanged: (v) => setState(() => _filterQuery = v),
            ),
          ),

        // Section subtitle row
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  controller.isDemoMode
                      ? s.demoDevices
                      : (isConnected ? s.connectedSpeaker : s.discoveredDevices),
                  style: theme.textTheme.muted.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                '${devices.length}',
                style: StudioUiHelpers.tabular(
                  theme.textTheme.muted.copyWith(fontSize: 11),
                ),
              ),
            ],
          ),
        ),

        // Device list or clean empty state (NEVER shown while connected)
        Expanded(
          child: devices.isEmpty && !isConnected
              ? _SidebarEmptyState(controller: controller)
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
                  itemCount: devices.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final device = devices[index];
                    final model = controller.catalog.byId(device.matchedModelId);
                    final savedColor = model != null
                        ? controller.settings.selectedColorByModel[model.id]
                        : null;
                    final variant = model?.variantById(savedColor);
                    final isSelected = activeDeviceId == device.deviceId;
                    final isLiveConnected = controller.isDeviceConnected(device);
                    final isConnecting = controller.isDeviceConnecting(device);

                    return _SpeakerDeviceTile(
                      key: Key('device_tile_${device.deviceId}'),
                      device: device,
                      model: model,
                      variant: variant,
                      imageCache: controller.imageCache,
                      strings: s,
                      selected: isSelected,
                      connected: isLiveConnected,
                      connecting: isConnecting,
                      onTap: () => controller.connectDevice(device),
                    );
                  },
                ),
        ),

        // Footer: Single authoritative Live / Demo segmented switcher (no duplicate refresh icon!)
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: tokens.hairlineBorder, width: 1),
            ),
          ),
          child: _ModeSegmentedSwitch(
            key: const Key('demo_mode_toggle'),
            isDemo: controller.isDemoMode,
            liveLabel: s.isZh ? s.liveHardwareMode : 'Live',
            demoLabel: s.isZh ? s.demoMode : 'Demo',
            onSelectDemo: (demo) => controller.setDemoMode(demo),
          ),
        ),
      ],
    );
  }
}

class _ModeSegmentedSwitch extends StatelessWidget {
  const _ModeSegmentedSwitch({
    super.key,
    required this.isDemo,
    required this.liveLabel,
    required this.demoLabel,
    required this.onSelectDemo,
  });

  final bool isDemo;
  final String liveLabel;
  final String demoLabel;
  final ValueChanged<bool> onSelectDemo;

  @override
  Widget build(BuildContext context) {
    final tokens = StudioThemeTokens.of(context);

    return Container(
      height: 34,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.canvasBackground,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: tokens.hairlineBorder, width: 1),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ModeSegmentItem(
              key: const Key('mode_segment_live'),
              icon: LucideIcons.bluetooth,
              label: liveLabel,
              selected: !isDemo,
              accentDemo: false,
              onTap: () => onSelectDemo(false),
            ),
          ),
          const SizedBox(width: 3),
          Expanded(
            child: _ModeSegmentItem(
              key: const Key('mode_segment_demo'),
              icon: LucideIcons.sparkles,
              label: demoLabel,
              selected: isDemo,
              accentDemo: true,
              onTap: () => onSelectDemo(true),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeSegmentItem extends StatefulWidget {
  const _ModeSegmentItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.accentDemo,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool accentDemo;
  final VoidCallback onTap;

  @override
  State<_ModeSegmentItem> createState() => _ModeSegmentItemState();
}

class _ModeSegmentItemState extends State<_ModeSegmentItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);

    final bg = widget.selected
        ? tokens.cardSurface
        : (_hovered ? tokens.elevatedSurface : tokens.canvasBackground);
    final border = widget.selected
        ? (widget.accentDemo
            ? tokens.demoAccent.withValues(alpha: 0.45)
            : tokens.hairlineBorder)
        : tokens.hairlineBorder.withValues(alpha: 0.0);
    final fg = widget.selected
        ? (widget.accentDemo ? tokens.demoAccent : theme.colorScheme.foreground)
        : (_hovered
            ? theme.colorScheme.foreground
            : theme.colorScheme.mutedForeground);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: border, width: 1),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(widget.icon, size: 12.5, color: fg),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.small.copyWith(
                    fontSize: 11.5,
                    fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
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

class _SpeakerDeviceTile extends StatefulWidget {
  const _SpeakerDeviceTile({
    super.key,
    required this.device,
    required this.model,
    required this.variant,
    required this.imageCache,
    required this.strings,
    required this.selected,
    required this.connected,
    this.connecting = false,
    required this.onTap,
  });

  final DiscoveredSpeaker device;
  final SpeakerModelSpec? model;
  final SpeakerColorVariant? variant;
  final ImageCacheService imageCache;
  final AppStrings strings;
  final bool selected;
  final bool connected;
  final bool connecting;
  final VoidCallback onTap;

  @override
  State<_SpeakerDeviceTile> createState() => _SpeakerDeviceTileState();
}

class _SpeakerDeviceTileState extends State<_SpeakerDeviceTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = widget.strings;
    final displayName =
        widget.model?.localizedName(s.languageCode) ?? widget.device.advertisedName;
    final localizedSeries = widget.model != null
        ? widget.model!.localizedSeries(s.languageCode)
        : '';
    final subLabel = widget.connected
        ? s.connectionStatusLabel(BleConnectionStatus.connected)
        : widget.connecting
            ? s.connectionStatusLabel(BleConnectionStatus.connecting)
            : (widget.device.isDemo
                ? (localizedSeries.isNotEmpty ? localizedSeries : s.demoMode)
                : s.readyToReconnect);

    // Opaque parent-matched colors so hover never flashes dark/black through transparent.
    final bg = widget.selected
        ? tokens.cardSurface
        : (_hovered ? tokens.elevatedSurface : tokens.sidebarBackground);
    final border = widget.selected
        ? theme.colorScheme.foreground.withValues(alpha: 0.22)
        : (_hovered
            ? tokens.hairlineBorder
            : tokens.hairlineBorder.withValues(alpha: 0.0));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border, width: 1),
          ),
          child: Row(
            children: [
              // Cached product thumbnail
              Container(
                width: 40,
                height: 40,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: tokens.elevatedSurface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: tokens.hairlineBorder, width: 1),
                ),
                child: CachedSpeakerImage(
                  imageCache: widget.imageCache,
                  imageUrl: widget.variant?.effectiveThumbnailUrl,
                  finishHex: widget.variant?.hexColor,
                  modelShortName: widget.model?.shortName,
                  compact: true,
                ),
              ),
              const SizedBox(width: 10),
              // Title & sub-meta
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.small.copyWith(
                        fontSize: 12.5,
                        fontWeight:
                            widget.selected ? FontWeight.w600 : FontWeight.w500,
                        color: theme.colorScheme.foreground,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (widget.connected || widget.connecting)
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.only(right: 5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: widget.connected
                                  ? tokens.connectedStatus
                                  : tokens.reconnectingStatus,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            subLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.muted.copyWith(
                              fontSize: 11,
                              color: widget.connected
                                  ? tokens.connectedStatus
                                  : theme.colorScheme.mutedForeground,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _SignalBars(
                          bars: StudioUiHelpers.signalBarsForRssi(widget.device.rssi),
                          activeColor: widget.connected
                              ? tokens.connectedStatus
                              : theme.colorScheme.mutedForeground,
                          inactiveColor: tokens.hairlineBorder,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CollapsedDeviceTile extends StatefulWidget {
  const _CollapsedDeviceTile({
    super.key,
    required this.imageCache,
    required this.imageUrl,
    required this.finishHex,
    required this.shortName,
    required this.selected,
    required this.connected,
    required this.onTap,
  });

  final ImageCacheService imageCache;
  final String? imageUrl;
  final String? finishHex;
  final String shortName;
  final bool selected;
  final bool connected;
  final VoidCallback onTap;

  @override
  State<_CollapsedDeviceTile> createState() => _CollapsedDeviceTileState();
}

class _CollapsedDeviceTileState extends State<_CollapsedDeviceTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 44,
              height: 44,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: widget.selected
                    ? tokens.cardSurface
                    : (_hovered ? tokens.elevatedSurface : tokens.sidebarBackground),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: widget.selected
                      ? theme.colorScheme.foreground.withValues(alpha: 0.3)
                      : tokens.hairlineBorder,
                  width: 1,
                ),
              ),
              child: CachedSpeakerImage(
                imageCache: widget.imageCache,
                imageUrl: widget.imageUrl,
                finishHex: widget.finishHex,
                modelShortName: widget.shortName,
                compact: true,
              ),
            ),
            if (widget.connected)
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: tokens.connectedStatus,
                    shape: BoxShape.circle,
                    border: Border.all(color: tokens.sidebarBackground, width: 1.5),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SignalBars extends StatelessWidget {
  const _SignalBars({
    required this.bars,
    required this.activeColor,
    required this.inactiveColor,
  });

  final int bars;
  final Color activeColor;
  final Color inactiveColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List<Widget>.generate(4, (i) {
        final active = i < bars;
        return Container(
          width: 2.5,
          height: 4.5 + i * 2.2,
          margin: const EdgeInsets.only(left: 1.5),
          decoration: BoxDecoration(
            color: active ? activeColor : inactiveColor,
            borderRadius: BorderRadius.circular(1),
          ),
        );
      }),
    );
  }
}

class _SidebarEmptyState extends StatelessWidget {
  const _SidebarEmptyState({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = controller.strings;

    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: tokens.elevatedSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tokens.hairlineBorder),
            ),
            child: Icon(
              LucideIcons.bluetoothSearching,
              size: 20,
              color: theme.colorScheme.mutedForeground,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            s.noDevicesFound,
            textAlign: TextAlign.center,
            style: theme.textTheme.small.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            s.noDevicesHint,
            textAlign: TextAlign.center,
            style: theme.textTheme.muted.copyWith(fontSize: 12, height: 1.45),
          ),
          const SizedBox(height: 14),
          ShadButton.outline(
            size: ShadButtonSize.sm,
            onPressed: controller.isScanning
                ? controller.stopScan
                : () => controller.startScan(),
            leading: const Icon(LucideIcons.radar, size: 13),
            child: Text(
              controller.isScanning ? s.stopScan : s.scanDevices,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
