import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:kharch_mate/extension/theme_extension.dart';
import 'package:kharch_mate/resources/app_dimension.dart';

/// Displays a zoomable full-screen-friendly dialog for an attached bill image.
Future<void> showReceiptPreviewDialog(
  BuildContext context, {
  required String imagePath,
}) async {
  final file = File(imagePath);
  if (!file.existsSync()) return;

  await showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: ctx.colors.cardBackground,
      insetPadding: const EdgeInsets.all(AppDimens.dimen16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimens.dimen16,
              vertical: AppDimens.dimen10,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Attached Bill',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: ctx.colors.textPrimary,
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    color: ctx.colors.textSecondary,
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
          ),
          Flexible(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(16),
              ),
              child: InteractiveViewer(
                child: Image.file(
                  file,
                  fit: BoxFit.contain,
                  cacheWidth: 1600,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
