import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_customer_mutations.dart';
import '../../core/models/isp_customers.dart';
import '../../core/models/models.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';

/// Create/edit form for ONE tenant customer.
///
/// Trust model: validation here only mirrors the backend ladder to save a
/// round-trip — `create_tenant_customer` / `update_tenant_customer` re-check
/// EVERYTHING (identity via uuid, tenant from the membership, package
/// membership, plan gates) inside their own transaction, so this screen is
/// never the security or consistency boundary. The service also pre-checks
/// the mutation permission and the `customers` feature, so a session
/// without access renders a denial and issues ZERO backend requests.
///
/// `customerId == null` creates; otherwise the canonical detail row
/// pre-populates the form (full-field replacement — a field the form never
/// loaded is sent as null, never silently kept).
class CustomerFormScreen extends StatefulWidget {
  const CustomerFormScreen({super.key, this.customerId});

  /// Canonical customer id for an EDIT; null for CREATE.
  final String? customerId;

  bool get isEdit => customerId != null;

  @override
  State<CustomerFormScreen> createState() => _CustomerFormScreenState();
}

class _CustomerFormScreenState extends State<CustomerFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _addressController = TextEditingController();
  final _areaController = TextEditingController();
  final _billingDayController = TextEditingController();
  final _feeController = TextEditingController();
  final _notesController = TextEditingController();

  bool _started = false;
  bool _allowed = false;
  bool _submitting = false;
  bool _populated = false;
  String? _packageId;
  String _status = 'pending';
  DateTime? _expiry;
  DateTime? _connection;
  CustomerMutationResult? _result;
  late Future<_FormSource> _sourceFuture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      final state = AppScope.of(context);
      _allowed = widget.isEdit
          ? CustomerMutationAccess.canEdit(state.userContext)
          : CustomerMutationAccess.canCreate(state.userContext);
      // Zero backend requests without the UI-gate permission (the service
      // would deny again anyway — defense in depth, not trust).
      if (_allowed) _sourceFuture = _loadSource();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    _areaController.dispose();
    _billingDayController.dispose();
    _feeController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  /// Package picker source + (for edits) the canonical detail row, loaded
  /// together so the form only ever builds from complete data.
  Future<_FormSource> _loadSource() {
    final service = AppScope.of(context).service;
    final future = () async {
      final packages = await service.loadIspPackages();
      final detail = widget.isEdit
          ? await service.loadIspCustomerDetail(widget.customerId!)
          : null;
      return _FormSource(packages, detail);
    }();
    // A retry can start from a tap before the FutureBuilder subscribes.
    future.ignore();
    return future;
  }

  /// One-time pre-population from the CANONICAL row — never optimistic
  /// local state, and never repeated on rebuilds.
  void _applyDetail(IspCustomerDetail detail) {
    final draft = CustomerMutationDraft.fromDetail(detail);
    _nameController.text = draft.name;
    _phoneController.text = draft.phone;
    _emailController.text = draft.email ?? '';
    _addressController.text = draft.address ?? '';
    _areaController.text = draft.area ?? '';
    _billingDayController.text = draft.billingDay?.toString() ?? '';
    _feeController.text = draft.monthlyFee == null
        ? ''
        : _feeText(draft.monthlyFee!);
    _notesController.text = draft.notes ?? '';
    _packageId = draft.packageId;
    _expiry = draft.expiryDate;
    _connection = draft.connectionDate;
    _populated = true;
  }

  static String _feeText(num value) =>
      value == value.roundToDouble() ? value.round().toString() : value.toString();

  /// Submits exactly once: the in-progress lock plus the form key means a
  /// rapid double tap can never produce two writes. The service
  /// re-validates and the backend re-checks again inside its transaction.
  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _submitting = true);
    final state = AppScope.of(context);
    // Normalize once at the edge: what the service (and any other session
    // stub) receives is already trimmed/lowercased, matching the backend's
    // own normalization.
    final draft = CustomerMutationDraft(
      name: _nameController.text,
      phone: _phoneController.text,
      email: _emailController.text,
      address: _addressController.text,
      area: _areaController.text,
      packageId: _packageId,
      // Create only: the edit mutation has no status parameter.
      status: widget.isEdit ? null : _status,
      expiryDate: _expiry,
      connectionDate: _connection,
      billingDay: int.tryParse(_billingDayController.text.trim()),
      monthlyFee: num.tryParse(_feeController.text.trim()),
      notes: _notesController.text,
    ).sanitized();
    final result = widget.isEdit
        ? await state.updateCustomer(widget.customerId!, draft)
        : await state.createCustomer(draft);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _result = result;
    });
  }

  /// A failed attempt returns to the SAME form (fields untouched), so the
  /// correction never needs retyping.
  void _retry() => setState(() => _result = null);

  String _errorMessage(Object error) => error is PortalFailure
      ? error.message
      : error is ServiceUnavailable
      ? 'Your ISP has not connected this service yet. Please try again later.'
      : 'Unable to load data. Please try again.';

  @override
  Widget build(BuildContext context) {
    final title = widget.isEdit ? 'Edit Customer' : 'Add Customer';
    return Scaffold(
      appBar: AppBar(title: Text(AppStrings.text(context, title))),
      body: !_allowed
          ? const PageBody(
              children: [
                ServiceState(
                  message:
                      'You do not have permission to manage customers. '
                      'Contact your ISP administrator.',
                  empty: true,
                ),
              ],
            )
          : _result != null
          ? _buildResult(context, _result!)
          : FutureBuilder<_FormSource>(
              future: _sourceFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const PageBody(children: [LoadingCards()]);
                }
                if (snapshot.hasError) {
                  return PageBody(
                    children: [
                      ServiceState(
                        message: _errorMessage(snapshot.error!),
                        onRetry: () => setState(() {
                          _sourceFuture = _loadSource();
                        }),
                      ),
                    ],
                  );
                }
                final source = snapshot.data;
                if (source == null) {
                  return const PageBody(
                    children: [
                      ServiceState(
                        message:
                            'Customer not found or no longer available.',
                        empty: true,
                      ),
                    ],
                  );
                }
                final detail = source.detail;
                if (detail != null && !_populated) _applyDetail(detail);
                return _buildForm(context, source);
              },
            ),
    );
  }

  // ------------------------------------------------------------- result
  Widget _buildResult(BuildContext context, CustomerMutationResult result) {
    final success = result.isSuccess;
    return PageBody(
      children: [
        InfoCard(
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
                          ? (widget.isEdit
                                ? 'Customer updated'
                                : 'Customer created')
                          : (widget.isEdit
                                ? 'Changes not saved'
                                : 'Customer not created'),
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
                AppStrings.text(context, result.message),
                style: const TextStyle(fontSize: 13, color: AppColors.navy),
              ),
              if (success && (result.customerId?.isNotEmpty ?? false)) ...[
                const SizedBox(height: 12),
                _kv('Customer ID', result.customerId!),
                if (result.customerName != null)
                  _kv('Name', result.customerName!),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            if (!success) ...[
              Expanded(
                child: PrimaryButton(
                  'Try again',
                  onPressed: _submitting ? null : _retry,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: PrimaryButton(
                'Done',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // -------------------------------------------------------------- form
  Widget _buildForm(BuildContext context, _FormSource source) {
    return Form(
      key: _formKey,
      child: PageBody(
        children: [
          TextFormField(
            controller: _nameController,
            enabled: !_submitting,
            decoration: const InputDecoration(
              labelText: 'Customer name *',
              isDense: true,
            ),
            validator: (raw) => CustomerMutationRules.nameError(raw ?? ''),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phoneController,
            enabled: !_submitting,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Phone *',
              isDense: true,
            ),
            validator: (raw) => CustomerMutationRules.phoneError(raw ?? ''),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _emailController,
            enabled: !_submitting,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email',
              helperText: 'Optional.',
              isDense: true,
            ),
            validator: (raw) => CustomerMutationRules.emailError(raw ?? ''),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _addressController,
            enabled: !_submitting,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Address',
              helperText: 'Optional.',
              isDense: true,
            ),
            validator: (raw) => CustomerMutationRules.addressError(raw ?? ''),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _areaController,
            enabled: !_submitting,
            decoration: const InputDecoration(
              labelText: 'Area',
              helperText: 'Optional.',
              isDense: true,
            ),
            validator: (raw) => CustomerMutationRules.areaError(raw ?? ''),
          ),
          // Package picker only when this tenant actually has packages
          // (packages feature off → the field is optional server-side).
          if (source.packages.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: _packageId,
              isDense: true,
              decoration: const InputDecoration(
                labelText: 'Package',
                helperText: 'Optional.',
                isDense: true,
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('No package'),
                ),
                for (final plan in source.packages)
                  DropdownMenuItem<String?>(
                    value: plan.id,
                    child: Text('${plan.name} • ${money(plan.price)}'),
                  ),
              ],
              onChanged: _submitting
                  ? null
                  : (value) => setState(() {
                      _packageId = (value == null || value.isEmpty)
                          ? null
                          : value;
                    }),
            ),
          ],
          // Initial status is CREATE-only: the edit mutation has no status
          // parameter (status changes go through the detail screen action).
          if (!widget.isEdit) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _status,
              isDense: true,
              decoration: const InputDecoration(
                labelText: 'Service status',
                isDense: true,
              ),
              items: [
                for (final value in IspCustomerStatus.serviceStatuses)
                  DropdownMenuItem(
                    value: value,
                    child: Text(IspCustomerStatus.serviceStatusLabel(value)),
                  ),
              ],
              onChanged: _submitting
                  ? null
                  : (value) => setState(() {
                      _status = value ?? 'pending';
                    }),
            ),
          ],
          const SizedBox(height: 6),
          _dateField(
            context,
            'Connection date',
            _connection,
            onPick: (value) => setState(() => _connection = value),
            onClear: () => setState(() => _connection = null),
          ),
          _dateField(
            context,
            'Service expiry',
            _expiry,
            onPick: (value) => setState(() => _expiry = value),
            onClear: () => setState(() => _expiry = null),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _billingDayController,
                  enabled: !_submitting,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Billing day',
                    helperText: '1–28, optional.',
                    isDense: true,
                  ),
                  validator: (raw) =>
                      CustomerMutationRules.billingDayError(raw ?? ''),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _feeController,
                  enabled: !_submitting,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Monthly fee',
                    prefixText: '৳ ',
                    helperText: 'Optional.',
                    isDense: true,
                  ),
                  validator: (raw) =>
                      CustomerMutationRules.monthlyFeeError(raw ?? ''),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _notesController,
            enabled: !_submitting,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Notes',
              helperText: 'Optional operator notes.',
              isDense: true,
            ),
            validator: (raw) => CustomerMutationRules.notesError(raw ?? ''),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            _submitting
                ? 'Saving…'
                : widget.isEdit
                ? 'Save changes'
                : 'Create customer',
            onPressed: _submitting ? null : _submit,
          ),
          if (_submitting) ...[
            const SizedBox(height: 12),
            const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Optional date row: pick + clear, never a fabricated default date.
  Widget _dateField(
    BuildContext context,
    String label,
    DateTime? value, {
    required ValueChanged<DateTime> onPick,
    required VoidCallback onClear,
  }) => Row(
    children: [
      Expanded(
        child: TextButton.icon(
          onPressed: _submitting
              ? null
              : () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: value ?? DateTime.now(),
                    firstDate: DateTime(2000, 1, 1),
                    lastDate: DateTime(2100, 12, 31),
                  );
                  if (picked != null && mounted) onPick(picked);
                },
          icon: const Icon(Icons.calendar_today_outlined, size: 16),
          label: Text(
            AppStrings.text(
              context,
              value == null ? '$label: Not set' : '$label: ${dateLabel(value)}',
            ),
            style: const TextStyle(fontSize: 13),
          ),
        ),
      ),
      if (value != null)
        TextButton(
          onPressed: _submitting ? null : onClear,
          child: const Text('Clear', style: TextStyle(fontSize: 12)),
        ),
    ],
  );

  Widget _kv(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.navy,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Everything the form needs before it may build: the tenant's packages
/// and, for an edit, the canonical detail row (null on create).
class _FormSource {
  const _FormSource(this.packages, this.detail);
  final List<Plan> packages;
  final IspCustomerDetail? detail;
}
