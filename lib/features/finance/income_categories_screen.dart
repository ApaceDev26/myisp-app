import 'package:flutter/material.dart';

import '../../core/models/isp_finance.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'finance_theme.dart';

/// Category manager for the income book: list, add, edit and archive.
///
/// Archiving (never deleting) keeps every historical income row's label
/// intact while freeing the name for reuse — the backend's partial
/// unique index only pins ACTIVE names. Reads ride the shared cached
/// picker load; every write bumps `financeRevision`, which this screen
/// watches.
class IncomeCategoriesScreen extends StatefulWidget {
  const IncomeCategoriesScreen({super.key});

  @override
  State<IncomeCategoriesScreen> createState() => _IncomeCategoriesScreenState();
}

class _IncomeCategoriesScreenState extends State<IncomeCategoriesScreen> {
  bool _started = false;
  int _revision = 0;
  List<IspIncomeCategory> _items = const [];
  bool _loaded = false;
  late Future<List<IspIncomeCategory>> _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (!_started) {
      _started = true;
      _revision = state.financeRevision;
      _future = _track(state.loadIspIncomeCategories(includeArchived: true));
    } else if (state.financeRevision != _revision) {
      _revision = state.financeRevision;
      _future = _track(
        state.loadIspIncomeCategories(includeArchived: true, refresh: true),
      );
    }
  }

  Future<List<IspIncomeCategory>> _track(
    Future<List<IspIncomeCategory>> source,
  ) {
    final tracked = source.then((categories) {
      if (!mounted) return categories;
      setState(() {
        _items = categories;
        _loaded = true;
      });
      return categories;
    });
    tracked.ignore();
    return tracked;
  }

  Future<List<IspIncomeCategory>> _reload() {
    final state = AppScope.of(context);
    final next = _track(
      state.loadIspIncomeCategories(includeArchived: true, refresh: true),
    );
    setState(() => _future = next);
    return next;
  }

  String _errorMessage(Object error) => error is PortalFailure
      ? error.message
      : error is ServiceUnavailable
      ? 'Your ISP has not connected this service yet. Please try again later.'
      : 'Unable to load data. Please try again.';

  @override
  Widget build(BuildContext context) {
    final canCreate = FinanceAccess.canCreateIncome(
      AppScope.of(context).userContext,
    );
    return ModuleScaffold(
      title: 'Income categories',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: _reload,
        ),
        if (canCreate)
          IconButton(
            tooltip: 'Add category',
            icon: const Icon(Icons.add, size: 24),
            onPressed: () =>
                openPage(context, const IncomeCategoryFormScreen()),
          ),
      ],
      body: RefreshIndicator(
        onRefresh: () async {
          try {
            await _reload();
          } catch (_) {
            // The FutureBuilder renders the retry state for the failure.
          }
        },
        child: FutureBuilder<List<IspIncomeCategory>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(18),
                child: LoadingCards(),
              );
            }
            if (snapshot.hasError && !_loaded) {
              return SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(18),
                child: ServiceState(
                  message: _errorMessage(snapshot.error!),
                  onRetry: _reload,
                ),
              );
            }
            if (_items.isEmpty) {
              return SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(18),
                child: ServiceState(
                  message:
                      'No income categories yet. Add one to group income '
                      'in the P&L report.',
                  onRetry: _reload,
                  empty: true,
                ),
              );
            }
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
              itemCount: _items.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) =>
                  _buildRow(context, _items[index]),
            );
          },
        ),
      ),
    );
  }

  Widget _buildRow(BuildContext context, IspIncomeCategory category) {
    return InkWell(
      onTap: () =>
          openPage(context, IncomeCategoryFormScreen(category: category)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBubble(
              Icons.category_outlined,
              color: category.active ? FinanceColors.orange : AppColors.muted,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (category.description.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      category.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            StatusBadge(
              category.active ? 'Active' : 'Archived',
              color: category.active ? AppColors.green : AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

/// Create/edit ONE income category (archive instead of delete).
class IncomeCategoryFormScreen extends StatefulWidget {
  const IncomeCategoryFormScreen({super.key, this.category});

  final IspIncomeCategory? category;

  @override
  State<IncomeCategoryFormScreen> createState() =>
      _IncomeCategoryFormScreenState();
}

class _IncomeCategoryFormScreenState extends State<IncomeCategoryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  bool _active = true;
  bool _submitting = false;
  String? _error;
  IncomeMutationResult? _result;

  bool get _isCreate => widget.category == null;

  @override
  void initState() {
    super.initState();
    final category = widget.category;
    if (category != null) {
      _nameController.text = category.name;
      _descriptionController.text = category.description;
      _active = category.active;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<IncomeMutationResult> _guard(
    Future<IncomeMutationResult> future,
  ) async {
    try {
      return await future;
    } on ServiceUnavailable {
      return const IncomeMutationResult(
        state: IncomeMutationState.backendError,
        message: 'Your ISP has not connected this service yet.',
      );
    } catch (_) {
      return const IncomeMutationResult(
        state: IncomeMutationState.backendError,
        message: 'The change could not be saved. Please try again.',
      );
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final form = _formKey.currentState;
    if (form != null && !form.validate()) return;
    final draft = IncomeCategoryDraft(
      id: widget.category?.id,
      name: _nameController.text,
      description: _descriptionController.text,
      active: _active,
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
    final result = await _guard(AppScope.of(context).saveIncomeCategory(draft));
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    if (result != null) {
      final success = result.isSuccess;
      return ModuleScaffold(
        title: _isCreate ? 'Add category' : 'Edit category',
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
                                ? (_isCreate
                                      ? 'Category added'
                                      : 'Category updated')
                                : 'Change not applied',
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
              if (!success)
                PrimaryButton(
                  'Try again',
                  onPressed: _submitting
                      ? null
                      : () {
                          setState(() => _result = null);
                          _submit();
                        },
                ),
              const SizedBox(height: 10),
              PrimaryButton(
                'Done',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      );
    }
    return ModuleScaffold(
      title: _isCreate ? 'Add category' : 'Edit category',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _nameController,
                enabled: !_submitting,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Category name',
                  helperText: 'Required — up to 80 characters.',
                  isDense: true,
                ),
                validator: (raw) {
                  final value = (raw ?? '').trim();
                  if (value.isEmpty || value.length > 80) {
                    return 'Category name is required (up to 80 characters).';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _descriptionController,
                enabled: !_submitting,
                maxLength: 300,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  helperText: 'Optional — up to 300 characters.',
                  isDense: true,
                ),
              ),
              SwitchListTile(
                value: _active,
                onChanged: _submitting
                    ? null
                    : (value) => setState(() => _active = value),
                contentPadding: EdgeInsets.zero,
                title: const Text('Active', style: TextStyle(fontSize: 13.5)),
                subtitle: const Text(
                  'Archived categories stay on historical rows but are not '
                  'offered for new income.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.muted),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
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
              PrimaryButton(
                _submitting
                    ? 'Saving…'
                    : (_isCreate ? 'Add category' : 'Save changes'),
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
        ),
      ),
    );
  }
}
