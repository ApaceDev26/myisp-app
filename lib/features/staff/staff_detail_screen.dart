import 'package:flutter/material.dart';

import '../../core/models/isp_staff.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'staff_form_screen.dart';

/// One staff member's detail: profile, role/status, grouped permission
/// chips and the management actions the caller is allowed to SEE.
///
/// The member is resolved through the same authorized, tenant-pinned list
/// as the staff screen, so a forged or cross-tenant id fails closed with a
/// not-found state. Every action below is a UI gate only — the service
/// re-checks `staff.manage` and the backend enforces self/owner/last-admin
/// protection server-side.
class StaffDetailScreen extends StatefulWidget {
  const StaffDetailScreen({super.key, required this.staffId});

  final String staffId;

  @override
  State<StaffDetailScreen> createState() => _StaffDetailScreenState();
}

class _StaffDetailScreenState extends State<StaffDetailScreen> {
  bool _started = false;
  bool _canManage = false;
  bool _busy = false;
  int _revision = 0;
  String? _selfId;
  late Future<IspStaffSummary> _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    final revision = state.staffRevision;
    if (!_started) {
      _started = true;
      _revision = revision;
      final context_ = state.userContext;
      _canManage = StaffAccess.canManage(context_);
      _selfId = context_?.staffId;
      _future = _load();
    } else if (revision != _revision) {
      // A member was added/edited/disabled (by this screen or the list):
      // re-read so profile, status and grants can never stay stale.
      _revision = revision;
      _future = _load();
    }
  }

  Future<IspStaffSummary> _load() {
    final future = AppScope.of(
      context,
    ).service.loadIspStaffDetail(widget.staffId);
    // A retry triggered from a tap can fail before the FutureBuilder
    // subscribes on the next frame; mark the error handled for the zone
    // without hiding it from that later subscriber.
    future.ignore();
    return future;
  }

  void _reload() {
    // Block body on purpose: an arrow would return the load Future from
    // the setState callback, which the framework rejects.
    setState(() {
      _future = _load();
    });
  }

  String _errorMessage(Object error) => error is PortalFailure
      ? error.message
      : error is ServiceUnavailable
      ? 'Your ISP has not connected this service yet. Please try again later.'
      : 'Unable to load data. Please try again.';

  void _showResult(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
    );
  }

  /// Enable/disable with an honest confirmation step for the destructive
  /// direction. The typed server message (including last-admin or owner
  /// protection) is surfaced verbatim — it is safe copy by contract.
  Future<void> _setEnabled(IspStaffSummary member, bool enabled) async {
    if (_busy) return;
    if (!enabled) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Disable staff access?'),
          content: Text(
            '${member.name.isEmpty ? 'This member' : member.name} will lose '
            'access to this ISP right away. Their activity history stays '
            'intact.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text(
                'Disable',
                style: TextStyle(color: AppColors.red),
              ),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    final state = AppScope.of(context);
    final result = await state.setStaffStatus(member.id, enabled: enabled);
    if (!mounted) return;
    setState(() => _busy = false);
    _showResult(result.message);
    if (result.isSuccess) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return ModuleScaffold(
      title: 'Staff member',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: _reload,
        ),
      ],
      body: FutureBuilder<IspStaffSummary>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return _scrollable(const Padding(
              padding: EdgeInsets.only(top: 6),
              child: LoadingCards(),
            ));
          }
          if (snapshot.hasError) {
            return _scrollable(
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: ServiceState(
                  message: _errorMessage(snapshot.error!),
                  onRetry: _reload,
                ),
              ),
            );
          }
          return _buildDetail(context, snapshot.data!);
        },
      ),
    );
  }

  Widget _scrollable(Widget child) =>
      SingleChildScrollView(padding: const EdgeInsets.symmetric(horizontal: 18), child: child);

  Widget _buildDetail(BuildContext context, IspStaffSummary member) {
    final isSelf = _selfId != null && _selfId == member.id;
    final canEdit =
        _canManage && member.role != 'owner' && !isSelf && !_busy;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: member.isActive
                    ? AppColors.blue.withValues(alpha: .12)
                    : AppColors.line,
                child: Text(
                  member.initials,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: member.isActive ? AppColors.blue : AppColors.muted,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      member.name.isNotEmpty ? member.name : 'Staff member',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if ((member.email ?? '').isNotEmpty)
                      Text(
                        member.email!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.muted,
                        ),
                      ),
                    if ((member.phone ?? '').isNotEmpty)
                      Text(
                        member.phone!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.muted,
                        ),
                      ),
                  ],
                ),
              ),
              StatusBadge(
                member.statusLabel,
                color: member.isActive ? AppColors.green : AppColors.muted,
              ),
            ],
          ),
          const SizedBox(height: 14),
          _card(
            child: Column(
              children: [
                _infoRow('Role', member.roleLabel),
                _infoRow('Status', member.statusLabel),
                if (member.joinedAt != null)
                  _infoRow('Joined', dateLabel(member.joinedAt!)),
                _infoRow('Access', member.permissionSummary),
              ],
            ),
          ),
          if (member.role == 'owner') ...[
            const SizedBox(height: 10),
            const _NoteBox(
              text:
                  'The ISP owner account cannot be modified or disabled. '
                  'Its access is protected by the backend.',
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Permissions',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (member.hasAuthority) ...[
            const SizedBox(height: 4),
            Text(
              'Administrators act with full ISP access; the grants below are '
              'additional.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.muted),
            ),
          ],
          const SizedBox(height: 8),
          ..._permissionGroups(member),
          if (isSelf) ...[
            const SizedBox(height: 12),
            const _NoteBox(
              text:
                  'This is your own account. Your permissions and access '
                  'can only be changed by another administrator.',
            ),
          ],
          if (canEdit) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.tune, size: 18),
                  label: const Text('Edit permissions'),
                  onPressed: () => openPage(
                    context,
                    StaffPermissionsScreen(member: member),
                  ),
                ),
                const SizedBox(width: 10),
                if (member.isActive)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.block, size: 18),
                    label: const Text('Disable access'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.red,
                    ),
                    onPressed: () => _setEnabled(member, false),
                  )
                else
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text('Enable access'),
                    onPressed: () => _setEnabled(member, true),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _permissionGroups(IspStaffSummary member) {
    final groups = [
      for (final group in StaffPermissionLabels.groups)
        if (group.entries.any((entry) => member.permissions.contains(entry.id)))
          group,
    ];
    if (groups.isEmpty) {
      return [
        Text(
          member.hasAuthority
              ? 'Full ISP access (by role).'
              : 'No permissions assigned.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppColors.muted),
        ),
      ];
    }
    return [
      for (final group in groups) ...[
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(
            group.title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.muted,
            ),
          ),
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final entry in group.entries)
              if (member.permissions.contains(entry.id))
                Chip(
                  label: Text(
                    entry.label,
                    style: const TextStyle(fontSize: 12),
                  ),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
          ],
        ),
      ],
    ];
  }

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 88,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _card({required Widget child}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 4),
    decoration: BoxDecoration(
      border: Border.all(color: AppColors.line),
      borderRadius: BorderRadius.circular(12),
    ),
    child: child,
  );
}

class _NoteBox extends StatelessWidget {
  const _NoteBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(text, style: const TextStyle(fontSize: 12.5)),
  );
}
