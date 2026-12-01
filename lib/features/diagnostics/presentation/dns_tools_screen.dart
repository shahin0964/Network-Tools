import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/host_validator.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../history/data/history_repository.dart';
import '../data/diagnostics_repository.dart';

class DnsToolsScreen extends ConsumerStatefulWidget {
  const DnsToolsScreen({super.key});

  @override
  ConsumerState<DnsToolsScreen> createState() => _DnsToolsScreenState();
}

class _DnsToolsScreenState extends ConsumerState<DnsToolsScreen> {
  final _inputCtrl = TextEditingController(text: 'example.com');
  String _recordType = 'A';
  bool _reverseMode = false;
  bool _loading = false;
  List<DnsAnswer> _answers = [];
  String? _error;

  static const _types = ['A', 'AAAA', 'MX', 'TXT', 'NS', 'CNAME'];

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final target = _inputCtrl.text.trim();
    if (_reverseMode && !HostValidator.isValidIp(target)) {
      setState(() => _error = 'Enter a valid IPv4 or IPv6 address for Reverse DNS.');
      return;
    }
    if (!_reverseMode && !HostValidator.isValidHostname(target)) {
      setState(() => _error = 'Enter a valid domain name (e.g. example.com).');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _answers = [];
    });

    try {
      final repo = ref.read(diagnosticsRepositoryProvider);
      if (_reverseMode) {
        final ptrs = await repo.reverseDns(target);
        if (!mounted) return;
        setState(() {
          _answers = [DnsAnswer(provider: 'System Resolver (PTR)', recordType: 'PTR', values: ptrs)];
          _loading = false;
        });
      } else {
        final res = await repo.checkDnsPropagation(target, _recordType);
        if (!mounted) return;
        setState(() {
          _answers = res;
          _loading = false;
        });
      }
      await ref.read(historyRepositoryProvider).record(
        toolType: _reverseMode ? 'Reverse DNS' : 'DNS ($_recordType)',
        target: target,
        summary: '${_answers.expand((a) => a.values).length} records returned',
        payload: {
          'answers': _answers.map((a) => {'provider': a.provider, 'values': a.values}).toList(),
        },
      );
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
    return Scaffold(
      appBar: AppBar(title: const Text('DNS & Propagation')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Reverse DNS (PTR Lookup)'),
            value: _reverseMode,
            onChanged: (v) => setState(() => _reverseMode = v),
          ),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _inputCtrl,
                  decoration: InputDecoration(
                    labelText: _reverseMode ? 'IP Address' : 'Domain Name',
                  ),
                ),
              ),
              if (!_reverseMode) ...[
                const SizedBox(width: 8),
                DropdownButton<String>(
                  value: _recordType,
                  items: _types.map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _recordType = v);
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _loading ? null : _lookup,
            icon: const Icon(Icons.dns_rounded),
            label: Text(_reverseMode ? 'Resolve PTR' : 'Query & Check Propagation'),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const StateLoadingView(message: 'Querying DNS resolvers...')
          else if (_error != null)
            StateErrorView(message: _error!, onRetry: _lookup)
          else
            for (final ans in _answers) ...[
              InfoCard(
                title: '${ans.provider} (${ans.recordType})',
                children: [
                  if (ans.error != null)
                    Text('Error: ${ans.error}')
                  else if (ans.values.isEmpty)
                    const Text('No records found.')
                  else
                    SelectableText(
                      ans.values.join('\n'),
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}
