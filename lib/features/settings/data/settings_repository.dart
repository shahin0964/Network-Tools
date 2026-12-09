import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.defaultTimeoutMs = 2000,
    this.defaultPingCount = 4,
    this.speedTestConsentAccepted = false,
    this.speedNotifEnabled = false,
    this.speedNotifUnit = 'auto_bytes',
  });

  final ThemeMode themeMode;
  final int defaultTimeoutMs;
  final int defaultPingCount;
  final bool speedTestConsentAccepted;
  final bool speedNotifEnabled;
  final String speedNotifUnit;

  AppSettings copyWith({
    ThemeMode? themeMode,
    int? defaultTimeoutMs,
    int? defaultPingCount,
    bool? speedTestConsentAccepted,
    bool? speedNotifEnabled,
    String? speedNotifUnit,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      defaultTimeoutMs: defaultTimeoutMs ?? this.defaultTimeoutMs,
      defaultPingCount: defaultPingCount ?? this.defaultPingCount,
      speedTestConsentAccepted: speedTestConsentAccepted ?? this.speedTestConsentAccepted,
      speedNotifEnabled: speedNotifEnabled ?? this.speedNotifEnabled,
      speedNotifUnit: speedNotifUnit ?? this.speedNotifUnit,
    );
  }
}

final settingsNotifierProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

class SettingsNotifier extends Notifier<AppSettings> {
  static const _kTheme = 'theme_mode';
  static const _kTimeout = 'default_timeout_ms';
  static const _kPingCount = 'default_ping_count';
  static const _kSpeedConsent = 'speed_consent';
  static const _kSpeedNotifEnabled = 'speed_notif_enabled';
  static const _kSpeedNotifUnit = 'speed_notif_unit';

  @override
  AppSettings build() {
    _load();
    return const AppSettings();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final themeIndex = prefs.getInt(_kTheme) ?? ThemeMode.system.index;
    state = AppSettings(
      themeMode: ThemeMode.values[themeIndex.clamp(0, ThemeMode.values.length - 1)],
      defaultTimeoutMs: prefs.getInt(_kTimeout) ?? 2000,
      defaultPingCount: prefs.getInt(_kPingCount) ?? 4,
      speedTestConsentAccepted: prefs.getBool(_kSpeedConsent) ?? false,
      speedNotifEnabled: prefs.getBool(_kSpeedNotifEnabled) ?? false,
      speedNotifUnit: prefs.getString(_kSpeedNotifUnit) ?? 'auto_bytes',
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kTheme, mode.index);
  }

  Future<void> setDefaultTimeoutMs(int ms) async {
    state = state.copyWith(defaultTimeoutMs: ms);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kTimeout, ms);
  }

  Future<void> setDefaultPingCount(int count) async {
    state = state.copyWith(defaultPingCount: count);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kPingCount, count);
  }

  Future<void> setSpeedTestConsent(bool accepted) async {
    state = state.copyWith(speedTestConsentAccepted: accepted);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kSpeedConsent, accepted);
  }

  Future<void> setSpeedNotifEnabled(bool enabled) async {
    state = state.copyWith(speedNotifEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kSpeedNotifEnabled, enabled);
  }

  Future<void> setSpeedNotifUnit(String unit) async {
    state = state.copyWith(speedNotifUnit: unit);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSpeedNotifUnit, unit);
  }
}
