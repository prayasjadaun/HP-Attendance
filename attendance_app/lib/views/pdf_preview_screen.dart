import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../core/haptics.dart';
import '../core/ui.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../theme/app_spacing.dart';
import '../theme/app_text_styles.dart';
import '../widgets/common.dart';

/// Builds a PDF, shows the real pages, then print / share / save to Files.
class PdfPreviewScreen extends StatefulWidget {
  const PdfPreviewScreen({
    super.key,
    required this.title,
    required this.fileName,
    required this.build,
  });

  final String title;
  final String fileName;
  final Future<Uint8List> Function() build;

  @override
  State<PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

/// Neutral grey "desk" behind the pages, like a document viewer.
const _desk = Color(0xFFDCDDE4);

class _PdfPreviewScreenState extends State<PdfPreviewScreen> {
  Uint8List? _pdf;
  String? _error;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _make();
  }

  Future<void> _make() async {
    setState(() {
      _pdf = null;
      _error = null;
    });
    try {
      final bytes = await widget.build();
      if (mounted) setState(() => _pdf = bytes);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      debugPrint('PDF build failed: $e');
      if (mounted)
        setState(() => _error = 'Could not create the PDF. Please try again.');
    }
  }

  Future<void> _print() async {
    AppHaptics.tap();
    try {
      await Printing.layoutPdf(onLayout: (_) => _pdf!, name: widget.fileName);
    } catch (_) {
      if (mounted)
        context.showSnack(
          'Printing is not available right now.',
          isError: true,
        );
    }
  }

  Future<void> _share() async {
    if (_sharing) return;
    AppHaptics.tap();
    setState(() => _sharing = true);
    try {
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(_pdf!, mimeType: 'application/pdf')],
          fileNameOverrides: [widget.fileName],
          sharePositionOrigin: box == null
              ? null
              : Rect.fromLTWH(0, box.size.height - 80, box.size.width, 80),
        ),
      );
    } catch (_) {
      if (mounted)
        context.showSnack('Could not open share options.', isError: true);
    }
    if (mounted) setState(() => _sharing = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _desk,
      appBar: AppBar(title: Text(widget.title), backgroundColor: _desk),
      body: _error != null
          ? Center(
              child: EmptyState(
                icon: Iconsax.warning_2_copy,
                title: 'Could not create PDF',
                message: _error,
                action: TextButton.icon(
                  onPressed: _make,
                  icon: const Icon(Iconsax.refresh_copy, size: 18),
                  label: const Text('Try again'),
                ),
              ),
            )
          : _pdf == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: AppColors.primary,
                  ),
                  AppSpacing.md.vGap,
                  Text('Preparing report', style: AppTextStyles.title),
                  Text('Laying out pages...', style: AppTextStyles.caption),
                ],
              ),
            )
          : PdfPreview.builder(
              build: (_) => _pdf!,
              useActions: false,
              allowPrinting: false,
              allowSharing: false,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
              pdfFileName: widget.fileName,
              dpi: 200,
              scrollViewDecoration: const BoxDecoration(color: _desk),
              pagesBuilder: (context, pages) => InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
                  itemCount: pages.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 22),
                    child: Column(
                      children: [
                        // A sheet of paper on the desk.
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.10),
                                blurRadius: 2,
                                offset: const Offset(0, 1),
                              ),
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.16),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: AspectRatio(
                              aspectRatio: pages[i].width / pages[i].height,
                              child: Image(
                                image: pages[i].image,
                                fit: BoxFit.contain,
                                filterQuality: FilterQuality.medium,
                              ),
                            ),
                          ),
                        ),
                        10.vGap,
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            'Page ${i + 1} of ${pages.length}',
                            style: AppTextStyles.caption.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF52556B),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      bottomNavigationBar: _pdf == null
          ? null
          : Container(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.md,
                12,
                AppSpacing.md,
                MediaQuery.paddingOf(context).bottom + 12,
              ),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(AppRadius.xl),
                ),
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Iconsax.document_text_copy,
                        size: 15,
                        color: AppColors.error,
                      ),
                      6.hGap,
                      Expanded(
                        child: Text(
                          widget.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption,
                        ),
                      ),
                    ],
                  ),
                  12.vGap,
                  Row(
                    children: [
                      SizedBox(
                        width: 54,
                        height: 54,
                        child: OutlinedButton(
                          onPressed: _print,
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(54, 54),
                          ),
                          child: const Icon(Iconsax.printer_copy, size: 20),
                        ),
                      ),
                      AppSpacing.sm.hGap,
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _sharing ? null : _share,
                          icon: _sharing
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Iconsax.export_1_copy, size: 20),
                          label: const Text('Share / Save to Files'),
                          style: ElevatedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}
