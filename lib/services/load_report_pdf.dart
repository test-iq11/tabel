import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_text_shaper/pdf_text_shaper.dart';

import 'load_report.dart';

/// Print the same load matrix as the preview. Split wide schools into
/// groups of columns, repeating identifiers and whole-school totals on each.
class LoadReportPdf {
  const LoadReportPdf();

  Future<Uint8List> build({
    required String schoolName,
    required List<List<String>> rows,
    PdfPageFormat? pageFormat,
    LoadReportKind kind = LoadReportKind.subjects,
  }) async {
    if (rows.length < 3 ||
        rows.first.length < 3 ||
        rows.any((r) => r.length != rows.first.length)) {
      throw ArgumentError(kind.emptyMessage);
    }
    final format = pageFormat ?? PdfPageFormat.a4.landscape;
    final pdf = pw.Document(title: kind.title, author: schoolName);
    final logo = pw.MemoryImage(
      (await rootBundle.load('assets/app_icon/jadwali_icon_06.png')).buffer
          .asUint8List(),
    );
    final fonts = <ShapedFont>[];
    Future<ShapedFont> load(String name) async {
      final bytes = await rootBundle.load('assets/fonts/$name.ttf');
      final font = ShapedFont.fromBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        name: name,
      );
      fonts.add(font);
      return font;
    }

    try {
      final bold = await load('UI-Bold');
      final normal = await load('UI-Regular');
      final fallback = await load('Report-Regular');
      const navy = PdfColor.fromInt(0xff212554);
      const purple = PdfColor.fromInt(0xff5146ce);
      const teal = PdfColor.fromInt(0xff08736a);
      const muted = PdfColor.fromInt(0xff636d87);
      const white = PdfColors.white;
      const mint = PdfColor.fromInt(0xffe2f7f2);
      const rule = PdfColor.fromInt(0xffdfe5f1);
      const labelFill = PdfColor.fromInt(0xffeeedff);
      const alternate = PdfColor.fromInt(0xfff5f7fc);
      final scale =
          math.min(format.height, format.width) / PdfPageFormat.a4.width;
      final width = format.width / scale - 48;
      final height = format.height / scale - 44;
      final labelWidth = math.min(176.0, width * .244);
      final sumWidth = math.min(90.0, width * .13);
      final dataWidth = width - labelWidth - sumWidth;
      final count = rows.first.length - 2;
      final rowCount = rows.length - 2;
      final xPages = (count / math.max(1, (dataWidth / 56).floor())).ceil();
      final yPages = (rowCount / math.max(1, ((height - 173) / 27).floor()))
          .ceil();
      final perPage = (rowCount / yPages).ceil();
      final perGroup = (count / xPages).ceil();
      final pageCount = xPages * yPages;
      final rowHeight = math.min(46.0, (height - 173) / perPage);
      final textSize = (rowHeight * .34).clamp(10.5, 14.0);
      pw.Widget text(
        String value,
        double size,
        PdfColor color, {
        bool strong = true,
      }) {
        final face = strong ? bold : normal;
        return pw.FittedBox(
          fit: pw.BoxFit.scaleDown,
          child: int.tryParse(value) != null
              ? pw.Text(
                  value,
                  style: pw.TextStyle(
                    font: face.pdfFont,
                    fontSize: size * scale,
                    color: color,
                  ),
                  textDirection: pw.TextDirection.ltr,
                )
              : ShapedText(
                  value.replaceAll(RegExp(r'[\r\n]+'), ' '),
                  style: ShapedTextStyle(
                    font: face,
                    fallbackFonts: [fallback],
                    fontSize: size * scale,
                    color: color,
                    direction: ShapedTextDirection.rightToLeft,
                    align: ShapedTextAlign.center,
                  ),
                ),
        );
      }

      pw.Widget heading() => pw.SizedBox(
        height: 62 * scale,
        child: pw.Row(
          children: [
            pw.Container(
              width: 195 * scale,
              height: 48 * scale,
              decoration: pw.BoxDecoration(
                color: mint,
                borderRadius: pw.BorderRadius.circular(12 * scale),
              ),
              padding: pw.EdgeInsets.symmetric(horizontal: 14 * scale),
              child: pw.Row(
                children: [
                  text(
                    rows.last[kind.totalColumn(rows.first.length)],
                    23,
                    teal,
                  ),
                  pw.SizedBox(width: 10 * scale),
                  pw.Expanded(child: text('إجمالي الحصص الأسبوعية', 11, teal)),
                ],
              ),
            ),
            pw.SizedBox(width: 18 * scale),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                  pw.SizedBox(
                    height: 32 * scale,
                    child: text(kind.title, 21, navy),
                  ),
                  pw.SizedBox(
                    height: 24 * scale,
                    child: text(schoolName, 13, purple),
                  ),
                ],
              ),
            ),
            pw.SizedBox(width: 12 * scale),
            pw.Image(logo, width: 46 * scale, height: 46 * scale),
          ],
        ),
      );

      for (var y = 0; y < yPages; y++) {
        final firstRow = y * perPage + 1;
        final endRow = math.min(rowCount + 1, firstRow + perPage);
        for (var x = 0; x < xPages; x++) {
          final first = x * perGroup + 1;
          final end = math.min(count + 1, first + perGroup);
          final page = y * xPages + x + 1;
          final colWidth = dataWidth / (end - first);
          pw.Widget cell(int r, int c) {
            final header = r == 0, footer = r == rows.length - 1;
            final label = c == 0, last = c == rows.first.length - 1;
            final value = rows[r][c];
            final tone = kind.tone(c, rows.first.length, value);
            final strong = tone != LoadCell.normal;
            final accent = tone == LoadCell.highlight;
            final background = header || footer
                ? (accent
                      ? teal
                      : header
                      ? purple
                      : navy)
                : switch (tone) {
                    LoadCell.highlight => mint,
                    LoadCell.remaining => const PdfColor.fromInt(0xfffff2d6),
                    LoadCell.over => const PdfColor.fromInt(0xffffe4e3),
                    LoadCell.normal =>
                      label
                          ? labelFill
                          : r.isEven
                          ? alternate
                          : white,
                  };
            final ink = header || footer
                ? white
                : switch (tone) {
                    LoadCell.highlight => teal,
                    LoadCell.remaining => const PdfColor.fromInt(0xff885000),
                    LoadCell.over => const PdfColor.fromInt(0xffb62938),
                    LoadCell.normal => value == '0' ? muted : navy,
                  };
            final h = header || footer ? 38.0 : rowHeight;
            return pw.Container(
              width:
                  (label
                      ? labelWidth
                      : last
                      ? sumWidth
                      : colWidth) *
                  scale,
              height: h * scale,
              alignment: pw.Alignment.center,
              decoration: pw.BoxDecoration(
                color: background,
                border: pw.Border.all(
                  width: .32 * scale,
                  color: header || footer ? white : rule,
                ),
              ),
              padding: pw.EdgeInsets.symmetric(
                horizontal: 5 * scale,
                vertical: 2 * scale,
              ),
              child: value.isEmpty
                  ? null
                  : text(
                      value,
                      header || footer
                          ? 13
                          : label
                          ? textSize - .6
                          : textSize,
                      ink,
                      strong: header || footer || strong || label,
                    ),
            );
          }

          pw.Widget line(int r) => pw.Row(
            children: [
              cell(r, rows.first.length - 1),
              for (int c = end - 1; c >= first; c--) cell(r, c),
              cell(r, 0),
            ],
          );
          pdf.addPage(
            pw.Page(
              pageFormat: format,
              margin: pw.EdgeInsets.symmetric(
                horizontal: 24 * scale,
                vertical: 22 * scale,
              ),
              build: (_) => pw.Column(
                children: [
                  heading(),
                  pw.SizedBox(height: 10 * scale),
                  line(0),
                  for (int r = firstRow; r < endRow; r++) line(r),
                  line(rows.length - 1),
                  pw.Spacer(),
                  pw.SizedBox(
                    height: 20 * scale,
                    child: pw.Row(
                      children: [
                        pw.Text(
                          '$page / $pageCount',
                          textDirection: pw.TextDirection.ltr,
                          style: pw.TextStyle(
                            font: fallback.pdfFont,
                            fontSize: 10 * scale,
                            color: muted,
                          ),
                        ),

                        pw.Spacer(),
                        text(
                          xPages > 1 || yPages > 1
                              ? 'المجاميع تشمل جميع الصفحات'
                              : 'جدولي المدرسي',
                          10,
                          muted,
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
      return await pdf.save();
    } finally {
      for (final font in fonts) {
        font.dispose();
      }
    }
  }
}
