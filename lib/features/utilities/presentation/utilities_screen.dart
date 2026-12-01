import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../core/utils/ip_utils.dart';
import '../../../core/widgets/info_card.dart';

class UtilitiesScreen extends StatefulWidget {
  const UtilitiesScreen({super.key});

  @override
  State<UtilitiesScreen> createState() => _UtilitiesScreenState();
}

class _UtilitiesScreenState extends State<UtilitiesScreen> {
  String _tab = 'subnet'; // subnet | convert | url | base64 | qr

  // Subnet / IPv6
  final _cidrCtrl = TextEditingController(text: '192.168.1.42/24');
  final _ipv6Ctrl = TextEditingController(text: '2001:db8::1');
  final _macCtrl = TextEditingController(text: 'aa-bb-cc-dd-ee-ff');

  // URL / Base64 / QR
  final _urlCtrl = TextEditingController(text: 'https://example.com:8443/api/v1?host=1.1.1.1');
  final _b64Ctrl = TextEditingController(text: 'Network Tools');
  bool _b64Decode = false;
  final _qrSsidCtrl = TextEditingController(text: 'MyNetwork');
  final _qrPassCtrl = TextEditingController();

  @override
  void dispose() {
    _cidrCtrl.dispose();
    _ipv6Ctrl.dispose();
    _macCtrl.dispose();
    _urlCtrl.dispose();
    _b64Ctrl.dispose();
    _qrSsidCtrl.dispose();
    _qrPassCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Network Utilities')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'subnet', label: Text('Subnet/CIDR')),
                ButtonSegment(value: 'convert', label: Text('IP/MAC/IPv6')),
                ButtonSegment(value: 'url', label: Text('URL Parser')),
                ButtonSegment(value: 'base64', label: Text('Base64')),
                ButtonSegment(value: 'qr', label: Text('Wi-Fi QR')),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
          const SizedBox(height: 16),
          if (_tab == 'subnet') _buildSubnetTab(),
          if (_tab == 'convert') _buildConvertTab(),
          if (_tab == 'url') _buildUrlTab(),
          if (_tab == 'base64') _buildBase64Tab(),
          if (_tab == 'qr') _buildQrTab(),
        ],
      ),
    );
  }

  Widget _buildSubnetTab() {
    Ipv4SubnetInfo? info;
    String? err;
    try {
      info = IpUtils.calculateIpv4Subnet(_cidrCtrl.text.trim());
    } catch (e) {
      err = e.toString();
    }
    return Column(
      children: [
        TextField(
          controller: _cidrCtrl,
          decoration: const InputDecoration(labelText: 'IPv4 CIDR (e.g. 192.168.1.42/24)'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        if (err != null)
          Text(err, style: TextStyle(color: Theme.of(context).colorScheme.error))
        else if (info != null)
          InfoCard(
            title: 'IPv4 Subnet Breakdown',
            children: [
              KeyValueRow(label: 'Network', value: info.networkAddress, monospace: true),
              KeyValueRow(label: 'Broadcast', value: info.broadcastAddress, monospace: true),
              KeyValueRow(label: 'Subnet Mask', value: info.subnetMask, monospace: true),
              KeyValueRow(label: 'Wildcard Mask', value: info.wildcardMask, monospace: true),
              KeyValueRow(label: 'First Host', value: info.firstUsableHost, monospace: true),
              KeyValueRow(label: 'Last Host', value: info.lastUsableHost, monospace: true),
              KeyValueRow(label: 'Usable Hosts', value: '${info.usableHosts}', monospace: true),
              KeyValueRow(label: 'Class / Scope', value: '${info.ipClass} • ${info.isPrivate ? "Private" : "Public"}'),
            ],
          ),
      ],
    );
  }

  Widget _buildConvertTab() {
    String? ipv4Bin, ipv4Hex, ipv4Int, ipv6Exp, macColon, macHyphen, macCisco;
    try {
      final ip = _cidrCtrl.text.split('/').first.trim();
      ipv4Bin = IpUtils.ipv4ToBinary(ip);
      ipv4Hex = IpUtils.ipv4ToHex(ip);
      ipv4Int = IpUtils.ipv4ToInt(ip).toString();
    } catch (_) {}
    try {
      ipv6Exp = IpUtils.expandIpv6(_ipv6Ctrl.text.trim());
    } catch (_) {}
    try {
      macColon = IpUtils.normalizeMac(_macCtrl.text.trim());
      macHyphen = IpUtils.formatMacHyphen(_macCtrl.text.trim());
      macCisco = IpUtils.formatMacCisco(_macCtrl.text.trim());
    } catch (_) {}

    return Column(
      children: [
        InfoCard(
          title: 'IPv4 Representation',
          children: [
            TextField(
              controller: _cidrCtrl,
              decoration: const InputDecoration(labelText: 'IPv4 Address'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            KeyValueRow(label: 'Binary', value: ipv4Bin ?? 'Invalid IPv4', monospace: true),
            KeyValueRow(label: 'Hexadecimal', value: ipv4Hex ?? 'Invalid IPv4', monospace: true),
            KeyValueRow(label: '32-bit Integer', value: ipv4Int ?? 'Invalid IPv4', monospace: true),
          ],
        ),
        const SizedBox(height: 12),
        InfoCard(
          title: 'IPv6 Expander',
          children: [
            TextField(
              controller: _ipv6Ctrl,
              decoration: const InputDecoration(labelText: 'IPv6 Address'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            KeyValueRow(label: 'Expanded (128-bit)', value: ipv6Exp ?? 'Invalid IPv6', monospace: true),
          ],
        ),
        const SizedBox(height: 12),
        InfoCard(
          title: 'MAC Address Formatter',
          children: [
            TextField(
              controller: _macCtrl,
              decoration: const InputDecoration(labelText: 'MAC Address'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            KeyValueRow(label: 'Colon (IEEE)', value: macColon ?? 'Invalid MAC', monospace: true),
            KeyValueRow(label: 'Hyphen', value: macHyphen ?? 'Invalid MAC', monospace: true),
            KeyValueRow(label: 'Cisco Dot', value: macCisco ?? 'Invalid MAC', monospace: true),
          ],
        ),
      ],
    );
  }

  Widget _buildUrlTab() {
    final uri = Uri.tryParse(_urlCtrl.text.trim());
    return Column(
      children: [
        TextField(
          controller: _urlCtrl,
          decoration: const InputDecoration(labelText: 'URL'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        if (uri != null)
          InfoCard(
            title: 'Parsed Components',
            children: [
              KeyValueRow(label: 'Scheme', value: uri.scheme.isEmpty ? '—' : uri.scheme, monospace: true),
              KeyValueRow(label: 'Host', value: uri.host.isEmpty ? '—' : uri.host, monospace: true),
              KeyValueRow(label: 'Port', value: uri.hasPort ? '${uri.port}' : 'Default', monospace: true),
              KeyValueRow(label: 'Path', value: uri.path.isEmpty ? '/' : uri.path, monospace: true),
              KeyValueRow(
                label: 'Query Params',
                value: uri.queryParameters.isEmpty
                    ? 'None'
                    : uri.queryParameters.entries.map((e) => '${e.key}=${e.value}').join('\n'),
                monospace: true,
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildBase64Tab() {
    String result;
    try {
      if (_b64Decode) {
        result = utf8.decode(base64Decode(_b64Ctrl.text.trim()));
      } else {
        result = base64Encode(utf8.encode(_b64Ctrl.text));
      }
    } catch (e) {
      result = 'Invalid Base64 input';
    }
    return Column(
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(_b64Decode ? 'Mode: Decode Base64 → UTF-8' : 'Mode: Encode UTF-8 → Base64'),
          value: _b64Decode,
          onChanged: (v) => setState(() => _b64Decode = v),
        ),
        TextField(
          controller: _b64Ctrl,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Input'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        InfoCard(
          title: 'Output',
          children: [
            SelectableText(result, style: const TextStyle(fontFamily: 'monospace')),
          ],
        ),
      ],
    );
  }

  Widget _buildQrTab() {
    final ssid = _qrSsidCtrl.text.trim();
    final pass = _qrPassCtrl.text;
    final auth = pass.isEmpty ? 'nopass' : 'WPA';
    final payload = 'WIFI:T:$auth;S:$ssid;P:$pass;;';

    return Column(
      children: [
        TextField(
          controller: _qrSsidCtrl,
          decoration: const InputDecoration(labelText: 'Wi-Fi SSID'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _qrPassCtrl,
          decoration: const InputDecoration(labelText: 'Password (leave blank for Open)'),
          obscureText: true,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        InfoCard(
          title: 'Wi-Fi Share QR Code',
          children: [
            Center(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: QrImageView(
                  data: payload,
                  version: QrVersions.auto,
                  size: 190,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
