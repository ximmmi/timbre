import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';

/// Custom frameless desktop titlebar supporting Windows caption buttons,
/// macOS traffic-light clearance, draggable move region, navigation tabs,
/// live BLE connection status pill with RSSI, and 1-click Release BLE / Reconnect.
///
/// Demo/Live mode switching lives exclusively in the sidebar footer to prevent
/// duplicate controls.
class StudioTitlebar extends StatelessWidget {
  const StudioTitlebar({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = controller.strings;
    final state = controller.deviceState;
    final settings = controller.settings;
    final isMac = controller.windowService.isMacOs;

    return LayoutBuilder(
      builder: (context, constraints) {
        final sampleStyle = theme.textTheme.small.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w600,
        );
        final samplePainter = TextPainter(
          text: TextSpan(text: 'Timbre Studio', style: sampleStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        // Adapts cleanly to wide test fonts while preserving full labels on Inter / NotoSansSC.
        final extraFontWidth = (samplePainter.width - 88.0).clamp(0.0, 120.0);
        final effectiveWidth = constraints.maxWidth - extraFontWidth;

        final compact = effectiveWidth < 1160;
        final ultraCompact = effectiveWidth < 940;
        final compactStatus = effectiveWidth < (s.isZh ? 920 : 1060);
        final showRssi = effectiveWidth >= (s.isZh ? 1000 : 1090);

        return Container(
          height: 50,
          decoration: BoxDecoration(
            color: tokens.sidebarBackground,
            border: Border(
              bottom: BorderSide(color: tokens.hairlineBorder, width: 1),
            ),
          ),
          child: Row(
            children: [
              // macOS left traffic-light clearance
              if (isMac) const SizedBox(width: 74) else const SizedBox(width: 8),

              // Sidebar collapse toggle
              ShadTooltip(
                builder: (_) => Text(
                  settings.sidebarCollapsed ? s.expandSidebar : s.collapseSidebar,
                ),
                child: _TitlebarIconButton(
                  key: const Key('sidebar_toggle_button'),
                  icon: settings.sidebarCollapsed
                      ? LucideIcons.panelLeftOpen
                      : LucideIcons.panelLeftClose,
                  onPressed: controller.toggleSidebarCollapsed,
                ),
              ),
              const SizedBox(width: 4),

              // Brand mark + draggable title area
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onDoubleTap: controller.windowService.toggleMaximize,
                child: DragToMoveArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            LucideIcons.audioWaveform,
                            size: 13,
                            color: theme.colorScheme.primaryForeground,
                          ),
                        ),
                        if (!ultraCompact) ...[
                          const SizedBox(width: 7),
                          Text(
                            s.appName,
                            style: theme.textTheme.small.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(width: 8),

              // Studio top navigation segmented bar
              _StudioNavTabs(
                activeTab: controller.activeTab,
                strings: s,
                compact: compact,
                showSettingsBadge: controller.updateState.showBadge,
                onSelect: controller.setActiveTab,
              ),

              // Flexible draggable spacer
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onDoubleTap: controller.windowService.toggleMaximize,
                  child: const DragToMoveArea(
                    child: SizedBox.expand(),
                  ),
                ),
              ),

              // Live BLE status pill (with animated pulse dot & RSSI)
              _ConnectionStatusPill(
                status: state.connectionStatus,
                label: s.connectionStatusLabel(state.connectionStatus),
                rssi: state.isConnected ? state.rssi : null,
                showRssi: showRssi,
                compact: compactStatus,
              ),

              const SizedBox(width: 6),

              // Prominent 1-click Release BLE / Reconnect CTA (stable minWidth prevents shift)
              _PrimaryBleActionButton(
                controller: controller,
                compact: compact,
              ),

              const SizedBox(width: 6),

              Container(
                width: 1,
                height: 18,
                color: tokens.hairlineBorder,
              ),

              const SizedBox(width: 4),

              // Theme toggle (Dark / Light / System)
              ShadTooltip(
                builder: (_) => Text(
                  '${s.theme}: ${StudioUiHelpers.themeLabel(s, settings.themePreference)}',
                ),
                child: _TitlebarIconButton(
                  key: const Key('theme_toggle_button'),
                  icon: StudioUiHelpers.iconForThemePreference(settings.themePreference),
                  onPressed: controller.cycleThemePreference,
                ),
              ),

              const SizedBox(width: 1),

              // Language toggle (中 / EN)
              ShadTooltip(
                builder: (_) => Text(
                  '${s.language}: ${s.isZh ? s.langEn : s.langZh}',
                ),
                child: _LanguageToggleButton(
                  key: const Key('locale_toggle_button'),
                  isZh: s.isZh,
                  onPressed: controller.toggleLocale,
                ),
              ),

              // Windows caption controls
              if (!isMac) ...[
                const SizedBox(width: 4),
                Container(
                  width: 1,
                  height: 18,
                  color: tokens.hairlineBorder,
                ),
                const SizedBox(width: 2),
                _WindowCaptionButton(
                  key: const Key('win_minimize_button'),
                  icon: LucideIcons.minus,
                  onPressed: controller.windowService.minimize,
                ),
                _WindowCaptionButton(
                  key: const Key('win_maximize_button'),
                  icon: controller.windowService.isMaximized
                      ? LucideIcons.copy
                      : LucideIcons.square,
                  iconSize: 12,
                  onPressed: controller.windowService.toggleMaximize,
                ),
                _WindowCaptionButton(
                  key: const Key('win_close_button'),
                  icon: LucideIcons.x,
                  isClose: true,
                  onPressed: controller.windowService.requestClose,
                ),
              ] else
                const SizedBox(width: 10),
            ],
          ),
        );
      },
    );
  }
}

class _StudioNavTabs extends StatelessWidget {
  const _StudioNavTabs({
    required this.activeTab,
    required this.strings,
    required this.compact,
    required this.showSettingsBadge,
    required this.onSelect,
  });

  final StudioTab activeTab;
  final AppStrings strings;
  final bool compact;
  final bool showSettingsBadge;
  final ValueChanged<StudioTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);

    final items = <(StudioTab, String, IconData)>[
      (StudioTab.console, strings.tabConsole, LucideIcons.speaker),
      (StudioTab.eq, strings.tabEq, LucideIcons.slidersHorizontal),
      (StudioTab.settings, strings.tabSettings, LucideIcons.settings2),
    ];

    return Container(
      height: 32,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.canvasBackground,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: tokens.hairlineBorder, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (tab, label, icon) in items)
            _NavTabPill(
              key: Key('nav_tab_${tab.name}'),
              selected: activeTab == tab,
              label: label,
              icon: icon,
              compact: compact,
              showUpdateDot: tab == StudioTab.settings && showSettingsBadge,
              trackBg: tokens.canvasBackground,
              activeBg: tokens.cardSurface,
              hoverBg: tokens.elevatedSurface,
              activeFg: theme.colorScheme.foreground,
              inactiveFg: theme.colorScheme.mutedForeground,
              borderColor: tokens.hairlineBorder,
              onTap: () => onSelect(tab),
            ),
        ],
      ),
    );
  }
}

class _NavTabPill extends StatefulWidget {
  const _NavTabPill({
    super.key,
    required this.selected,
    required this.label,
    required this.icon,
    required this.compact,
    required this.showUpdateDot,
    required this.trackBg,
    required this.activeBg,
    required this.hoverBg,
    required this.activeFg,
    required this.inactiveFg,
    required this.borderColor,
    required this.onTap,
  });

  final bool selected;
  final String label;
  final IconData icon;
  final bool compact;
  final bool showUpdateDot;
  final Color trackBg;
  final Color activeBg;
  final Color hoverBg;
  final Color activeFg;
  final Color inactiveFg;
  final Color borderColor;
  final VoidCallback onTap;

  @override
  State<_NavTabPill> createState() => _NavTabPillState();
}

class _NavTabPillState extends State<_NavTabPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    // Never lerp through Colors.transparent (0x00000000) — use opaque parent trackBg.
    final bg = widget.selected
        ? widget.activeBg
        : (_hovered ? widget.hoverBg : widget.trackBg);
    final border = widget.selected
        ? widget.borderColor
        : widget.borderColor.withValues(alpha: 0.0);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(horizontal: widget.compact ? 7 : 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(5.5),
            border: Border.all(color: border, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!widget.compact) ...[
                Icon(
                  widget.icon,
                  size: 13,
                  color: widget.selected ? widget.activeFg : widget.inactiveFg,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                widget.label,
                style: theme.textTheme.small.copyWith(
                  fontSize: 12,
                  fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
                  color: widget.selected ? widget.activeFg : widget.inactiveFg,
                ),
              ),
              if (widget.showUpdateDot) ...[
                const SizedBox(width: 5),
                Container(
                  key: const Key('nav_settings_update_dot'),
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFFF59E0B),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ConnectionStatusPill extends StatefulWidget {
  const _ConnectionStatusPill({
    required this.status,
    required this.label,
    required this.rssi,
    required this.showRssi,
    this.compact = false,
  });

  final BleConnectionStatus status;
  final String label;
  final int? rssi;
  final bool showRssi;
  final bool compact;

  @override
  State<_ConnectionStatusPill> createState() => _ConnectionStatusPillState();
}

class _ConnectionStatusPillState extends State<_ConnectionStatusPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant _ConnectionStatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status != widget.status) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    final shouldPulse = widget.status == BleConnectionStatus.connected ||
        widget.status == BleConnectionStatus.scanning ||
        widget.status == BleConnectionStatus.connecting ||
        widget.status == BleConnectionStatus.reconnecting;
    if (shouldPulse) {
      if (!_pulse.isAnimating) {
        _pulse.repeat();
      }
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);

    final dotColor = switch (widget.status) {
      BleConnectionStatus.connected => tokens.connectedStatus,
      BleConnectionStatus.scanning ||
      BleConnectionStatus.connecting ||
      BleConnectionStatus.releasing ||
      BleConnectionStatus.reconnecting =>
        tokens.reconnectingStatus,
      BleConnectionStatus.error => theme.colorScheme.destructive,
      BleConnectionStatus.disconnected => theme.colorScheme.mutedForeground,
    };

    return ShadTooltip(
      builder: (_) => Text(
        widget.rssi != null ? '${widget.label} (${widget.rssi} dBm)' : widget.label,
      ),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: Container(
          height: 28,
          padding: EdgeInsets.symmetric(horizontal: widget.compact ? 8 : 10),
          decoration: BoxDecoration(
            color: tokens.cardSurface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: tokens.hairlineBorder, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 12,
                height: 12,
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, _) {
                    final ringScale = 1.0 + _pulse.value * 1.1;
                    final ringOpacity = (1.0 - _pulse.value) * 0.45;
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        if (_pulse.isAnimating)
                          Transform.scale(
                            scale: ringScale,
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: dotColor.withValues(alpha: ringOpacity),
                              ),
                            ),
                          ),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: dotColor,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              if (!widget.compact) ...[
                const SizedBox(width: 6),
                Text(
                  widget.label,
                  style: theme.textTheme.small.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: theme.colorScheme.foreground,
                  ),
                ),
              ],
              if (widget.showRssi && widget.rssi != null) ...[
                const SizedBox(width: 6),
                Text(
                  '${widget.rssi} dBm',
                  style: StudioUiHelpers.mono(
                    theme.textTheme.muted,
                    fontSize: 11,
                    color: theme.colorScheme.mutedForeground,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PrimaryBleActionButton extends StatelessWidget {
  const _PrimaryBleActionButton({
    required this.controller,
    required this.compact,
  });

  final AppController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = controller.strings;
    final state = controller.deviceState;
    final isConnected = state.isConnected;
    final isBusy = state.isBusy;

    final Widget button;
    if (isConnected) {
      button = ShadTooltip(
        builder: (_) => Text(s.noticeBleReleased),
        child: ShadButton.outline(
          key: const Key('release_ble_button'),
          size: ShadButtonSize.sm,
          height: 30,
          padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 11),
          enabled: !isBusy,
          leading: const Icon(LucideIcons.bluetoothOff, size: 13),
          onPressed: controller.releaseBleConnection,
          child: Text(
            s.releaseBle,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
          ),
        ),
      );
    } else {
      button = ShadButton(
        key: const Key('reconnect_ble_button'),
        size: ShadButtonSize.sm,
        height: 30,
        padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 11),
        enabled: !isBusy,
        leading: Icon(
          isBusy ? LucideIcons.loaderCircle : LucideIcons.bluetoothSearching,
          size: 13,
        ),
        onPressed: controller.reconnectSpeaker,
        child: Text(
          s.reconnectBle,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
        ),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: s.isZh ? 92 : 108),
      child: button,
    );
  }
}

class _TitlebarIconButton extends StatefulWidget {
  const _TitlebarIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
  });

  final IconData icon;
  final VoidCallback onPressed;

  @override
  State<_TitlebarIconButton> createState() => _TitlebarIconButtonState();
}

class _TitlebarIconButtonState extends State<_TitlebarIconButton> {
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
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hovered ? tokens.elevatedSurface : tokens.sidebarBackground,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(
            widget.icon,
            size: 15,
            color: _hovered
                ? theme.colorScheme.foreground
                : theme.colorScheme.mutedForeground,
          ),
        ),
      ),
    );
  }
}

class _LanguageToggleButton extends StatefulWidget {
  const _LanguageToggleButton({
    super.key,
    required this.isZh,
    required this.onPressed,
  });

  final bool isZh;
  final VoidCallback onPressed;

  @override
  State<_LanguageToggleButton> createState() => _LanguageToggleButtonState();
}

class _LanguageToggleButtonState extends State<_LanguageToggleButton> {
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
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 30,
          width: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _hovered ? tokens.elevatedSurface : tokens.sidebarBackground,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            widget.isZh ? '中' : 'EN',
            style: theme.textTheme.small.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: _hovered
                  ? theme.colorScheme.foreground
                  : theme.colorScheme.mutedForeground,
            ),
          ),
        ),
      ),
    );
  }
}

class _WindowCaptionButton extends StatefulWidget {
  const _WindowCaptionButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.isClose = false,
    this.iconSize = 14,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final bool isClose;
  final double iconSize;

  @override
  State<_WindowCaptionButton> createState() => _WindowCaptionButtonState();
}

class _WindowCaptionButtonState extends State<_WindowCaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final bg = _hovered
        ? (widget.isClose ? const Color(0xFFDC2626) : tokens.elevatedSurface)
        : tokens.sidebarBackground;
    final fg = _hovered
        ? (widget.isClose ? Colors.white : theme.colorScheme.foreground)
        : theme.colorScheme.mutedForeground;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 30,
          height: 30,
          margin: const EdgeInsets.only(right: 1),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(widget.icon, size: widget.iconSize, color: fg),
        ),
      ),
    );
  }
}
