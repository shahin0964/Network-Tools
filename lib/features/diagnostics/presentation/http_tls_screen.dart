import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/info_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_badge.dart';
import '../../history/data/history_repository.dart';
import '../data/diagnostics_repository.dart';

class HttpTlsScreen extends ConsumerStatefulWidget {
  const HttpTlsScreen({super.key, this.initialUrl});
  final String? initialUrl;

  @override
  ConsumerState<HttpTlsScreen> createState() => _HttpTlsScreenState();
}

class _HttpTlsScreenState extends ConsumerState<HttpTlsScreen> {
  late final TextEditingController _urlCtrl = TextEditingController(
    text: (widget.initialUrl != null && widget.initialUrl!.isNotEmpty) ? widget.initialUrl! : 'https://example.com',
  );
  String _method = 'GET';
  bool _loading = false;
  HttpInspectResult? _httpRes;
  TlsCertificateResult? _tlsRes;
  String? _error;

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _inspect() async {
    var raw = _urlCtrl.text.trim();
    if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
      raw = 'https://$raw';
    }
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) {
      setState(() => _error = 'Enter a valid URL (e.g. https://example.com).');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _httpRes = null;
      _tlsRes = null;
    });

    final repo = ref.read(diagnosticsRepositoryProvider);
    try {
      final httpRes = await repo.inspectHttp(url: raw, method: _method);
      TlsCertificateResult? tlsRes;
      if (uri.scheme == 'https') {
        try {
          tlsRes = await repo.inspectTlsCertificate(uri.host, port: uri.hasPort ? uri.port : 443);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _httpRes = httpRes;
        _tlsRes = tlsRes;
        _loading = false;
      });
      await ref.read(historyRepositoryProvider).record(
        toolType: 'HTTP/TLS',
        target: raw,
        summary: 'HTTP ${httpRes.statusCode} (${httpRes.elapsedMs} ms)',
        payload: {'status': httpRes.statusCode, 'elapsedMs': httpRes.elapsedMs},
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
      appBar: AppBar(title: const Text('HTTP & TLS Inspector')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              DropdownButton<String>(
                value: _method,
                items: const [
                  DropdownMenuItem(value: 'GET', child: Text('GET')),
                  DropdownMenuItem(value: 'HEAD', child: Text('HEAD')),
                  DropdownMenuItem(value: 'POST', child: Text('POST')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _method = v);
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _urlCtrl,
                  decoration: const InputDecoration(labelText: 'URL'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _loading ? null : _inspect,
            icon: const Icon(Icons.security_rounded),
            label: const Text('Send Request & Inspect TLS'),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const StateLoadingView(message: 'Inspecting HTTP response & TLS handshake...')
          else if (_error != null)
            StateErrorView(message: _error!, onRetry: _inspect)
          else ...[
            if (_tlsRes != null) ...[
              InfoCard(
                title: 'SSL/TLS Certificate',
                trailing: StatusBadge(
                  label: '${_tlsRes!.daysRemaining}d left',
                  tone: _tlsRes!.daysRemaining > 14 ? BadgeTone.success : BadgeTone.warning,
                ),
                children: [
                  KeyValueRow(label: 'Subject', value: _tlsRes!.subject, monospace: true),
                  KeyValueRow(label: 'Issuer', value: _tlsRes!.issuer, monospace: true),
                  KeyValueRow(
                    label: 'Valid From',
                    value: DateFormat('yyyy-MM-dd').format(_tlsRes!.validFrom),
                    monospace: true,
                  ),
                  KeyValueRow(
                    label: 'Valid Until',
                    value: DateFormat('yyyy-MM-dd').format(_tlsRes!.validUntil),
                    monospace: true,
                  ),
                  KeyValueRow(label: 'SHA-1', value: _tlsRes!.sha1Fingerprint, monospace: true),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (_httpRes != null) ...[
              InfoCard(
                title: 'HTTP Response',
                trailing: StatusBadge(
                  label: '${_httpRes!.statusCode} (${_httpRes!.elapsedMs} ms)',
                  tone: _httpRes!.statusCode < 400 ? BadgeTone.success : BadgeTone.warning,
                ),
                children: [
                  if (_httpRes!.redirectLocation != null)
                    KeyValueRow(label: 'Location', value: _httpRes!.redirectLocation!, monospace: true),
                  for (final entry in _httpRes!.headers.entries)
                    KeyValueRow(
                      label: entry.key,
                      value: entry.value.join(', '),
                      monospace: true,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_httpRes!.bodyPreview.isNotEmpty)
                InfoCard(
                  title: 'Body Preview',
                  children: [
                    SelectableText(
                      _httpRes!.bodyPreview,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                  ],
                ),
            ],
          ],
        ],
      ),
    );
  }
}
