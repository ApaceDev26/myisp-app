import 'package:flutter_test/flutter_test.dart';
import 'package:apace_isp/core/models/user_context.dart';

void main() {
  group('AppRole normalization', () {
    test('1. customer role resolves correctly', () {
      expect(AppRole.parse('customer'), AppRole.customer);
      final context = UserContext.resolve(
        rawRole: 'customer',
        userId: 'user-1',
        tenantId: 'tenant-1',
        tenantReference: 'ISPA',
        customerId: 'customer-1',
        features: const {'billing': true},
      );
      expect(context.role, AppRole.customer);
      expect(context.isResolved, isTrue);
      expect(context.exposesCustomerPortal, isTrue);
      expect(context.userId, 'user-1');
      expect(context.tenantId, 'tenant-1');
      expect(context.tenantReference, 'ISPA');
      expect(context.customerId, 'customer-1');
      expect(context.hasFeature('billing'), isTrue);
    });

    test('2. super admin aliases normalize and admin is never super admin', () {
      expect(AppRole.parse('super_admin'), AppRole.superAdmin);
      expect(AppRole.parse('superadmin'), AppRole.superAdmin);
      expect(AppRole.parse('Super Admin'), AppRole.superAdmin);
      expect(AppRole.parse('SUPER-ADMIN'), AppRole.superAdmin);
      expect(AppRole.parse('platform_admin'), AppRole.superAdmin);
      // A generic admin is not a super admin with or without a tenant.
      expect(AppRole.parse('admin'), AppRole.unknown);
      expect(AppRole.parse('admin', hasTenantContext: true), AppRole.ispAdmin);
    });

    test('3. super admin employee aliases normalize', () {
      expect(AppRole.parse('super_admin_employee'), AppRole.superAdminEmployee);
      expect(
        AppRole.parse('superadmin_employee'),
        AppRole.superAdminEmployee,
      );
      expect(AppRole.parse('super_admin_staff'), AppRole.superAdminEmployee);
      expect(AppRole.parse('platform_staff'), AppRole.superAdminEmployee);
      // Ambiguous staff without tenant context stays unknown.
      expect(AppRole.parse('staff'), AppRole.unknown);
    });

    test('4. isp admin aliases normalize with tenant context', () {
      expect(AppRole.parse('isp_admin'), AppRole.ispAdmin);
      expect(AppRole.parse('ISP-Admin'), AppRole.ispAdmin);
      expect(AppRole.parse('isp_owner'), AppRole.ispAdmin);
      expect(AppRole.parse('owner', hasTenantContext: true), AppRole.ispAdmin);
      expect(AppRole.parse('owner'), AppRole.unknown);
    });

    test('5. isp employee aliases normalize with tenant context', () {
      expect(AppRole.parse('isp_employee'), AppRole.ispEmployee);
      expect(AppRole.parse('isp_staff'), AppRole.ispEmployee);
      expect(AppRole.parse('employee'), AppRole.unknown);
      expect(
        AppRole.parse('employee', hasTenantContext: true),
        AppRole.ispEmployee,
      );
      expect(
        AppRole.parse('staff', hasTenantContext: true),
        AppRole.ispEmployee,
      );
    });

    test('6. unknown role fails closed', () {
      for (final raw in <Object?>[
        null,
        '',
        '   ',
        'root',
        'superuser',
        'moderator',
        42,
        {'role': 'customer'},
      ]) {
        final role = AppRole.parse(raw, hasTenantContext: true);
        expect(role, AppRole.unknown, reason: 'raw: $raw');
        final context = UserContext.resolve(
          rawRole: raw,
          userId: 'user-1',
          tenantId: 'tenant-1',
          customerId: 'customer-1',
        );
        expect(context.isResolved, isFalse, reason: 'raw: $raw');
        expect(context.unresolvedReason, isNotNull, reason: 'raw: $raw');
        expect(context.exposesCustomerPortal, isFalse, reason: 'raw: $raw');
        expect(context.can('billing.manage'), isFalse, reason: 'raw: $raw');
        expect(context.hasFeature('billing'), isFalse, reason: 'raw: $raw');
      }
    });
  });

  group('Permissions fail closed', () {
    test('7. missing permissions do not grant access', () {
      final staff = UserContext.resolve(
        rawRole: 'isp_employee',
        userId: 'user-1',
        tenantId: 'tenant-1',
      );
      expect(staff.isResolved, isTrue);
      expect(staff.permissions, isEmpty);
      expect(staff.can('customers.manage'), isFalse); // absence = denied
      expect(staff.can('unknown.permission'), isFalse); // unknown = denied
      expect(staff.hasFeature('billing'), isFalse); // no default full access

      final granted = UserContext.resolve(
        rawRole: 'isp_admin',
        userId: 'user-1',
        tenantId: 'tenant-1',
        rawPermissions: const ['Billing.Manage', 'reports.view', ' ', 7],
      );
      expect(granted.permissions.length, 2);
      expect(
        granted.permissions,
        containsAll(<String>['billing.manage', 'reports.view']),
      );
      expect(granted.can('Billing.Manage'), isTrue);
      expect(granted.can('billing.manage'), isTrue);
      expect(granted.can('reports.delete'), isFalse);

      // Malformed payloads are dropped rather than granting anything.
      final malformed = UserContext.resolve(
        rawRole: 'isp_admin',
        userId: 'user-1',
        tenantId: 'tenant-1',
        rawPermissions: const {'full': true},
      );
      expect(malformed.permissions, isEmpty);
      expect(malformed.can('full'), isFalse);
    });

    test('8. customer compatibility stays intact', () {
      final context = UserContext.resolve(
        rawRole: 'user',
        userId: 'user-1',
        email: 'customer@example.test',
        tenantId: 'tenant-1',
        customerId: 'customer-1',
        planId: 'plan-1',
        accountStatus: 'active',
        features: const {'billing': true, 'packages': false},
      );
      expect(context.role, AppRole.customer);
      expect(context.isResolved, isTrue);
      expect(context.exposesCustomerPortal, isTrue);
      expect(context.email, 'customer@example.test');
      expect(context.planId, 'plan-1');
      expect(context.accountStatus, 'active');
      expect(context.hasFeature('billing'), isTrue);
      expect(context.hasFeature('packages'), isFalse); // explicit false
      expect(context.hasFeature('offers'), isFalse); // absent = denied
      expect(
        UserContext.trackedFeatures,
        containsAll([
          'customer_app',
          'customers',
          'billing',
          'payments',
          'packages',
          'support_tickets',
          'service_requests',
          'notifications',
          'offers',
        ]),
      );

      final enriched = context.copyWith(planName: 'Fiber Plus');
      expect(enriched.planId, 'plan-1');
      expect(enriched.planName, 'Fiber Plus');
      expect(enriched.customerId, 'customer-1');
      expect(enriched.role, AppRole.customer);
      expect(enriched.exposesCustomerPortal, isTrue);
    });

    test('9. tenant-required roles without a tenant fail safely', () {
      for (final raw in ['isp_admin', 'isp_employee', 'customer']) {
        final context = UserContext.resolve(
          rawRole: raw,
          userId: 'user-1',
          customerId: 'customer-1',
        );
        expect(context.isResolved, isFalse, reason: raw);
        expect(context.unresolvedReason, 'missing_tenant', reason: raw);
        expect(context.exposesCustomerPortal, isFalse, reason: raw);
        expect(context.can('anything'), isFalse, reason: raw);
        expect(context.hasFeature('billing'), isFalse, reason: raw);
      }

      // A platform role needs no tenant, but still grants no portal access.
      final platform = UserContext.resolve(
        rawRole: 'super_admin',
        userId: 'user-1',
      );
      expect(platform.isResolved, isTrue);
      expect(platform.role, AppRole.superAdmin);
      expect(platform.exposesCustomerPortal, isFalse);
      expect(platform.can('tenants.manage'), isFalse);

      final noUser = UserContext.resolve(
        rawRole: 'customer',
        userId: null,
        tenantId: 'tenant-1',
        customerId: 'customer-1',
      );
      expect(noUser.isResolved, isFalse);
      expect(noUser.unresolvedReason, 'missing_user_id');
    });
  });
}
