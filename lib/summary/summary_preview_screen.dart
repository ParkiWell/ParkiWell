import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show ByteData, rootBundle;
import 'package:pdf/pdf.dart' show PdfPageFormat;

import '../services/exported_file.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart' show SectionHeading, surfaceDecoration;
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import 'health_summary.dart';
import 'summary_csv.dart';
import 'summary_document.dart';
import 'summary_pdf.dart';

/// Makes the file of a summary. See [createSummaryPdf].
typedef SummaryPdfMaker =
    Future<SummaryPdf> Function(
      HealthSummary summary, {
      required List<SummaryBlock> blocks,
      required PdfPageFormat paper,
      required SummaryFonts fonts,
    });

/// What a person can do with a summary.
enum _Action { save, share, print, csv }

/// The words of the report, before anything leaves the app, and what a person
/// can do with it.
class SummaryPreviewScreen extends StatefulWidget {
  const SummaryPreviewScreen({
    super.key,
    required this.summary,
    this.create = createSummaryPdf,
  });

  final HealthSummary summary;
  final SummaryPdfMaker create;

  @override
  State<SummaryPreviewScreen> createState() => _SummaryPreviewScreenState();
}

class _SummaryPreviewScreenState extends State<SummaryPreviewScreen> {
  /// A longer report is hard to use at an appointment.
  static const int _manyPages = 20;

  final Singleton _singleton = Singleton();
  late final bool _hadProfile;

  final PdfPageFormat _paper = paperOf(
    WidgetsBinding.instance.platformDispatcher.locale.countryCode,
  );
  late final List<SummaryBlock> _blocks = describeSummary(
    widget.summary,
    doseColumns: doseColumnsOn(_paper),
  );
  late final List<WidgetBuilder> _lines = [
    for (final block in _blocks) ..._linesOf(block),
  ];

  /// Null while the file is being made, and after that failed.
  SummaryPdf? _pdf;
  bool _hasFailed = false;
  late Future<SummaryPdf?> _making;
  bool _canPrint = false;

  /// The action whose dialog of the system is open or about to open. Its button
  /// shows that, because the dialog can take a while.
  _Action? _running;

  @override
  void initState() {
    super.initState();
    _hadProfile = _singleton.hasProfile;
    _making = _make();
    _singleton.addListener(_onStoreChanged);
    unawaited(
      ExportedFile.canPrint().then((canPrint) {
        if (mounted) setState(() => _canPrint = canPrint);
      }),
    );
  }

  @override
  void dispose() {
    _singleton.removeListener(_onStoreChanged);
    super.dispose();
  }

  /// This page holds a copy of the records. It must not outlive them when the
  /// person signs out or erases the device.
  void _onStoreChanged() {
    if (!_hadProfile || _singleton.hasProfile || !mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<SummaryPdf?> _make() async {
    try {
      Future<ByteData> font(String weight) =>
          rootBundle.load('assets/fonts/NunitoSans-$weight.ttf');
      final pdf = await widget.create(
        widget.summary,
        blocks: _blocks,
        paper: _paper,
        fonts: (
          regular: await font('Regular'),
          semiBold: await font('SemiBold'),
          bold: await font('Bold'),
        ),
      );
      if (mounted) setState(() => _pdf = pdf);
      return pdf;
    } catch (_) {
      // What went wrong can name a record, so it is not logged.
      if (mounted) setState(() => _hasFailed = true);
      return null;
    }
  }

  void _makeAgain() {
    HapticUtils.lightImpact();
    setState(() {
      _hasFailed = false;
      _making = _make();
    });
  }

  // Actions

  /// Runs the [work] of [action], which returns what to say after it. Says
  /// [failure] when it fails. Another tap before the end does nothing.
  ///
  /// The file can take a while. The [work] opens no dialog after the person has
  /// left this page, who may have signed out.
  Future<void> _run(
    _Action action,
    Future<String?> Function() work, {
    required String failure,
  }) async {
    if (_running != null) return;
    HapticUtils.lightImpact();
    setState(() => _running = action);
    String? message;
    try {
      message = await work();
    } catch (_) {
      HapticUtils.error();
      message = failure;
    }
    if (!mounted) return;
    setState(() => _running = null);
    if (message != null) showAppMessage(context, message);
  }

  /// Where [button] is on the screen. An iPad opens its dialogs there.
  static Rect? _placeOf(BuildContext button) {
    final box = button.findRenderObject();
    return box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  static String _day(DateTime day) => day.toIso8601String().substring(0, 10);

  /// The name of the person is never in the name of a file, which a mail or a
  /// cloud drive shows to others.
  String _fileName(String ending) {
    final period = widget.summary.period;
    return '$summaryFilePrefix ${_day(period.from)} to ${_day(period.to)}'
        '.$ending';
  }

  ExportedFile _pdfFile(SummaryPdf pdf) => ExportedFile(
    name: _fileName('pdf'),
    mimeType: 'application/pdf',
    bytes: pdf.bytes,
  );

  static const String _shareFailure =
      "Couldn't open the sharing options. Try again.";

  Future<void> _sharePdf(BuildContext button) => _run(_Action.share, () async {
    final origin = _placeOf(button);
    final pdf = await _making;
    if (pdf == null || !mounted) return null;
    await _pdfFile(pdf).share(subject: summaryFilePrefix, origin: origin);
    // A closed share sheet does not tell whether anything was sent.
    return null;
  }, failure: _shareFailure);

  Future<void> _savePdf() => _run(
    _Action.save,
    () async {
      final pdf = await _making;
      if (pdf == null || !mounted) return null;
      return await _pdfFile(pdf).save() ? 'Summary saved.' : null;
    },
    failure:
        "Couldn't save the summary. Choose another location and try again.",
  );

  Future<void> _print(BuildContext row) => _run(
    _Action.print,
    () async {
      final origin = _placeOf(row);
      final pdf = await _making;
      if (pdf == null || !mounted) return null;
      await _pdfFile(pdf).print(pages: pdf.pages, origin: origin);
      return null;
    },
    failure: "Couldn't print the summary. Save it as a PDF, or try again.",
  );

  Future<void> _exportCsv(BuildContext row) async {
    final saves = await showChoiceDialog<bool>(
      context,
      title: 'Export a CSV file?',
      message:
          'The file has the records in this summary, ready to open in a '
          "spreadsheet app. It isn't a backup, so ParkiWell can't restore your "
          'records from it.',
      primary: const DialogChoice('Save CSV', true),
      others: const [DialogChoice('Share CSV', false)],
    );
    if (saves == null || !mounted || !row.mounted) return;
    final origin = _placeOf(row);
    await _run(
      _Action.csv,
      () async {
        final text = await compute(buildSummaryCsv, widget.summary);
        if (!mounted) return null;
        final file = ExportedFile(
          name: _fileName('csv'),
          mimeType: 'text/csv',
          bytes: utf8.encode(text),
        );
        if (saves) return await file.save() ? 'CSV file saved.' : null;
        await file.share(subject: summaryFilePrefix, origin: origin);
        return null;
      },
      failure: saves
          ? "Couldn't save the CSV file. Choose another location and try again."
          : _shareFailure,
    );
  }

  // Page

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Preview',
    dock: _hasFailed ? null : _dock(context),
    // The page reports the room under its bars to the body only.
    body: Builder(builder: _content),
  );

  /// The two usual ways to keep the file. Large text has room for one.
  Widget _dock(BuildContext context) {
    // Half of a small phone is narrow for a label with an icon.
    const padding = EdgeInsets.symmetric(horizontal: AppSpace.s3, vertical: 15);
    final save = ModernButton(
      text: 'Save PDF',
      isLoading: _running == _Action.save,
      padding: padding,
      onPressed: _savePdf,
    );
    if (usesLargeText(context)) return save;
    return Row(
      children: [
        Expanded(child: save),
        const SizedBox(width: AppSpace.s3),
        Expanded(
          child: Builder(
            builder: (button) => ModernButton(
              text: 'Share',
              semanticLabel: 'Share PDF',
              icon: AppIcons.share,
              isOutlined: true,
              isLoading: _running == _Action.share,
              padding: padding,
              onPressed: () => _sharePdf(button),
            ),
          ),
        ),
      ],
    );
  }

  /// A row of the list. The [onTap] gets the row, where an iPad opens its dialog.
  Widget _row(
    _Action action, {
    required String title,
    required void Function(BuildContext row) onTap,
    String? subtitle,
  }) => Builder(
    builder: (row) => GroupedRow(
      title: title,
      subtitle: subtitle,
      trailing: _running == action
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                semanticsLabel: 'In progress',
              ),
            )
          : null,
      onTap: () => onTap(row),
    ),
  );

  Widget _content(BuildContext context) {
    final padding = pagePadding(context);
    final textTheme = Theme.of(context).textTheme;
    final rows = [
      if (!_hasFailed) ...[
        if (usesLargeText(context))
          _row(_Action.share, title: 'Share', onTap: _sharePdf),
        if (_canPrint) _row(_Action.print, title: 'Print', onTap: _print),
      ],
      if (hasCsvRecords(widget.summary))
        _row(
          _Action.csv,
          title: 'Export for a spreadsheet (CSV)',
          subtitle: _describeCsv(),
          onTap: _exportCsv,
        ),
    ];
    return PageScroll.slivers(
      slivers: [
        SliverPadding(
          padding: padding.copyWith(bottom: AppSpace.heading),
          sliver: SliverList.list(
            children: [
              if (_hasFailed) ...[
                StatusCard(
                  title: "Couldn't create the PDF",
                  lines: const [
                    'Your records are unchanged. You can still read the '
                        'summary below.',
                  ],
                  tone: StatusTone.attention,
                  isLive: true,
                  leadsWithActions: true,
                  actions: [
                    ModernButton(text: 'Try again', onPressed: _makeAgain),
                  ],
                ),
                const SizedBox(height: AppSpace.s6),
              ],
              if (!_hasFailed || rows.isNotEmpty)
                Text(
                  "This file isn't encrypted. Anyone who has it can read it, "
                  'so share it only with people you trust.',
                  style: textTheme.bodyLarge,
                ),
              if (rows.isNotEmpty) ...[
                const SizedBox(height: AppSpace.s4),
                GroupedSection(children: rows),
              ],
              const SizedBox(height: AppSpace.section),
              const SectionHeading(title: 'Your summary'),
              if (_describePages() case final pages?) ...[
                const SizedBox(height: AppSpace.s1),
                // It tells a screen reader that the file is ready.
                Semantics(
                  liveRegion: true,
                  child: Text(pages, style: textTheme.bodyMedium),
                ),
              ],
            ],
          ),
        ),
        SliverPadding(
          padding: padding.copyWith(top: 0),
          sliver: DecoratedSliver(
            decoration: surfaceDecoration(context),
            sliver: SliverPadding(
              padding: const EdgeInsets.all(AppSpace.card),
              // A year of records is long, so only visible lines are built.
              sliver: SliverList.builder(
                itemCount: _lines.length,
                itemBuilder: (context, index) => _lines[index](context),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String? _describeCsv() {
    final missing = joinWords([
      if (widget.summary.name != null) 'your name',
      if (widget.summary.schedules != null) 'the medication list',
    ]);
    return missing.isEmpty ? null : 'The same records, without $missing.';
  }

  String? _describePages() {
    final pages = _pdf?.pages;
    if (pages == null) return null;
    return [
      'The PDF has ${counted(pages, 'page')}.',
      if (pages > _manyPages && widget.summary.listsEntries)
        'Turn off the date and time of each record for a shorter report.',
    ].join(' ');
  }

  /// A table does not fit a phone, and even less with large text. Each row
  /// becomes a small group that reads in the same order as in the file.
  static Iterable<WidgetBuilder> _linesOf(SummaryBlock block) sync* {
    switch (block) {
      case SummaryHeading(:final text, :final level):
        yield (context) => Padding(
          padding: EdgeInsets.only(
            top: level == 1 ? 0 : AppSpace.s6,
            bottom: AppSpace.s2,
          ),
          child: Semantics(
            header: true,
            child: WholeWordText(
              text,
              style: level <= 2
                  ? Theme.of(context).textTheme.titleLarge
                  : Theme.of(context).textTheme.titleMedium,
            ),
          ),
        );
      case SummaryText(:final text, :final isStrong):
        yield (context) => Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.s2),
          child: WholeWordText(
            text,
            style: isStrong
                ? Theme.of(context).textTheme.titleSmall
                : Theme.of(context).textTheme.bodyLarge,
          ),
        );
      case SummaryTable(:final columns, :final rows):
        for (final row in rows) {
          yield (context) => _RowGroup(columns: columns, row: row);
        }
    }
  }
}

/// One row of a table, with the title of each column before its value.
class _RowGroup extends StatelessWidget {
  const _RowGroup({required this.columns, required this.row});

  final List<SummaryColumn> columns;
  final SummaryRow row;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final large = usesLargeText(context);
    // The columns of the doses are named after a medication and its time, which
    // is longer than the answer beside it.
    final labelShare = columns.skip(1).any((column) => column.label.length > 20)
        ? 3
        : 2;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.s3),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.colors.divider)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WholeWordText(row.cells.first.text, style: textTheme.titleSmall),
            const SizedBox(height: AppSpace.s1),
            for (final (index, cell) in row.cells.indexed)
              if (index > 0 && cell.text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: large
                      ? WholeWordText(
                          '${columns[index].label}: ${cell.text}',
                          style: textTheme.bodyMedium,
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: labelShare,
                              child: Text(
                                columns[index].label,
                                style: textTheme.bodyMedium?.copyWith(
                                  color: context.colors.textTertiary,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpace.s3),
                            Expanded(
                              flex: 5 - labelShare,
                              child: Text(
                                cell.text,
                                style: textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                ),
          ],
        ),
      ),
    );
  }
}
