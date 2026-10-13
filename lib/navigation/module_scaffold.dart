import 'package:flutter/material.dart';

import '../core/localization/app_strings.dart';
import '../core/widgets/components.dart';

/// Marks the subtree that renders UNDER the role shell's header
/// (supplied by RoleAppShell around its module stack).
///
/// A screen inside this scope shares ONE header system with the shell:
///
/// * the shell owns branding, workspace/role context, notifications and
///   profile (its single top AppBar);
/// * the screen contributes only its page title, optional subtitle and
///   page-level actions through [ModuleScaffold] — a compact inline row,
///   never a second stacked AppBar.
///
/// Pushed detail/form routes are NOT inside this scope (a pushed route
/// covers the shell entirely), so they keep their normal AppBar with a
/// back button exactly as before.
class ShellScope extends InheritedWidget {
  const ShellScope({super.key, required super.child});

  /// Whether [context] currently sits inside a shell header. Screens use
  /// this to pick their header treatment — never a role or permission
  /// check (access stays with RouteGuard / RecordPaymentAccess etc.).
  static bool isEmbedded(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ShellScope>() != null;

  @override
  bool updateShouldNotify(ShellScope oldWidget) => false;
}

/// The one header builder for root module screens.
///
/// * Embedded inside a shell (ShellScope present): renders a compact
///   inline title row + page actions directly under the shell header, so
///   only ONE top-header area is visible and no page title is duplicated.
/// * Standalone (pushed route, or a test host without a shell): renders
///   the classic Scaffold AppBar with the same title and actions, which
///   is what gives pushed detail/form screens their back navigation.
///
/// Both modes share the Phase 13 design system — this widget only decides
/// WHERE the title and actions live, never how they are styled.
class ModuleScaffold extends StatelessWidget {
  const ModuleScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.actions = const <Widget>[],
  });

  /// Page title (localized through AppStrings, like the former AppBar).
  final String title;

  /// Optional secondary line under the page title (compact mode only).
  final String? subtitle;

  /// Page-level actions (refresh, add …). Rendered as AppBar actions when
  /// standalone and right-aligned in the inline header row when embedded.
  final List<Widget> actions;

  /// The screen body (typically the Column of search/filters/results).
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final label = AppStrings.text(context, title);
    if (!ShellScope.isEmbedded(context)) {
      return Scaffold(
        appBar: AppBar(title: Text(label), actions: actions),
        body: body,
      );
    }
    // Embedded: ONE header system — slim inline page header under the
    // shell's brand header. Deliberately not an AppBar: no duplicate
    // chrome, no duplicated branding, minimal vertical space.
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 4, 2),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                          height: 1.2,
                        ),
                      ),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            AppStrings.text(context, subtitle!),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                for (final action in actions) action,
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
