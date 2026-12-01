import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/host_validator.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../history/data/history_repository.dart';
import '../data/diagnostics_repository.dart';

class WhoisScreen extends ConsumerStatefulWidget {
  const WhoisScreen({super.key});

  @override
  ConsumerState<WhoisScreen> createState() => _WhoisScreenState();
}

class _WhoisScreenState extends ConsumerState<WhoisScreen> {
  final _ctrl = TextEditingController(text: 'example.com');
  bool _loading = false;
  String? _output;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final query = _ctrl.text.trim();
    if (!HostValidator.isValidHostOrIp(query)) {
      setState(() => _error = 'Enter a valid domain or IP address.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(diagnosticsRepositoryProvider).lookupRdapOrWhois(query);
      if (!mounted) return;
      setState(() {
        _output = res;
        _loading = false;
      });
      await ref.read(historyRepositoryProvider).record(
        toolType: 'WHOIS/RDAP',
        target: query,
        summary: 'RDAP/WHOIS record retrieved',
        payload: {'length': res.length},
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
      appBar: AppBar(title: const Text('WHOIS / RDAP Lookup')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _ctrl,
            decoration: const InputDecoration(labelText: 'Domain or IP Address'),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _loading ? null : _lookup,
            icon: const Icon(Icons.travel_explore_rounded),
            label: const Text('Query RDAP / WHOIS'),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const StateLoadingView(message: 'Querying RDAP / WHOIS...')
          else if (_error != null)
            StateErrorView(message: _error!, onRetry: _lookup)
          else if (_output != null)
            InfoCard(
              title: 'Registration Data',
              children: [
                SelectableText(
                  _output!,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
