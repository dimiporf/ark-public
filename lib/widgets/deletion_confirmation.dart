import 'package:flutter/material.dart';

/// Preserves InkWell feedback and accessibility while tracking the hold point.
class HoldActionInkWell extends StatefulWidget {
  const HoldActionInkWell({
    super.key,
    required this.child,
    this.onTap,
    this.onHold,
  });

  final Widget child;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onHold;

  @override
  State<HoldActionInkWell> createState() => _HoldActionInkWellState();
}

class _HoldActionInkWellState extends State<HoldActionInkWell> {
  Offset? _pointerPosition;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) => _pointerPosition = event.position,
    onPointerCancel: (_) => _pointerPosition = null,
    onPointerUp: (_) => _pointerPosition = null,
    child: InkWell(
      onTap: widget.onTap,
      onLongPress: widget.onHold == null
          ? null
          : () {
              final box = context.findRenderObject()! as RenderBox;
              widget.onHold!(
                _pointerPosition ??
                    box.localToGlobal(box.size.center(Offset.zero)),
              );
            },
      child: widget.child,
    ),
  );
}

Future<bool> confirmDeletion({
  required BuildContext context,
  required Offset position,
  required String title,
  required String description,
  String action = 'Delete',
}) async {
  final viewport = MediaQuery.sizeOf(context);
  final anchor = Offset(
    position.dx / viewport.width,
    position.dy / viewport.height,
  );
  final barrierLabel = MaterialLocalizations.of(context)
      .modalBarrierDismissLabel;
  return await showGeneralDialog<bool>(
        context: context,
        barrierDismissible: true,
        barrierLabel: barrierLabel,
        barrierColor: Colors.black54,
        pageBuilder: (dialogContext, _, _) {
          final theme = Theme.of(dialogContext);
          final colors = theme.colorScheme;
          final size = MediaQuery.sizeOf(dialogContext);
          final padding = MediaQuery.paddingOf(dialogContext);
          final actionDirection = anchor.dx < .5
              ? TextDirection.rtl
              : TextDirection.ltr;
          final dialogPosition = Offset(
            size.width * anchor.dx - padding.left - 12,
            size.height * anchor.dy - padding.top - 12,
          );
          // Keep the actions directly under the title when a hold is near the top.
          final actionsBeforeDescription = dialogPosition.dy < 145;
          final actions = Align(
            alignment: actionDirection == TextDirection.ltr
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: Wrap(
              alignment: WrapAlignment.end,
              textDirection: actionDirection,
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  autofocus: true,
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.error,
                    foregroundColor: colors.onError,
                  ),
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(action),
                ),
              ],
            ),
          );
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: CustomSingleChildLayout(
                delegate: _DeletionDialogLayout(
                  position: dialogPosition,
                  actionsBeforeDescription: actionsBeforeDescription,
                  actionDirection: actionDirection,
                ),
                child: Semantics(
                  scopesRoute: true,
                  explicitChildNodes: true,
                  child: Material(
                    color: colors.surfaceContainerHigh,
                    elevation: 8,
                    borderRadius: BorderRadius.circular(20),
                    clipBehavior: Clip.antiAlias,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            namesRoute: true,
                            child: Text(
                              title,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (actionsBeforeDescription) ...[
                            actions,
                            const SizedBox(height: 8),
                          ],
                          Text(description, style: theme.textTheme.bodyMedium),
                          if (!actionsBeforeDescription) ...[
                            const SizedBox(height: 8),
                            actions,
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ) ??
      false;
}

class _DeletionDialogLayout extends SingleChildLayoutDelegate {
  const _DeletionDialogLayout({
    required this.position,
    required this.actionDirection,
    required this.actionsBeforeDescription,
  });

  final Offset position;
  final TextDirection actionDirection;
  final bool actionsBeforeDescription;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tightFor(width: 320).enforce(constraints.loosen());

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    // The trailing destructive button sits close to the hold in either direction.
    final left = actionDirection == TextDirection.ltr
        ? position.dx - childSize.width + 58
        : position.dx - 58;
    final top = actionsBeforeDescription
        ? position.dy - 62
        : position.dy - childSize.height + 36;
    return Offset(
      left.clamp(0, size.width - childSize.width).toDouble(),
      top.clamp(0, size.height - childSize.height).toDouble(),
    );
  }

  @override
  bool shouldRelayout(_DeletionDialogLayout oldDelegate) =>
      position != oldDelegate.position ||
      actionDirection != oldDelegate.actionDirection;
}
