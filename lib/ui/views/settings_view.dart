import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/core.dart';
import '../utils/ui_helpers.dart';
import '../widgets/ble_log_panel.dart';
import '../widgets/update_dialog.dart';

/// Hardware Settings (dynamically capability-gated per speaker model),
/// Desktop & BLE Keep-Alive Preferences, safely double-confirmed Factory Reset,
/// collapsible Live BLE Connection & Packet Log diagnostics, and About / Auto-Update.
class SettingsView extends StatefulWidget {
  const SettingsView({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToAbout() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final controller = widget.controller;
    final s = controller.strings;
    final updateState = controller.updateState;
    final hasUpdate = updateState.hasUpdate;

    return SingleChildScrollView(
      key: const Key('settings_view'),
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  s.tabSettings,
                  style: theme.textTheme.h3.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              ShadButton.outline(
                key: const Key('settings_jump_about_button'),
                size: ShadButtonSize.sm,
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                onPressed: _scrollToAbout,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasUpdate) ...[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFFF59E0B),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      hasUpdate
                          ? s.updateAvailableLabel(
                              updateState.latestRelease?.tagName ?? AppMetadata.versionTag,
                            )
                          : '${s.aboutTitle} · ${AppMetadata.versionTag}',
                      style: StudioUiHelpers.tabular(
                        theme.textTheme.small.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: hasUpdate
                              ? theme.colorScheme.foreground
                              : theme.colorScheme.mutedForeground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Icon(
                      LucideIcons.arrowDown,
                      size: 12,
                      color: theme.colorScheme.mutedForeground,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCol = constraints.maxWidth >= 780;
              final hardwareColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _HardwareSettingsPanel(controller: controller),
                  _DeviceInfoAndMaintenancePanel(controller: controller),
                ],
              );
              final desktopColumn = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _DesktopPreferencesPanel(controller: controller),
                  const SizedBox(height: 14),
                  BleLogPanel(controller: controller),
                ],
              );

              if (twoCol) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: hardwareColumn),
                    const SizedBox(width: 14),
                    Expanded(child: desktopColumn),
                  ],
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  hardwareColumn,
                  const SizedBox(height: 14),
                  desktopColumn,
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          _AboutAndUpdatesPanel(controller: controller),
        ],
      ),
    );
  }
}

class _HardwareSettingsPanel extends StatelessWidget {
  const _HardwareSettingsPanel({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = controller.strings;
    final state = controller.deviceState;
    final model = controller.activeModel;
    final caps = model?.capabilities ?? const SpeakerCapabilities();
    final isConnected = state.isConnected;

    final rows = <Widget>[];

    // Prompt Tone Toggle + Volume
    if (caps.supportsPromptTone) {
      rows.add(
        _SettingSwitchRow(
          key: const Key('setting_prompt_tone_switch'),
          icon: LucideIcons.bell,
          title: s.promptTone,
          description: s.promptToneDesc,
          value: state.promptToneEnabled ?? false,
          enabled: isConnected,
          onChanged: controller.setPromptToneEnabled,
        ),
      );
      if (caps.supportsPromptToneVolume) {
        rows.add(
          _SettingSliderRow(
            key: const Key('setting_prompt_tone_volume_slider'),
            icon: LucideIcons.volume1,
            title: s.promptToneVolume,
            value: (state.promptToneVolume ?? 60).toDouble(),
            min: 0,
            max: 100,
            unit: '%',
            enabled: isConnected && (state.promptToneEnabled ?? true),
            onChanged: (v) => controller.setPromptToneVolume(v.round()),
          ),
        );
      }
    }

    // Touch Motion Sensor Light (N300 Group 3: discrete Wake Duration + Sensing Distance)
    if (caps.supportsMotionSensorLight) {
      final currentDur = state.motionLightDurationIndex ?? 1;
      final currentDist = state.motionLightDistanceIndex ?? 1;
      rows.add(
        Padding(
          key: const Key('setting_motion_sensor_light'),
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.lightbulb,
                    size: 15,
                    color: theme.colorScheme.mutedForeground,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.motionSensorLight,
                          style: theme.textTheme.small.copyWith(
                            fontWeight: FontWeight.w500,
                            color: isConnected
                                ? theme.colorScheme.foreground
                                : theme.colorScheme.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.motionSensorLightDesc,
                          style: theme.textTheme.muted.copyWith(
                            fontSize: 11.5,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.only(left: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.motionLightDuration,
                            style: theme.textTheme.muted.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Text(
                          s.motionLightDurationOption(currentDur),
                          style: StudioUiHelpers.tabular(
                            theme.textTheme.small.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: theme.colorScheme.mutedForeground,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var i = 0; i < 4; i++)
                          _CompactChoiceChip(
                            key: Key('motion_light_duration_$i'),
                            label: s.motionLightDurationOption(i),
                            selected: currentDur == i,
                            enabled: isConnected,
                            onTap: () => controller.setMotionLightDuration(i),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.motionLightDistance,
                            style: theme.textTheme.muted.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Text(
                          s.motionLightDistanceOption(currentDist),
                          style: StudioUiHelpers.tabular(
                            theme.textTheme.small.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: theme.colorScheme.mutedForeground,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var i = 0; i < 3; i++)
                          _CompactChoiceChip(
                            key: Key('motion_light_distance_$i'),
                            label: s.motionLightDistanceOption(i),
                            selected: currentDist == i,
                            enabled: isConnected,
                            onTap: () => controller.setMotionLightDistance(i),
                          ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      s.motionLightDistanceHint,
                      style: theme.textTheme.muted.copyWith(
                        fontSize: 11,
                        height: 1.38,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Simple binary Touch Panel Light switch (only on models with a real On/Off toggle)
    if (caps.supportsTouchLight && !caps.supportsMotionSensorLight) {
      rows.add(
        _SettingSwitchRow(
          key: const Key('setting_touch_light_switch'),
          icon: LucideIcons.lightbulb,
          title: s.touchLight,
          description: s.touchLightDesc,
          value: state.touchLightEnabled ?? false,
          enabled: isConnected,
          onChanged: controller.setTouchLightEnabled,
        ),
      );
    }

    // HD Audio Codec / LDAC (N300 0x91/0x92: Off / 44.1-48 kHz / 96 kHz with BT reboot confirm)
    if (caps.supportsLdac) {
      final currentLdac = state.ldacModeIndex ?? 0;
      rows.add(
        Padding(
          key: const Key('setting_ldac_mode'),
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.audioWaveform,
                    size: 15,
                    color: theme.colorScheme.mutedForeground,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.ldacTitle,
                          style: theme.textTheme.small.copyWith(
                            fontWeight: FontWeight.w500,
                            color: isConnected
                                ? theme.colorScheme.foreground
                                : theme.colorScheme.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.ldacDesc,
                          style: theme.textTheme.muted.copyWith(
                            fontSize: 11.5,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(left: 24),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < 3; i++)
                      _CompactChoiceChip(
                        key: Key('ldac_mode_$i'),
                        label: s.ldacOption(i),
                        selected: currentLdac == i,
                        enabled: isConnected,
                        onTap: () {
                          if (i != currentLdac) {
                            _confirmAndSetLdac(context, i);
                          }
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Auto Standby
    if (caps.supportsAutoStandby) {
      rows.add(
        _SettingSwitchRow(
          key: const Key('setting_auto_standby_switch'),
          icon: LucideIcons.power,
          title: s.autoStandby,
          description: s.autoStandbyDesc,
          value: state.autoStandbyEnabled ?? false,
          enabled: isConnected,
          onChanged: controller.setAutoStandbyEnabled,
        ),
      );
    }

    // Sleep Timer
    if (caps.supportsSleepTimer) {
      final currentSleep = state.sleepTimerMinutes ?? 0;
      const options = <int>[0, 15, 30, 60, 120];
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.clock,
                    size: 15,
                    color: theme.colorScheme.mutedForeground,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.sleepTimer,
                      style: theme.textTheme.small.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    currentSleep == 0
                        ? s.sleepTimerOff
                        : s.sleepTimerMinutes(currentSleep),
                    style: StudioUiHelpers.tabular(
                      theme.textTheme.muted.copyWith(fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final minutes in options)
                    _CompactChoiceChip(
                      label: minutes == 0
                          ? s.sleepTimerOff
                          : s.sleepTimerMinutes(minutes),
                      selected: currentSleep == minutes,
                      enabled: isConnected,
                      onTap: () => controller.setSleepTimerMinutes(minutes),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    // Bluetooth Audio Actions (strictly separated: 0xCF Enter Pairing vs 0xCD Disconnect A2DP)
    if (caps.supportsEnterBluetoothPairing || caps.supportsDisconnectBluetoothAudio) {
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.bluetooth,
                    size: 15,
                    color: theme.colorScheme.mutedForeground,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    s.bluetoothActions,
                    style: theme.textTheme.small.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(left: 23),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (caps.supportsEnterBluetoothPairing)
                      ShadButton.outline(
                        key: const Key('bt_enter_pairing_button'),
                        size: ShadButtonSize.sm,
                        height: 30,
                        enabled: isConnected,
                        leading: const Icon(LucideIcons.bluetoothSearching, size: 13),
                        onPressed: controller.enterBluetoothPairing,
                        child: Text(
                          s.enterBtPairing,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    if (caps.supportsDisconnectBluetoothAudio)
                      ShadButton.outline(
                        key: const Key('bt_disconnect_audio_button'),
                        size: ShadButtonSize.sm,
                        height: 30,
                        enabled: isConnected,
                        leading: const Icon(LucideIcons.bluetoothOff, size: 13),
                        onPressed: controller.disconnectBluetoothAudio,
                        child: Text(
                          s.disconnectBtAudio,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tokens.hairlineBorder, width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.hardwareSettings,
                    style: theme.textTheme.small.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (model != null)
                  Text(
                    model.shortName,
                    style: StudioUiHelpers.mono(
                      theme.textTheme.muted,
                      fontSize: 11.5,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _confirmAndSetLdac(BuildContext context, int targetMode) async {
    final s = controller.strings;
    final confirmed = await showShadDialog<bool>(
      context: context,
      builder: (dialogContext) => ShadDialog.alert(
        constraints: const BoxConstraints(maxWidth: 420),
        title: Text(s.ldacConfirmTitle),
        description: Text(s.ldacConfirmBody),
        actions: [
          ShadButton.outline(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancel),
          ),
          ShadButton(
            key: const Key('ldac_confirm_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.confirm),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.setLdacMode(targetMode);
    }
  }
}

class _DeviceInfoAndMaintenancePanel extends StatelessWidget {
  const _DeviceInfoAndMaintenancePanel({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = controller.strings;
    final state = controller.deviceState;
    final model = controller.activeModel;
    final caps = model?.capabilities ?? const SpeakerCapabilities();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairlineBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s.dangerZone,
            style: theme.textTheme.small.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),

          // Device Info Rows
          _InfoRow(
            label: s.firmware,
            value: state.firmwareVersion ?? '—',
            mono: true,
          ),
          _InfoRow(
            label: s.classicBtAddress,
            value: state.classicBtMac ?? state.device?.classicBtMac ?? '—',
            mono: true,
          ),
          _InfoRow(
            label: s.signalStrength,
            value: state.rssi != null ? '${state.rssi} dBm' : '—',
            mono: true,
          ),
          if (model?.gattServiceUuid != null)
            _InfoRow(
              label: 'GATT UUID',
              value: model!.gattServiceUuid!,
              mono: true,
            ),

          if (caps.supportsFactoryReset) ...[
            const SizedBox(height: 12),
            Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.factoryReset,
                        style: theme.textTheme.small.copyWith(
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.destructive,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        s.factoryResetBody,
                        style: theme.textTheme.muted.copyWith(
                          fontSize: 11.5,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ShadButton.destructive(
                  key: const Key('factory_reset_button'),
                  size: ShadButtonSize.sm,
                  height: 32,
                  enabled: state.isConnected,
                  leading: const Icon(LucideIcons.shieldAlert, size: 13),
                  onPressed: () => _confirmFactoryReset(context),
                  child: Text(
                    s.factoryReset,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmFactoryReset(BuildContext context) async {
    final s = controller.strings;
    final confirmed = await showShadDialog<bool>(
      context: context,
      builder: (dialogContext) => _FactoryResetConfirmDialog(strings: s),
    );
    if (confirmed == true) {
      await controller.factoryResetSpeaker();
    }
  }
}

class _FactoryResetConfirmDialog extends StatefulWidget {
  const _FactoryResetConfirmDialog({required this.strings});

  final AppStrings strings;

  @override
  State<_FactoryResetConfirmDialog> createState() =>
      _FactoryResetConfirmDialogState();
}

class _FactoryResetConfirmDialogState extends State<_FactoryResetConfirmDialog> {
  bool _understood = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return ShadDialog.alert(
      constraints: const BoxConstraints(maxWidth: 420),
      title: Text(s.factoryResetTitle),
      description: Text(s.factoryResetBody),
      actions: [
        ShadButton.outline(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(s.cancel),
        ),
        ShadButton.destructive(
          key: const Key('factory_reset_final_confirm'),
          enabled: _understood,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(s.confirm),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 8),
        child: ShadCheckbox(
          key: const Key('factory_reset_checkbox'),
          value: _understood,
          onChanged: (v) => setState(() => _understood = v),
          label: Text(s.factoryResetConfirmCheck),
        ),
      ),
    );
  }
}

class _DesktopPreferencesPanel extends StatelessWidget {
  const _DesktopPreferencesPanel({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = controller.strings;
    final settings = controller.settings;
    const intervals = <int>[10, 20, 30, 60];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairlineBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s.desktopPreferences,
            style: theme.textTheme.small.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),

          // Keep-Alive Heartbeat
          _SettingSwitchRow(
            key: const Key('setting_keep_alive_switch'),
            icon: LucideIcons.heartPulse,
            title: s.keepAliveTitle,
            description: s.keepAliveDesc,
            value: settings.keepAliveEnabled,
            enabled: true,
            onChanged: controller.setKeepAliveEnabled,
          ),

          if (settings.keepAliveEnabled)
            Padding(
              padding: const EdgeInsets.only(left: 24, bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.keepAliveInterval,
                    style: theme.textTheme.muted.copyWith(fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final sec in intervals)
                        _CompactChoiceChip(
                          label: s.secondsShort(sec),
                          selected: settings.keepAliveIntervalSeconds == sec,
                          enabled: true,
                          onTap: () => controller.setKeepAliveIntervalSeconds(sec),
                        ),
                    ],
                  ),
                ],
              ),
            ),

          Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),

          // Auto-Reconnect
          _SettingSwitchRow(
            icon: LucideIcons.refreshCw,
            title: s.autoReconnect,
            description: s.autoReconnectDesc,
            value: settings.autoReconnect,
            enabled: true,
            onChanged: controller.setAutoReconnect,
          ),

          Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),

          // Auto-Connect Last Device
          _SettingSwitchRow(
            icon: LucideIcons.bluetoothConnected,
            title: s.autoConnectLast,
            value: settings.autoConnectLastDevice,
            enabled: true,
            onChanged: controller.setAutoConnectLastDevice,
          ),

          Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),

          // Launch at Login
          _SettingSwitchRow(
            icon: LucideIcons.rocket,
            title: s.launchAtStartup,
            value: settings.launchAtStartup,
            enabled: true,
            onChanged: controller.setLaunchAtStartup,
          ),

          Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),

          // Start Minimized to Tray
          _SettingSwitchRow(
            icon: LucideIcons.panelBottomClose,
            title: s.startMinimized,
            value: settings.startMinimizedToTray,
            enabled: true,
            onChanged: controller.setStartMinimizedToTray,
          ),

          Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),

          // Close to Tray
          _SettingSwitchRow(
            icon: LucideIcons.minimize2,
            title: s.closeToTray,
            value: settings.closeToTray,
            enabled: true,
            onChanged: controller.setCloseToTray,
          ),

          Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),

          // Appearance & Language Quick Controls
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.palette,
                      size: 15,
                      color: theme.colorScheme.mutedForeground,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.theme,
                        style: theme.textTheme.small.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Padding(
                  padding: const EdgeInsets.only(left: 23),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final pref in AppThemePreference.values)
                        _CompactChoiceChip(
                          label: StudioUiHelpers.themeLabel(s, pref),
                          selected: settings.themePreference == pref,
                          enabled: true,
                          onTap: () => controller.setThemePreference(pref),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),

          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.languages,
                      size: 15,
                      color: theme.colorScheme.mutedForeground,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.language,
                        style: theme.textTheme.small.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Padding(
                  padding: const EdgeInsets.only(left: 23),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _CompactChoiceChip(
                        label: s.langZh,
                        selected: settings.localePreference == AppLocalePreference.zhCn,
                        enabled: true,
                        onTap: () => controller.setLocalePreference(AppLocalePreference.zhCn),
                      ),
                      _CompactChoiceChip(
                        label: s.langEn,
                        selected: settings.localePreference == AppLocalePreference.enUs,
                        enabled: true,
                        onTap: () => controller.setLocalePreference(AppLocalePreference.enUs),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),

          // Product Image Cache Management
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Icon(
                  LucideIcons.hardDrive,
                  size: 15,
                  color: theme.colorScheme.mutedForeground,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.imageCache,
                        style: theme.textTheme.small.copyWith(fontWeight: FontWeight.w500),
                      ),
                      Text(
                        StudioUiHelpers.formatBytes(controller.imageCacheBytes),
                        style: StudioUiHelpers.tabular(
                          theme.textTheme.muted.copyWith(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
                ShadButton.outline(
                  size: ShadButtonSize.sm,
                  height: 28,
                  onPressed: controller.clearImageCache,
                  child: Text(
                    s.clearImageCache,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingSwitchRow extends StatelessWidget {
  const _SettingSwitchRow({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String? description;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 15,
            color: theme.colorScheme.mutedForeground,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.small.copyWith(
                    fontWeight: FontWeight.w500,
                    color: enabled
                        ? theme.colorScheme.foreground
                        : theme.colorScheme.mutedForeground,
                  ),
                ),
                if (description != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    description!,
                    style: theme.textTheme.muted.copyWith(
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          ShadSwitch(
            value: value,
            enabled: enabled,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _SettingSliderRow extends StatefulWidget {
  const _SettingSliderRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.unit,
    required this.enabled,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final double value;
  final double min;
  final double max;
  final String unit;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  State<_SettingSliderRow> createState() => _SettingSliderRowState();
}

class _SettingSliderRowState extends State<_SettingSliderRow> {
  late final ShadSliderController _sliderController;
  bool _isDragging = false;
  double? _draftValue;
  int? _lastCommitted;

  @override
  void initState() {
    super.initState();
    final initial = widget.value.clamp(widget.min, widget.max);
    _sliderController = ShadSliderController(initialValue: initial);
    _lastCommitted = initial.round();
  }

  @override
  void didUpdateWidget(covariant _SettingSliderRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isDragging) return;
    final clamped = widget.value.clamp(widget.min, widget.max);
    if ((_sliderController.value - clamped).abs() > 0.5) {
      _sliderController.value = clamped;
    }
    _lastCommitted = clamped.round();
  }

  @override
  void dispose() {
    _sliderController.dispose();
    super.dispose();
  }

  void _commitValue(double raw) {
    final rounded = raw.clamp(widget.min, widget.max).round();
    if (rounded == _lastCommitted) return;
    _lastCommitted = rounded;
    widget.onChanged(rounded.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final displayValue = _isDragging ? (_draftValue ?? widget.value) : widget.value;
    final divisions = (widget.max - widget.min).round().clamp(1, 100);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: 24),
              Icon(
                widget.icon,
                size: 13,
                color: theme.colorScheme.mutedForeground,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.title,
                  style: theme.textTheme.muted.copyWith(fontSize: 12),
                ),
              ),
              Text(
                '${displayValue.round()}${widget.unit}',
                style: StudioUiHelpers.tabular(
                  theme.textTheme.small.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: ShadSlider(
              controller: _sliderController,
              min: widget.min,
              max: widget.max,
              divisions: divisions,
              enabled: widget.enabled,
              onChangeStart: (v) {
                setState(() {
                  _isDragging = true;
                  _draftValue = v;
                });
              },
              onChanged: (v) {
                if (!_isDragging) {
                  // Single track tap without drag -> commit once immediately.
                  setState(() => _draftValue = null);
                  _commitValue(v);
                } else {
                  setState(() => _draftValue = v);
                }
              },
              onChangeEnd: (v) {
                setState(() {
                  _isDragging = false;
                  _draftValue = null;
                });
                _commitValue(v);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactChoiceChip extends StatelessWidget {
  const _CompactChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? theme.colorScheme.primary : tokens.elevatedSurface,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected ? theme.colorScheme.primary : tokens.hairlineBorder,
            ),
          ),
          child: Text(
            label,
            style: StudioUiHelpers.tabular(
              theme.textTheme.small.copyWith(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected
                    ? theme.colorScheme.primaryForeground
                    : (enabled
                        ? theme.colorScheme.foreground
                        : theme.colorScheme.mutedForeground),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.mono = false,
  });

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(
            label,
            style: theme.textTheme.muted.copyWith(fontSize: 12),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: mono
                  ? StudioUiHelpers.mono(
                      theme.textTheme.small,
                      fontSize: 11.5,
                      color: theme.colorScheme.foreground,
                    )
                  : theme.textTheme.small.copyWith(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// Open-source About Timbre card with GitHub Releases auto-update controls,
/// repository links, author/MIT attribution, and collapsible legal disclaimers.
class _AboutAndUpdatesPanel extends StatefulWidget {
  const _AboutAndUpdatesPanel({required this.controller});

  final AppController controller;

  @override
  State<_AboutAndUpdatesPanel> createState() => _AboutAndUpdatesPanelState();
}

class _AboutAndUpdatesPanelState extends State<_AboutAndUpdatesPanel> {
  bool _legalExpanded = false;

  Future<void> _handleCheckUpdates() async {
    await widget.controller.checkForUpdates(silent: false);
    if (!mounted) return;
    if (widget.controller.updateState.hasUpdate) {
      await showTimbreUpdateDialog(context, controller: widget.controller);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final tokens = StudioThemeTokens.of(context);
    final s = widget.controller.strings;
    final settings = widget.controller.settings;
    final updateState = widget.controller.updateState;
    final latestTag = updateState.latestRelease?.tagName;

    final String statusText;
    final Color statusColor;
    switch (updateState.phase) {
      case UpdatePhase.checking:
        statusText = s.checkingUpdates;
        statusColor = theme.colorScheme.mutedForeground;
      case UpdatePhase.available:
      case UpdatePhase.downloading:
      case UpdatePhase.downloaded:
      case UpdatePhase.applying:
        statusText = s.updateAvailableLabel(latestTag ?? AppMetadata.versionTag);
        statusColor = const Color(0xFFF59E0B);
      case UpdatePhase.upToDate:
        statusText = s.upToDate;
        statusColor = tokens.connectedStatus;
      case UpdatePhase.error:
        statusText = s.updateCheckFailed;
        statusColor = theme.colorScheme.destructive;
      case UpdatePhase.idle:
        statusText = '${AppMetadata.appName} ${AppMetadata.versionTag}';
        statusColor = theme.colorScheme.mutedForeground;
    }

    return Container(
      key: const Key('about_timbre_panel'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairlineBorder, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top row: Brand identity + version badge + GitHub & Issues links
          Wrap(
            spacing: 14,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.audioWaveform,
                      size: 18,
                      color: theme.colorScheme.primaryForeground,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            AppMetadata.appName,
                            style: theme.textTheme.small.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.elevatedSurface,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: tokens.hairlineBorder,
                                width: 1,
                              ),
                            ),
                            child: Text(
                              AppMetadata.versionTag,
                              style: StudioUiHelpers.mono(
                                theme.textTheme.muted,
                                fontSize: 11,
                                color: theme.colorScheme.foreground,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        s.isZh ? AppMetadata.taglineZh : AppMetadata.taglineEn,
                        style: theme.textTheme.muted.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ShadButton.outline(
                    key: const Key('about_github_button'),
                    size: ShadButtonSize.sm,
                    height: 30,
                    leading: const Icon(LucideIcons.codeXml, size: 13),
                    onPressed: () =>
                        widget.controller.openExternalUrl(AppMetadata.repositoryUrl),
                    child: Text(
                      s.aboutRepoButton,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  ShadButton.outline(
                    key: const Key('about_issues_button'),
                    size: ShadButtonSize.sm,
                    height: 30,
                    leading: const Icon(LucideIcons.messageSquare, size: 13),
                    onPressed: () =>
                        widget.controller.openExternalUrl(AppMetadata.issuesUrl),
                    child: Text(
                      s.aboutIssuesButton,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 14),
          Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),

          // Software Updates: Auto-Check switch + live status & Check/View buttons
          _SettingSwitchRow(
            key: const Key('setting_auto_check_updates_switch'),
            icon: LucideIcons.sparkles,
            title: s.autoCheckUpdates,
            description: s.autoCheckUpdatesDesc,
            value: settings.autoCheckUpdates,
            enabled: true,
            onChanged: widget.controller.setAutoCheckUpdates,
          ),

          Padding(
            padding: const EdgeInsets.only(left: 24, bottom: 12, top: 2),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      statusText,
                      key: const Key('about_update_status_text'),
                      style: theme.textTheme.small.copyWith(
                        fontSize: 12,
                        fontWeight: updateState.hasUpdate
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (updateState.hasUpdate)
                      ShadButton(
                        key: const Key('view_update_button'),
                        size: ShadButtonSize.sm,
                        height: 28,
                        leading: const Icon(LucideIcons.download, size: 13),
                        onPressed: () => showTimbreUpdateDialog(
                          context,
                          controller: widget.controller,
                        ),
                        child: Text(
                          s.viewUpdate,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ShadButton.outline(
                      key: const Key('check_updates_button'),
                      size: ShadButtonSize.sm,
                      height: 28,
                      enabled: !updateState.isBusy,
                      leading: Icon(
                        updateState.phase == UpdatePhase.checking
                            ? LucideIcons.loaderCircle
                            : LucideIcons.refreshCw,
                        size: 13,
                      ),
                      onPressed: _handleCheckUpdates,
                      child: Text(
                        s.checkForUpdates,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),
          const SizedBox(height: 12),

          // Author, MIT License & Collapsible Legal Disclaimer toggle
          Wrap(
            spacing: 16,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  _InlineMetaTag(
                    label: s.aboutAuthorLabel,
                    value: AppMetadata.author,
                  ),
                  _InlineMetaTag(
                    label: s.aboutLicenseLabel,
                    value: AppMetadata.licenseName,
                  ),
                ],
              ),
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  key: const Key('about_legal_toggle'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _legalExpanded = !_legalExpanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.scale,
                          size: 13,
                          color: theme.colorScheme.mutedForeground,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          s.aboutLegalTitle,
                          style: theme.textTheme.muted.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          _legalExpanded
                              ? LucideIcons.chevronUp
                              : LucideIcons.chevronDown,
                          size: 13,
                          color: theme.colorScheme.mutedForeground,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),

          AnimatedCrossFade(
            duration: const Duration(milliseconds: 180),
            crossFadeState: _legalExpanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox.shrink(),
            secondChild: Container(
              key: const Key('about_legal_body'),
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.subtleSurface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: tokens.hairlineBorder, width: 1),
              ),
              child: Text(
                s.aboutLegalBody,
                style: theme.textTheme.muted.copyWith(
                  fontSize: 11.5,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineMetaTag extends StatelessWidget {
  const _InlineMetaTag({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: theme.textTheme.muted.copyWith(fontSize: 12),
        ),
        Text(
          value,
          style: theme.textTheme.small.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
