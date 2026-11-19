import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/components.dart';

/// Live upstream (WAN) bandwidth for a tenant MikroTik router.
///
/// The ISP backend performs the two counter reads; this client only classifies
/// them. Rules match the web module exactly: a pinned interface wins, then the
/// IPv4 default route, then WAN markers in name/comment. A disconnected router
/// and a missing counter are never rendered as 0 Kbps.
enum UpstreamStatus { live, routerDisconnected, noLiveData, noUpstream }

class UpstreamBandwidthUnavailable implements Exception {
  const UpstreamBandwidthUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

class UpstreamInterfaceReading {
  const UpstreamInterfaceReading({
    required this.name,
    required this.running,
    required this.disabled,
    required this.hasCounters,
    required this.rxBytes,
    required this.txBytes,
    required this.at,
    this.comment,
    this.previousRxBytes,
    this.previousTxBytes,
    this.previousAt,
  });

  final String name;
  final String? comment;
  final bool running;
  final bool disabled;
  final bool hasCounters;
  final int rxBytes;
  final int txBytes;
  final int at;
  final int? previousRxBytes;
  final int? previousTxBytes;
  final int? previousAt;

  static UpstreamInterfaceReading? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name']?.toString() ?? '';
    if (name.isEmpty) return null;
    final current = raw['current'];
    final previous = raw['previous'];
    int read(Object? source, String key) {
      if (source is! Map) return 0;
      final value = source[key];
      return value is num && value >= 0 ? value.toInt() : 0;
    }

    return UpstreamInterfaceReading(
      name: name,
      comment: raw['comment']?.toString(),
      running: raw['running'] == true,
      disabled: raw['disabled'] == true,
      hasCounters: raw['hasCounters'] == true,
      rxBytes: read(current, 'rxBytes'),
      txBytes: read(current, 'txBytes'),
      at: read(current, 'at'),
      previousRxBytes: previous is Map ? read(previous, 'rxBytes') : null,
      previousTxBytes: previous is Map ? read(previous, 'txBytes') : null,
      previousAt: previous is Map ? read(previous, 'at') : null,
    );
  }
}

class UpstreamBandwidthSnapshot {
  const UpstreamBandwidthSnapshot({
    required this.connected,
    required this.interfaces,
    required this.defaultRouteInterfaces,
    this.networkName,
    this.override,
    this.error,
  });

  final bool connected;
  final String? networkName;
  final String? override;
  final String? error;
  final List<String> defaultRouteInterfaces;
  final List<UpstreamInterfaceReading> interfaces;

  static UpstreamBandwidthSnapshot parse(Object? raw) {
    if (raw is! Map) {
      throw const UpstreamBandwidthUnavailable(
        'The bandwidth service returned an unexpected response.',
      );
    }
    final network = raw['network'];
    final interfaces = raw['interfaces'];
    return UpstreamBandwidthSnapshot(
      connected: raw['connected'] == true,
      networkName: network is Map ? network['name']?.toString() : null,
      override: raw['override']?.toString(),
      error: raw['error']?.toString(),
      defaultRouteInterfaces: raw['defaultRouteInterfaces'] is List
          ? (raw['defaultRouteInterfaces'] as List)
                .map((value) => value.toString())
                .toList(growable: false)
          : const <String>[],
      interfaces: interfaces is List
          ? interfaces
                .map(UpstreamInterfaceReading.tryParse)
                .whereType<UpstreamInterfaceReading>()
                .toList(growable: false)
          : const <UpstreamInterfaceReading>[],
    );
  }
}

class UpstreamRate {
  const UpstreamRate(this.name, this.downloadBps, this.uploadBps, this.label);
  final String name;
  final int? downloadBps;
  final int? uploadBps;
  final String label;
}

class UpstreamBandwidthView {
  const UpstreamBandwidthView({
    required this.status,
    required this.downloadBps,
    required this.uploadBps,
    required this.rates,
    required this.manual,
  });

  final UpstreamStatus status;
  final int? downloadBps;
  final int? uploadBps;
  final List<UpstreamRate> rates;
  final bool manual;

  static const int staleAfterMs = 60000;
  static final RegExp _wanMarker = RegExp(
    r'\b(wan|upstream|uplink|internet)\b',
    caseSensitive: false,
  );

  /// Download is router-to-ISP receive (rx); upload is transmit (tx). Both are
  /// viewed from the router's own interface counters.
  static UpstreamBandwidthView fromSnapshot(
    UpstreamBandwidthSnapshot snapshot, {
    DateTime? now,
  }) {
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final usable = snapshot.interfaces
        .where((item) => item.running && !item.disabled)
        .map((item) => item.name)
        .toSet();
    final override = snapshot.override;
    var manual = false;
    List<String> selected;
    if (override != null && override.isNotEmpty) {
      manual = true;
      selected = snapshot.interfaces.any((item) => item.name == override)
          ? <String>[override]
          : const <String>[];
    } else {
      selected = snapshot.defaultRouteInterfaces
          .where(usable.contains)
          .toSet()
          .toList(growable: false);
      if (selected.isEmpty) {
        selected = snapshot.interfaces
            .where(
              (item) =>
                  usable.contains(item.name) &&
                  _wanMarker.hasMatch('${item.name} ${item.comment ?? ''}'),
            )
            .map((item) => item.name)
            .toSet()
            .toList(growable: false);
      }
    }

    if (!snapshot.connected) {
      return UpstreamBandwidthView(
        status: UpstreamStatus.routerDisconnected,
        downloadBps: null,
        uploadBps: null,
        rates: const <UpstreamRate>[],
        manual: manual,
      );
    }
    if (selected.isEmpty) {
      return UpstreamBandwidthView(
        status: UpstreamStatus.noUpstream,
        downloadBps: null,
        uploadBps: null,
        rates: const <UpstreamRate>[],
        manual: manual,
      );
    }

    final byName = {for (final item in snapshot.interfaces) item.name: item};
    final rates = <UpstreamRate>[];
    for (final name in selected) {
      final item = byName[name];
      if (item == null) continue;
      if (!item.hasCounters) {
        rates.add(UpstreamRate(name, null, null, 'No data'));
        continue;
      }
      if (timestamp - item.at > staleAfterMs) {
        rates.add(UpstreamRate(name, null, null, 'Stale'));
        continue;
      }
      final previousAt = item.previousAt;
      final previousRx = item.previousRxBytes;
      final previousTx = item.previousTxBytes;
      if (previousAt == null ||
          previousRx == null ||
          previousTx == null ||
          item.at <= previousAt) {
        rates.add(UpstreamRate(name, null, null, 'No data'));
        continue;
      }
      if (item.rxBytes < previousRx || item.txBytes < previousTx) {
        rates.add(UpstreamRate(name, null, null, 'Counter reset'));
        continue;
      }
      final seconds = (item.at - previousAt) / 1000;
      rates.add(
        UpstreamRate(
          name,
          (((item.rxBytes - previousRx) * 8) / seconds).round(),
          (((item.txBytes - previousTx) * 8) / seconds).round(),
          'Live',
        ),
      );
    }

    final live = rates.where((rate) => rate.downloadBps != null);
    if (live.isEmpty) {
      return UpstreamBandwidthView(
        status: UpstreamStatus.noLiveData,
        downloadBps: null,
        uploadBps: null,
        rates: rates,
        manual: manual,
      );
    }
    return UpstreamBandwidthView(
      status: UpstreamStatus.live,
      downloadBps: live.fold<int>(0, (sum, rate) => sum + (rate.downloadBps ?? 0)),
      uploadBps: live.fold<int>(0, (sum, rate) => sum + (rate.uploadBps ?? 0)),
      rates: rates,
      manual: manual,
    );
  }
}

/// Mbps above one megabit, Kbps below it. A missing reading is an em dash.
String formatBandwidth(int? bitsPerSecond) {
  if (bitsPerSecond == null || bitsPerSecond < 0) return '—';
  if (bitsPerSecond >= 1000000) {
    return '${(bitsPerSecond / 1000000).toStringAsFixed(2)} Mbps';
  }
  return '${(bitsPerSecond / 1000).round()} Kbps';
}

/// Authenticated read through the ISP integration backend. The Supabase access
/// token is the only credential; no router secret reaches the device.
class UpstreamBandwidthService {
  UpstreamBandwidthService(this.client, {Uri? baseUrl})
    : baseUrl = baseUrl ?? Uri.tryParse(const String.fromEnvironment('API_BASE_URL'));

  final SupabaseClient client;
  final Uri? baseUrl;

  Future<UpstreamBandwidthSnapshot> load({String? networkId}) async {
    final base = baseUrl;
    if (base == null || base.toString().trim().isEmpty) {
      throw const UpstreamBandwidthUnavailable(
        'Live bandwidth needs the ISP backend. This build has no API_BASE_URL.',
      );
    }
    final session = client.auth.currentSession;
    if (session == null) {
      throw const UpstreamBandwidthUnavailable('Please sign in again.');
    }
    final path =
        '${base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path}/v1/upstream';
    final uri = base.replace(
      path: path,
      queryParameters: networkId == null ? null : {'networkId': networkId},
    );
    http.Response response;
    try {
      response = await http
          .get(
            uri,
            headers: {
              'authorization': 'Bearer ${session.accessToken}',
              'accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const UpstreamBandwidthUnavailable(
        'The bandwidth service could not be reached. Check your connection.',
      );
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const UpstreamBandwidthUnavailable(
        'Your role does not have a network view permission.',
      );
    }
    if (response.statusCode == 503) {
      throw const UpstreamBandwidthUnavailable(
        'Live bandwidth is temporarily unavailable.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const UpstreamBandwidthUnavailable(
        'Live bandwidth could not be read.',
      );
    }
    return UpstreamBandwidthSnapshot.parse(jsonDecode(response.body));
  }
}

/// Dashboard card. It polls every 15 seconds and renders loading, error,
/// disconnected, empty and live states explicitly.
class UpstreamBandwidthCard extends StatefulWidget {
  const UpstreamBandwidthCard({super.key, this.loader, this.poll = true});

  /// Injectable for tests; defaults to the authenticated backend read.
  final Future<UpstreamBandwidthSnapshot> Function()? loader;
  final bool poll;

  @override
  State<UpstreamBandwidthCard> createState() => _UpstreamBandwidthCardState();
}

class _UpstreamBandwidthCardState extends State<UpstreamBandwidthCard> {
  UpstreamBandwidthSnapshot? _snapshot;
  String? _error;
  bool _loading = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    if (widget.poll) {
      _timer = Timer.periodic(
        const Duration(seconds: 15),
        (_) => unawaited(_load(quiet: true)),
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet && mounted) setState(() => _loading = true);
    try {
      final loader =
          widget.loader ??
          () => UpstreamBandwidthService(Supabase.instance.client).load();
      final snapshot = await loader();
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is UpstreamBandwidthUnavailable
            ? error.message
            : 'Live bandwidth is unavailable.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    final view = snapshot == null
        ? null
        : UpstreamBandwidthView.fromSnapshot(snapshot);
    return InfoCard(
      padding: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconBubble(Icons.speed_outlined, color: AppColors.cyan),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Upstream Bandwidth',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
              if (_loading)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                IconButton(
                  tooltip: 'Refresh bandwidth',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.refresh, size: 18),
                  onPressed: _load,
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_error != null)
            Text(
              _error!,
              style: const TextStyle(fontSize: 12, color: AppColors.red),
            )
          else if (view == null)
            const Text(
              'Loading live bandwidth…',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            )
          else ...[
            Text(
              switch (view.status) {
                UpstreamStatus.live => 'Live',
                UpstreamStatus.routerDisconnected => 'Router disconnected',
                UpstreamStatus.noLiveData => 'No live data',
                UpstreamStatus.noUpstream => 'No upstream interface',
              },
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: view.status == UpstreamStatus.live
                    ? AppColors.green
                    : AppColors.muted,
              ),
            ),
            const SizedBox(height: 8),
            if (view.status == UpstreamStatus.live) ...[
              Row(
                children: [
                  Expanded(
                    child: _Metric(
                      icon: Icons.arrow_downward,
                      label: 'Download',
                      value: formatBandwidth(view.downloadBps),
                      color: AppColors.green,
                    ),
                  ),
                  Expanded(
                    child: _Metric(
                      icon: Icons.arrow_upward,
                      label: 'Upload',
                      value: formatBandwidth(view.uploadBps),
                      color: AppColors.blue,
                    ),
                  ),
                ],
              ),
              if (view.rates.length > 1) ...[
                const SizedBox(height: 8),
                for (final rate in view.rates)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            rate.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                        Text(
                          '↓ ${formatBandwidth(rate.downloadBps)}  ↑ ${formatBandwidth(rate.uploadBps)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ] else
              Text(
                view.status == UpstreamStatus.routerDisconnected
                    ? 'The router could not be read, so no rate is shown. This is not zero traffic.'
                    : view.status == UpstreamStatus.noUpstream
                    ? 'No running upstream interface was found. Ask your ISP owner to pin the WAN interface.'
                    : 'The router answered but no usable counter sample is available yet.',
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
          ],
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: AppColors.muted),
          ),
        ],
      ),
      const SizedBox(height: 2),
      Text(
        value,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
    ],
  );
}
