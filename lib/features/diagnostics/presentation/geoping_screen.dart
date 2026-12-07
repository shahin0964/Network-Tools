import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/host_validator.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_badge.dart';
import '../data/diagnostics_repository.dart';

class GeoPingScreen extends ConsumerStatefulWidget {
  const GeoPingScreen({super.key});

  @override
  ConsumerState<GeoPingScreen> createState() => _GeoPingScreenState();
}

class _GeoPingScreenState extends ConsumerState<GeoPingScreen> {
  final _ctrl = TextEditingController(text: '1.1.1.1');
  bool _loading = false;
  String? _error;
  String? _resolvedIp;
  IpGeoTag? _geoTag;
  String? _cityRegion;
  String? _asn;
  final List<double> _rtts = [];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _runGeoPing() async {
    final target = _ctrl.text.trim();
    if (!HostValidator.isValidHostOrIp(target)) {
      setState(() => _error = 'Enter a valid domain name or IP address.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _resolvedIp = null;
      _geoTag = null;
      _cityRegion = null;
      _asn = null;
      _rtts.clear();
    });

    try {
      final addrs = await InternetAddress.lookup(target);
      if (addrs.isEmpty) throw const SocketException('Unable to resolve host.');
      final ip = addrs.first.address;

      final diag = ref.read(diagnosticsRepositoryProvider);
      final geo = await diag.lookupIpGeoTag(ip);

      String? cityRegion;
      String? asn;
      try {
        final res = await ref.read(dioProvider).get<Map<String, dynamic>>('https://ipwho.is/$ip');
        final d = res.data;
        if (d != null && d['success'] == true) {
          cityRegion = [d['city'], d['region']].where((e) => e != null && '$e'.isNotEmpty).join(', ');
          final conn = d['connection'] as Map<String, dynamic>?;
          if (conn?['asn'] != null) asn = 'AS${conn!['asn']}';
        }
      } catch (_) {}

      final samples = <double>[];
      for (var i = 1; i <= 4; i++) {
        final p = await diag.pingOnce(ip, i, timeoutMs: 2000);
        if (p.success && p.rttMs != null) {
          samples.add(p.rttMs!);
        }
      }

      if (!mounted) return;
      setState(() {
        _resolvedIp = ip;
        _geoTag = geo;
        _cityRegion = cityRegion;
        _asn = asn;
        _rtts.addAll(samples);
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

  @override
  Widget build(BuildContext context) {
    final avg = _rtts.isEmpty ? null : _rtts.reduce((a, b) => a + b) / _rtts.length;
    final min = _rtts.isEmpty ? null : _rtts.reduce((a, b) => a < b ? a : b);
    final max = _rtts.isEmpty ? null : _rtts.reduce((a, b) => a > b ? a : b);

    return Scaffold(
      appBar: AppBar(title: const Text('GeoPing')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _ctrl,
            decoration: const InputDecoration(labelText: 'Domain or IP Address'),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _loading ? null : _runGeoPing,
            icon: const Icon(Icons.public_rounded),
            label: Text(_loading ? 'Resolving & Pinging...' : 'Run GeoPing'),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const StateLoadingView(message: 'Resolving geolocation & measuring RTT...')
          else if (_error != null)
            StateErrorView(message: _error!, onRetry: _runGeoPing)
          else if (_resolvedIp != null) ...[
            InfoCard(
              title: 'Target Geolocation',
              trailing: _geoTag != null
                  ? StatusBadge(label: '${_geoTag!.flag} ${_geoTag!.country}', tone: BadgeTone.info)
                  : null,
              children: [
                KeyValueRow(label: 'Resolved IP', value: _resolvedIp!, monospace: true),
                KeyValueRow(label: 'Country', value: _geoTag != null ? '${_geoTag!.flag} ${_geoTag!.country}' : 'Unknown'),
                if (_cityRegion != null && _cityRegion!.isNotEmpty)
                  KeyValueRow(label: 'City / Region', value: _cityRegion!),
                if (_geoTag?.isp != null) KeyValueRow(label: 'ISP / Org', value: _geoTag!.isp!),
                if (_asn != null) KeyValueRow(label: 'ASN', value: _asn!, monospace: true),
              ],
            ),
            const SizedBox(height: 12),
            InfoCard(
              title: 'Ping Latency (4 Probes)',
              children: [
                KeyValueRow(label: 'Replies', value: '${_rtts.length} / 4', monospace: true),
                KeyValueRow(label: 'Min RTT', value: min != null ? '${min.toStringAsFixed(2)} ms' : 'Timeout', monospace: true),
                KeyValueRow(label: 'Avg RTT', value: avg != null ? '${avg.toStringAsFixed(2)} ms' : 'Timeout', monospace: true),
                KeyValueRow(label: 'Max RTT', value: max != null ? '${max.toStringAsFixed(2)} ms' : 'Timeout', monospace: true),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
