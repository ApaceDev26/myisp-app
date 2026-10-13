import 'package:flutter/material.dart';

import '../../core/models/isp_staff.dart';
import '../../core/models/user_context.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'staff_permission_editor.dart';

/// Add/invite ONE staff member. The form collects exactly what the
/// existing provisioning flow supports — name, email of an already
/// verified My ISP account, a role from the backend matrix and a reviewed
/// permission set. NO password is ever collected, and the tenant is never
/// a field: it comes from the authenticated admin's membership inside the
/// `add_tenant_staff` RPC.
///
/// Every outcome renders through the SAME inline result panel the customer
/// form uses (safe server copy, Try again / Done) — raw backend errors
/// never surface.
class StaffFormScreen extends StatefulWidget {
  const StaffFormScreen({super.key});

  @override
  State<StaffFormScreen> createState() => _StaffFormScreenState();
}

class _StaffFormScreenState extends State<StaffFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  String _role = StaffRoles.billing.id;
  Set<String> _permissions = <String>{};
  bool _canCreateAdmin = false;
  bool _contextRead = false;
  bool _submitting = false;
  String? _error;
  StaffMutationResult? _result;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_contextRead) return;
    _contextRead = true;
    // Only a full ISP admin may be offered the Administrator role — an
    // employee manager can never mint an administrator (the backend
    // refuses it too; this is UI honesty, not the security boundary).
    _canCreateAdmin =
        AppScope.of(context).userContext?.role == AppRole.ispAdmin;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  List<StaffRoleOption> get _roleOptions =>
      _canCreateAdmin ? StaffRoles.all : StaffRoles.assignable;

  Future<void> _submit() async {
    if (_submitting) return; // duplicate submit is impossible
    final form = _formKey.currentState;
    if (form != null && !form.validate()) return;
    final draft = StaffInviteDraft(
      name: _nameController.text,
      email: _emailController.text,
      role: _role,
      permissions: _permissions,
    ).sanitized();
    final validation = draft.validate();
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final state = AppScope.of(context);
    final result = await state.addTenantStaff(draft);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _result = result;
    });
  }

  void _retry() {
    setState(() => _result = null);
    _submit();
  }

  @override
  Widget build(BuildContext context) {
    return ModuleScaffold(
      title: 'Add staff',
      body: _result != null
          ? _buildResult(context, _result!)
          : _buildForm(context),
    );
  }

  // ------------------------------------------------------------- result
  Widget _buildResult(BuildContext context, StaffMutationResult result) {
    final success = result.isSuccess;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      success
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      color: success ? AppColors.green : AppColors.red,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        success
                            ? 'Staff member added'
                            : 'Staff member not added',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  result.message,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.navy,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (!success) ...[
            PrimaryButton(
              'Try again',
              onPressed: _submitting ? null : _retry,
            ),
            const SizedBox(height: 10),
          ],
          PrimaryButton(
            'Done',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------- form
  Widget _buildForm(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Staff are linked to an existing, verified My ISP account '
                'by email — no password is collected or set here. They '
                'sign in to this same app and see exactly what you grant.',
                style: TextStyle(fontSize: 12.5),
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _nameController,
              enabled: !_submitting,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'Full name of the staff member',
                isDense: true,
              ),
              validator: (value) =>
                  StaffMutationRules.nameError(value ?? ''),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _emailController,
              enabled: !_submitting,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(
                labelText: 'Email',
                hintText: 'Email of their My ISP account',
                isDense: true,
              ),
              validator: (value) =>
                  StaffMutationRules.emailError(value ?? ''),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _role,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Role',
                isDense: true,
              ),
              items: [
                for (final option in _roleOptions)
                  DropdownMenuItem(
                    value: option.id,
                    child: Text(
                      option.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5),
                    ),
                  ),
              ],
              onChanged: _submitting
                  ? null
                  : (value) {
                      if (value == null || value == _role) return;
                      setState(() => _role = value);
                    },
            ),
            const SizedBox(height: 6),
            Text(
              StaffRoles.byId(_role)?.description ?? '',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Permissions',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Review exactly what this staff member will be able to do.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 8),
            StaffPermissionEditor(
              selected: _permissions,
              onChanged: (next) => setState(() => _permissions = next),
            ),
            const SizedBox(height: 8),
            Text(
              '${_permissions.length} permission'
              '${_permissions.length == 1 ? '' : 's'} selected',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.muted,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.red.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.red,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton.icon(
              icon: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.person_add_alt_outlined, size: 18),
              label: Text(_submitting ? 'Adding…' : 'Add staff member'),
              onPressed: _submitting ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}

/// Edit ONE existing member's permission set (grants only — the role is
/// never editable here, so no UI path exists for self-elevation or role
/// escalation). Presets, grouping and review flow are identical to the
/// add form; the value saved is always the flat identifier set.
class StaffPermissionsScreen extends StatefulWidget {
  const StaffPermissionsScreen({super.key, required this.member});

  final IspStaffSummary member;

  @override
  State<StaffPermissionsScreen> createState() => _StaffPermissionsScreenState();
}

class _StaffPermissionsScreenState extends State<StaffPermissionsScreen> {
  late Set<String> _permissions;
  bool _submitting = false;
  StaffMutationResult? _result;

  @override
  void initState() {
    super.initState();
    _permissions = Set<String>.from(widget.member.permissions);
  }

  Future<void> _submit() async {
    if (_submitting) return; // duplicate submit is impossible
    setState(() {
      _submitting = true;
    });
    final state = AppScope.of(context);
    final result = await state.updateStaffPermissions(
      widget.member.id,
      _permissions,
    );
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _result = result;
    });
  }

  void _retry() {
    setState(() => _result = null);
    _submit();
  }

  @override
  Widget build(BuildContext context) {
    final member = widget.member;
    if (_result != null) return _buildResult(context, _result!);
    final theme = Theme.of(context);
    return ModuleScaffold(
      title: 'Edit permissions',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              member.name.isNotEmpty ? member.name : 'Staff member',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              '${member.roleLabel} • ${member.statusLabel}',
              style: TextStyle(fontSize: 12.5, color: AppColors.muted),
            ),
            if (member.hasAuthority) ...[
              const SizedBox(height: 10),
              Text(
                'Administrators act with full ISP access; these grants are '
                'additional.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.muted,
                ),
              ),
            ],
            const SizedBox(height: 12),
            StaffPermissionEditor(
              selected: _permissions,
              onChanged: (next) => setState(() => _permissions = next),
            ),
            const SizedBox(height: 8),
            Text(
              '${_permissions.length} permission'
              '${_permissions.length == 1 ? '' : 's'} selected',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              icon: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined, size: 18),
              label: Text(_submitting ? 'Saving…' : 'Save permissions'),
              onPressed: _submitting ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------- result
  Widget _buildResult(BuildContext context, StaffMutationResult result) {
    final success = result.isSuccess;
    return ModuleScaffold(
      title: 'Edit permissions',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        success
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        color: success ? AppColors.green : AppColors.red,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          success
                              ? 'Permissions updated'
                              : 'Permissions not updated',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Typed safe copy only (self/owner/last-admin/authority
                  // refusals arrive as readable envelope messages).
                  Text(
                    result.message,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.navy,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (!success) ...[
              PrimaryButton(
                'Try again',
                onPressed: _submitting ? null : _retry,
              ),
              const SizedBox(height: 10),
            ],
            PrimaryButton(
              'Done',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
