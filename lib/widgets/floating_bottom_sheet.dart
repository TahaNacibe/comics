import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Shows a transparent modal sheet containing a spaced, rounded surface.
Future<T?> showFloatingBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isDismissible = true,
  bool enableDrag = true,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  isDismissible: isDismissible,
  enableDrag: enableDrag,
  elevation: 0,
  backgroundColor: Colors.transparent,
  builder: (context) => FloatingBottomSheet(child: builder(context)),
);

/// Shared surface used by import, folder selection, and confirmation sheets.
class FloatingBottomSheet extends StatelessWidget {
  final Widget child;

  const FloatingBottomSheet({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    final minHeight = size.height * 0.46;
    final maxHeight = size.height * 0.84;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: minHeight,
            maxHeight: maxHeight,
          ),
          child: Material(
            color: theme.colorScheme.surface,
            elevation: 0,
            shadowColor: Colors.transparent,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// A reusable yes/no prompt shown inside the floating sheet surface.
class ConfirmActionSheet extends StatelessWidget {
  final String title;
  final String message;
  final String confirmLabel;
  final IconData icon;

  const ConfirmActionSheet({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.icon = LucideIcons.alertTriangle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 30,
            height: 3,
            decoration: BoxDecoration(
              color: colors.outlineVariant,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Icon(icon, size: 26, color: colors.primary),
        const SizedBox(height: 8),
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          message,
          style: Theme.of(context).textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('CANCEL'),
        ),
      ],
    );
  }
}

/// Displays an operation error and optional technical details in a sheet.
class ErrorDetailsSheet extends StatelessWidget {
  final String error;
  final String? details;

  const ErrorDetailsSheet({super.key, required this.error, this.details});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Icon(
            LucideIcons.circleAlert,
            size: 20,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'ERROR',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => Navigator.pop(context),
            icon: const Icon(LucideIcons.x, size: 18),
          ),
        ],
      ),
      SelectableText(error),
      if (details != null && details!.isNotEmpty) ...[
        const SizedBox(height: 8),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          title: const Text('DETAILS'),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: SelectableText(
                details!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 10),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('CLOSE'),
      ),
    ],
  );
}

/// Opens the common error sheet for a failed app operation.
Future<void> showAppErrorSheet(
  BuildContext context,
  String error, {
  Object? details,
}) async {
  await showFloatingBottomSheet<void>(
    context: context,
    builder: (_) =>
        ErrorDetailsSheet(error: error, details: details?.toString()),
  );
}
