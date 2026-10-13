import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apace_isp/main.dart';
import 'package:apace_isp/core/mock/mock_repository.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/models/models.dart';
import 'package:apace_isp/core/models/portal_models.dart';
import 'package:apace_isp/core/theme/app_theme.dart';
import 'package:apace_isp/core/widgets/async_panel.dart';
import 'package:apace_isp/features/self_service/portal_screens.dart';
import 'package:apace_isp/features/self_service/ticket_screens.dart';
import 'package:apace_isp/features/self_service/live_packages.dart';
import 'package:apace_isp/features/self_service/profile_menu.dart';

Widget host(Widget child, {PortalService? service}) => AppScope(
  state: AppState(SnapshotRepository(), service: service),
  child: MaterialApp(
    theme: appTheme(),
    home: child is NotificationsScreen
        ? child
        : Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

class NotificationService extends UnconnectedPortalService {
  bool read = false;
  int marks = 0;
  @override
  Future<List<NotificationItem>> notifications() async => [
    NotificationItem(
      id: 'test',
      title: 'Test notice',
      body: 'Service update',
      date: DateTime(2026),
      type: NotificationType.announcement,
      read: read,
    ),
  ];
  @override
  Future<void> markRead(String id) async {
    marks++;
    read = true;
  }
}

class PendingDashboardService extends UnconnectedPortalService {
  final pending = Completer<DashboardData>();
  @override
  Future<DashboardData> dashboard() => pending.future;
}

void main() {
  test('Logout rejects late dashboard results', () async {
    final api = PendingDashboardService();
    final repo = SnapshotRepository();
    final state = AppState(repo, service: api);
    final pending = state.loadDashboard();
    await state.logout();
    final fixture = MockRepository();
    api.pending.complete(
      DashboardData(
        customer: fixture.customer,
        plan: fixture.plan,
        bill: fixture.bill,
        usage: fixture.usage,
      ),
    );
    await pending;
    expect(repo.data, isNull);
    expect(state.dashboard, isNull);
    expect(state.signedIn, isFalse);
    state.dispose();
  });

  test('Missing API cannot authenticate, mutate or pay', () async {
    final api = UnconnectedPortalService();
    await expectLater(
      api.authenticate('user', 'password'),
      throwsA(isA<ServiceUnavailable>()),
    );
    await expectLater(
      api.requestPayment(const PaymentRequest('bill', 'card')),
      throwsA(isA<ServiceUnavailable>()),
    );
    await expectLater(
      api.requestPackageChange('package'),
      throwsA(isA<ServiceUnavailable>()),
    );
    await expectLater(
      api.createTicket(const TicketDraft('Other', 'Subject', 'Description')),
      throwsA(isA<ServiceUnavailable>()),
    );
  });
  test('Billing status and empty usage are safe', () {
    expect(const Usage([], 0).average, 0);
    expect(
      Bill(
        100,
        0,
        DateTime.now().add(const Duration(days: 2)),
        paidAmount: 100,
      ).status,
      'Paid',
    );
    expect(
      Bill(
        100,
        0,
        DateTime.now().add(const Duration(days: 2)),
        paidAmount: 20,
      ).status,
      'Partially Paid',
    );
    expect(Bill(100, 0, DateTime(2020)).status, 'Overdue');
  });
  testWidgets('Default sign-in cannot enter a fake customer session', (
    t,
  ) async {
    await t.pumpWidget(const ApaceApp());
    await t.enterText(
      find.byType(TextFormField).first,
      'customer@example.test',
    );
    await t.enterText(find.byType(TextFormField).last, 'sample123');
    await t.ensureVisible(find.text('Sign In'));
    await t.tap(find.text('Sign In'));
    await t.pumpAndSettle();
    expect(
      find.text(
        'Your ISP has not connected this service yet. Please try again later.',
      ),
      findsOneWidget,
    );
    expect(find.text('Samira Rahman'), findsNothing);
  });
  testWidgets('Async panel handles loading error retry success and empty', (
    t,
  ) async {
    final pending = Completer<List<String>>();
    int calls = 0;
    await t.pumpWidget(
      host(
        AsyncPanel<List<String>>(
          load: () {
            calls++;
            return calls == 1 ? pending.future : Future.value([]);
          },
          empty: (v) => v.isEmpty,
          emptyLabel: 'No Offers Available',
          builder: (v) => Text(v.join()),
        ),
      ),
    );
    await t.pump();
    expect(find.byType(LoadingCards), findsOneWidget);
    pending.completeError(const ServiceUnavailable());
    await t.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('No Offers Available'), findsOneWidget);
    expect(calls, 2);
    await t.pumpWidget(
      host(
        AsyncPanel<List<String>>(
          key: const ValueKey('success'),
          load: () async => ['Loaded'],
          builder: (v) => Text(v.single),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Loaded'), findsOneWidget);
  });
  testWidgets('Read state changes only after server acknowledgement', (
    t,
  ) async {
    final api = NotificationService();
    await t.pumpWidget(host(const NotificationsScreen(), service: api));
    await t.pumpAndSettle();
    expect(find.text('Mark as read'), findsOneWidget);
    await t.tap(find.text('Mark as read'));
    await t.pumpAndSettle();
    expect(api.marks, 1);
    expect(find.text('Mark as read'), findsNothing);
  });
  testWidgets('New pages render safe unavailable states at narrow width', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    for (final page in <Widget>[
      const MaintenanceScreen(),
      const OffersScreen(),
      const NotificationsScreen(),
      const ReferralScreen(),
      const EquipmentScreen(),
      const ContactSupportScreen(),
      const ServiceRequestsScreen(),
      const ProfileSettingsScreen(),
      const LanguageScreen(),
      const LegalScreen(privacy: true),
      const AboutScreen(),
      const NotificationSettingsScreen(),
      const ServiceRequestForm(),
      const NewConnectionScreen(),
      const ConnectionRequestHistory(),
      const ProfileEditForm(),
      const PasswordForm(),
      const DeleteAccountForm(),
      const LiveTicketsScreen(),
      const LiveTicketDetails('test'),
      const LiveCreateTicket(),
      const LivePackages(),
      const LiveProfile(),
    ]) {
      await t.pumpWidget(
        AppScope(
          state: AppState(SnapshotRepository()),
          child: MaterialApp(
            theme: appTheme(),
            home: SizedBox.expand(
              child: page is LivePackages || page is LiveProfile
                  ? Scaffold(body: page)
                  : page,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: page.runtimeType.toString());
      await t.pumpWidget(const SizedBox());
    }
  });
}
