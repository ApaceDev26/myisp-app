import 'package:flutter_test/flutter_test.dart';
import 'package:apace_isp/features/network/upstream_bandwidth.dart';

const now = 1700000000000;

Map<String, dynamic> reading(
  String name, {
  int rx = 1000,
  int tx = 500,
  int? prevRx = 0,
  int? prevTx = 0,
  int? at = now,
  int previousAt = now - 1000,
  bool hasCounters = true,
  bool running = true,
  bool disabled = false,
  String? comment,
}) => {
  'name': name,
  'comment': comment,
  'running': running,
  'disabled': disabled,
  'hasCounters': hasCounters,
  'current': {'rxBytes': rx, 'txBytes': tx, 'at': at},
  'previous': prevRx == null
      ? null
      : {'rxBytes': prevRx, 'txBytes': prevTx, 'at': previousAt},
};

UpstreamBandwidthSnapshot snapshot({
  bool connected = true,
  String? override,
  List<Map<String, dynamic>>? interfaces,
  List<String> routes = const ['ether1'],
  String? error,
}) => UpstreamBandwidthSnapshot.parse({
  'connected': connected,
  'network': {'id': 'n1', 'name': 'core', 'status': 'ok'},
  'override': override,
  'error': error,
  'sampledAt': '2026-11-19T00:00:00Z',
  'defaultRouteInterfaces': routes,
  'interfaces':
      interfaces ?? [reading('ether1', rx: 126000, tx: 62500, prevRx: 1000, prevTx: 500)],
});

void main() {
  test('bandwidth uses Mbps above one megabit and Kbps below it', () {
    expect(formatBandwidth(1000000), '1.00 Mbps');
    expect(formatBandwidth(12345678), '12.35 Mbps');
    expect(formatBandwidth(496000), '496 Kbps');
    expect(formatBandwidth(0), '0 Kbps');
    expect(formatBandwidth(null), '—');
  });

  test('a live reading separates download from upload', () {
    final view = UpstreamBandwidthView.fromSnapshot(
      snapshot(),
      now: DateTime.fromMillisecondsSinceEpoch(now),
    );
    expect(view.status, UpstreamStatus.live);
    expect(view.downloadBps, 1000000);
    expect(view.uploadBps, 496000);
    expect(view.manual, isFalse);
  });

  test('a pinned interface overrides the default route', () {
    final view = UpstreamBandwidthView.fromSnapshot(
      snapshot(
        override: 'sfp1',
        interfaces: [
          reading('ether1', rx: 9000),
          reading('sfp1', rx: 3000, prevRx: 1000),
        ],
        routes: const ['ether1'],
      ),
      now: DateTime.fromMillisecondsSinceEpoch(now),
    );
    expect(view.manual, isTrue);
    expect(view.downloadBps, 16000);
    expect(view.rates.single.name, 'sfp1');
  });

  test('a disconnected router is never shown as zero traffic', () {
    final view = UpstreamBandwidthView.fromSnapshot(
      snapshot(connected: false, interfaces: [], error: 'router_unreachable'),
      now: DateTime.fromMillisecondsSinceEpoch(now),
    );
    expect(view.status, UpstreamStatus.routerDisconnected);
    expect(view.downloadBps, isNull);
  });

  test('missing counters are no data, not 0 Kbps', () {
    final view = UpstreamBandwidthView.fromSnapshot(
      snapshot(interfaces: [reading('ether1', hasCounters: false)]),
      now: DateTime.fromMillisecondsSinceEpoch(now),
    );
    expect(view.status, UpstreamStatus.noLiveData);
    expect(view.rates.single.label, 'No data');
  });

  test('a stale sample is labelled stale', () {
    final view = UpstreamBandwidthView.fromSnapshot(
      snapshot(interfaces: [reading('ether1', at: now - 120000, previousAt: now - 121000)]),
      now: DateTime.fromMillisecondsSinceEpoch(now),
    );
    expect(view.status, UpstreamStatus.noLiveData);
    expect(view.rates.single.label, 'Stale');
  });

  test('a counter reset yields no rate for that interval', () {
    final view = UpstreamBandwidthView.fromSnapshot(
      snapshot(interfaces: [reading('ether1', rx: 100, tx: 100, prevRx: 9000000, prevTx: 9000000)]),
      now: DateTime.fromMillisecondsSinceEpoch(now),
    );
    expect(view.rates.single.label, 'Counter reset');
    expect(view.status, UpstreamStatus.noLiveData);
  });

  test('no upstream interface is a distinct state', () {
    final view = UpstreamBandwidthView.fromSnapshot(
      snapshot(interfaces: [reading('lan-only')], routes: const []),
      now: DateTime.fromMillisecondsSinceEpoch(now),
    );
    expect(view.status, UpstreamStatus.noUpstream);
  });

  test('WAN markers identify an interface when no default route is readable', () {
    final view = UpstreamBandwidthView.fromSnapshot(
      snapshot(
        interfaces: [reading('ether5', comment: 'ISP uplink')],
        routes: const [],
      ),
      now: DateTime.fromMillisecondsSinceEpoch(now),
    );
    expect(view.status, UpstreamStatus.live);
    expect(view.rates.single.name, 'ether5');
  });

  test('multiple WAN interfaces are summed', () {
    final view = UpstreamBandwidthView.fromSnapshot(
      snapshot(
        routes: const ['wan1', 'wan2'],
        interfaces: [
          reading('wan1', rx: 1000 + 12500, prevRx: 1000),
          reading('wan2', rx: 1000 + 6250, prevRx: 1000),
        ],
      ),
      now: DateTime.fromMillisecondsSinceEpoch(now),
    );
    expect(view.downloadBps, 150000);
    expect(view.rates.length, 2);
  });
}
