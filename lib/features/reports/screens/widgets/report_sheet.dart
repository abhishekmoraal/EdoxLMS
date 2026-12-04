import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax/iconsax.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../common/widgets/buttons/async_button.dart';
import '../../../../common/widgets/form/form_fields.dart';
import '../../../../common/widgets/popups/dialogs.dart';
import '../../../../utils/constants/sizes.dart';
import '../../../../utils/helpers/file_saver/file_saver.dart';
import '../../../../utils/helpers/helper_function.dart';
import '../../../../utils/popups/loaders.dart';
import '../../controllers/report_controller.dart';
import '../../models/report_model.dart';

/// -- "Download Report": choose a month or a date range, then download the Excel report of one library.
/// Administration also gets "Download CSV" (a .zip of 4 CSV files).
class XReportSheet {
  XReportSheet._();

  static Future<void> show(BuildContext context, {required String libraryId, bool administration = false}) {
    return XDialogs.sheet(
      context,
      title: 'Download Report',
      child: _ReportForm(libraryId: libraryId, administration: administration),
    );
  }

  /// Android / iOS: where the file was saved, with Open and Share. Web: the browser already downloaded it.
  static Future<void> showSaved(BuildContext context, XSavedFile file) async {
    if (kIsWeb || file.path == null) {
      XLoaders.successSnackBar(title: 'Report downloaded', message: file.name);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Report saved'),
        content: Text(file.inDownloads ? '${file.name}\nSaved in Downloads.' : '${file.name}\nSaved in ${file.path}'),
        actions: [
          TextButton.icon(
            onPressed: () => SharePlus.instance.share(ShareParams(files: [XFile(file.path!)])),
            icon: const Icon(Iconsax.share),
            label: const Text('Share'),
          ),
          TextButton.icon(
            onPressed: () async {
              final result = await OpenFilex.open(file.path!);
              if (result.type != ResultType.done) {
                XLoaders.warningSnackBar(title: 'Could not open the file', message: result.message);
              }
            },
            icon: const Icon(Iconsax.document_text),
            label: const Text('Open'),
          ),
        ],
      ),
    );
  }
}

enum _Mode { month, range }

class _ReportForm extends ConsumerStatefulWidget {
  const _ReportForm({required this.libraryId, required this.administration});

  final String libraryId;
  final bool administration;

  @override
  ConsumerState<_ReportForm> createState() => _ReportFormState();
}

class _ReportFormState extends ConsumerState<_ReportForm> {
  static final _today = XHelperFunctions.todayInIndia();

  _Mode _mode = _Mode.month;
  DateTime _month = DateTime(_today.year, _today.month);
  DateTime _from = DateTime(_today.year, _today.month);
  DateTime _to = _today;

  /// This month and the 5 years before it, newest first.
  static final _months = [for (var i = 0; i < 60; i++) DateTime(_today.year, _today.month - i)];

  ReportPeriod get _period => _mode == _Mode.month ? ReportPeriod.month(_month) : ReportPeriod.range(_from, _to);

  Future<void> _download(ReportFormat format) async {
    final period = _period; // throws a message when the range is not valid
    final file = await ref.read(reportControllerProvider).download(widget.libraryId, period, format);
    if (mounted) await XReportSheet.showSaved(context, file);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        /// Month or range
        SegmentedButton<_Mode>(
          segments: const [
            ButtonSegment(value: _Mode.month, label: Text('Month'), icon: Icon(Iconsax.calendar_1)),
            ButtonSegment(value: _Mode.range, label: Text('Range'), icon: Icon(Iconsax.calendar_2)),
          ],
          selected: {_mode},
          onSelectionChanged: (selection) => setState(() => _mode = selection.first),
        ),
        const SizedBox(height: XSizes.spaceBtwItems),
        if (_mode == _Mode.month)
          DropdownButtonFormField<DateTime>(
            initialValue: _month,
            decoration: const InputDecoration(prefixIcon: Icon(Iconsax.calendar_1), labelText: 'Month'),
            items: [
              for (final m in _months)
                DropdownMenuItem(
                  value: m,
                  child: Text(XHelperFunctions.getFormattedDate(m, format: 'MMMM yyyy')),
                ),
            ],
            onChanged: (value) => setState(() => _month = value ?? _month),
          )
        else ...[
          XDateField(
            label: 'From date',
            date: _from,
            firstDate: DateTime(2020),
            lastDate: DateTime(_today.year + 1, 12, 31),
            onChanged: (value) => setState(() => _from = value),
          ),
          const SizedBox(height: XSizes.spaceBtwInputFields),
          XDateField(
            label: 'To date',
            date: _to,
            firstDate: DateTime(2020),
            lastDate: DateTime(_today.year + 1, 12, 31),
            onChanged: (value) => setState(() => _to = value),
          ),
          if (_to.isBefore(_from))
            Padding(
              padding: const EdgeInsets.only(top: XSizes.xs),
              child: Text(
                'The "To" date must be on or after the "From" date.',
                style: textTheme.labelMedium!.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
        const SizedBox(height: XSizes.spaceBtwSections),

        /// Download
        if (widget.administration) ...[
          XAsyncButton(
            label: 'Download Excel',
            icon: Iconsax.document_download,
            errorTitle: 'Could not download the report',
            onPressed: () => _download(ReportFormat.excel),
          ),
          const SizedBox(height: XSizes.sm),
          XAsyncButton(
            label: 'Download CSV',
            icon: Iconsax.document_download,
            outlined: true,
            errorTitle: 'Could not download the report',
            onPressed: () => _download(ReportFormat.csv),
          ),
        ] else
          XAsyncButton(
            label: 'Download',
            icon: Iconsax.document_download,
            errorTitle: 'Could not download the report',
            onPressed: () => _download(ReportFormat.excel),
          ),
      ],
    );
  }
}
