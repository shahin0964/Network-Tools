import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/permissions/permission_service.dart';
import '../../../core/platform/native_channel.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_badge.dart';

class CellularScreen extends ConsumerStatefulWidget {
  const CellularScreen({super.key});

  @override
  ConsumerState<CellularScreen> createState() => _CellularScreenState();
}

class _CellularScreenState extends ConsumerState<CellularScreen> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;
  bool _permanentlyDenied = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(nativeChannelProvider).invokeMap('getCellularInfo');
      if (!mounted) return;
      setState(() {
        _data = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _requestPhonePermission() async {
    final res = await ref.read(permissionServiceProvider).requestPhoneStatePermission();
    if (!mounted) return;
    if (res == AppPermissionResult.granted) {
      await _load();
    } else {
      setState(() {
        _permanentlyDenied = res == AppPermissionResult.permanentlyDenied;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mobile Network'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const StateLoadingView(message: 'Reading cellular radio state...')
          : _error != null
              ? StateErrorView(message: _error!, onRetry: _load)
              : _buildBody(),
    );
  }

  Widget _buildBody() {
    final d = _data!;
    final hasPerm = d['hasPhonePermission'] as bool? ?? false;
    final sims = (d['sims'] as List<dynamic>? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final generation = (d['generation'] as String?) ?? 'Unknown';
    final tech = (d['technology'] as String?) ?? 'Unknown';
    final dataState = (d['dataState'] as String?) ?? 'Unknown';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!hasPerm) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Phone State Permission Not Granted',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Grant READ_PHONE_STATE to inspect exact cellular generation (2G/3G/4G/5G) and dual-SIM slot details.',
                  ),
                  const SizedBox(height: 12),
                  if (_permanentlyDenied)
                    FilledButton.icon(
                      onPressed: () => ref.read(permissionServiceProvider).openSystemSettings(),
                      icon: const Icon(Icons.settings_rounded),
                      label: const Text('Open Settings'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: _requestPhonePermission,
                      icon: const Icon(Icons.verified_user_outlined),
                      label: const Text('Grant Phone Permission'),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        InfoCard(
          title: 'Cellular Radio & Data',
          trailing: StatusBadge(
            label: generation == 'Unknown' ? dataState : '$generation ($tech)',
            tone: dataState == 'Connected' ? BadgeTone.success : BadgeTone.neutral,
          ),
          children: [
            KeyValueRow(label: 'Network Type', value: '$generation — $tech'),
            KeyValueRow(label: 'Data Connection', value: dataState),
            KeyValueRow(label: 'Network Operator', value: (d['networkOperatorName'] as String?) ?? 'Unavailable'),
            KeyValueRow(label: 'SIM Operator', value: (d['simOperatorName'] as String?) ?? 'Unavailable'),
            KeyValueRow(label: 'Country ISO', value: ((d['networkCountryIso'] as String?) ?? 'Unavailable').toUpperCase()),
            KeyValueRow(label: 'Roaming', value: (d['isRoaming'] as bool? ?? false) ? 'Yes' : 'No'),
            KeyValueRow(
              label: 'Signal Strength',
              value: d['signalDbm'] != null ? '${d['signalDbm']} dBm (Level ${d['signalLevel'] ?? "?"}/4)' : 'Unavailable',
              monospace: true,
            ),
            KeyValueRow(label: 'SIM Slots Supported', value: '${d['phoneCount'] ?? 1}', monospace: true),
          ],
        ),
        const SizedBox(height: 12),
        InfoCard(
          title: 'Active SIMs (${sims.length})',
          children: [
            if (sims.isEmpty)
              Text(hasPerm ? 'No active SIM subscriptions detected.' : 'Grant phone permission to view SIM details.')
            else
              for (final sim in sims)
                KeyValueRow(
                  label: 'SIM ${(sim['slotIndex'] as int? ?? 0) + 1} ${(sim['isEmbedded'] == true) ? "(eSIM)" : ""}',
                  value: '${sim['carrierName'] ?? sim['displayName'] ?? "Unknown"} (${(sim['countryIso'] as String? ?? "").toUpperCase()})',
                ),
          ],
        ),
      ],
    );
  }
}
