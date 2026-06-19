import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class PdfGeneratorService {
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Future<String> generateAndUploadPdf({
    required String subject,
    required String bodyText,
    required String senderName,
    required String targetName,
    required String refNumber,
    required String senderSealUrl,
    required String? signatureUrl,
    required String headerUrl,
    required String footerUrl,
    required String documentId,
    required String digitalSignature,
    required bool isInternal,
    List<List<String>>? tableData,
  }) async {
    final pdf = pw.Document();

    // Load Arabic Font
    final font = await PdfGoogleFonts.cairoRegular();
    final boldFont = await PdfGoogleFonts.cairoBold();

    // Load Images
    pw.MemoryImage? headerImage;
    if (headerUrl.isNotEmpty) {
      try {
        final bytes = await _downloadFile(headerUrl);
        if (bytes.isNotEmpty) headerImage = pw.MemoryImage(bytes);
      } catch (e) {
        debugPrint('Error loading header: $e');
      }
    }

    pw.MemoryImage? footerImage;
    if (footerUrl.isNotEmpty) {
      try {
        final bytes = await _downloadFile(footerUrl);
        if (bytes.isNotEmpty) footerImage = pw.MemoryImage(bytes);
      } catch (e) {
        debugPrint('Error loading footer: $e');
      }
    }

    pw.MemoryImage? signatureImage;
    if (signatureUrl != null && signatureUrl.isNotEmpty) {
      try {
        final bytes = await _downloadFile(signatureUrl);
        if (bytes.isNotEmpty) signatureImage = pw.MemoryImage(bytes);
      } catch (e) {
        debugPrint('Error loading signature: $e');
      }
    }

    pw.MemoryImage? sealImage;
    if (senderSealUrl.isNotEmpty) {
      try {
        final bytes = await _downloadFile(senderSealUrl);
        if (bytes.isNotEmpty) sealImage = pw.MemoryImage(bytes);
      } catch (e) {
        debugPrint('Error loading seal: $e');
      }
    }

    pw.MemoryImage? defaultLogoImage;
    try {
      final logoData = await rootBundle.load('assets/images/logo.png.png');
      defaultLogoImage = pw.MemoryImage(logoData.buffer.asUint8List());
    } catch (e) {
      debugPrint('Error loading local logo: $e');
    }

    final now = DateTime.now();
    final dateStr = "${now.year}/${now.month.toString().padLeft(2, '0')}/${now.day.toString().padLeft(2, '0')}";

    final String finalHash = (digitalSignature.isNotEmpty) ? digitalSignature : 'legacy_$documentId';
    final verifyUrl = 'https://seiyun-university-system.web.app/#/verify?id=$documentId&hash=$finalHash';

    pdf.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          textDirection: pw.TextDirection.rtl,
          pageFormat: PdfPageFormat.a4.copyWith(
            marginTop: 3.6 * PdfPageFormat.cm,     // هامش علوي للصفحة الأولى لتكون تحت الخط مباشرة
            marginBottom: 2.8 * PdfPageFormat.cm,
            marginLeft: 1.4 * PdfPageFormat.cm,
            marginRight: 1.4 * PdfPageFormat.cm,
          ),
          theme: pw.ThemeData.withFont(
            base: font,
            bold: boldFont,
          ),
          buildBackground: (pw.Context context) {
            return pw.FullPage(
              ignoreMargins: true,
              child: pw.Directionality(
                textDirection: pw.TextDirection.ltr, // لحماية الترويسة من اختلال الـ RTL
                child: pw.Stack(
                  children: [
                    // --- Header Image ---
                    pw.Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: headerImage != null
                          ? pw.Image(headerImage, fit: pw.BoxFit.fitWidth)
                          : pw.Padding(
                              padding: const pw.EdgeInsets.only(top: 25, left: 30, right: 30),
                              child: pw.Row(
                                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: pw.CrossAxisAlignment.center,
                                children: [
                                  pw.Text("Republic of Yemen\nMinistry of Higher Education\nSeiyun University", textAlign: pw.TextAlign.left, style: pw.TextStyle(font: font, fontSize: 11)),
                                  if (defaultLogoImage != null) pw.Image(defaultLogoImage, width: 70, height: 70) else pw.SizedBox(width: 70),
                                  pw.Directionality(
                                    textDirection: pw.TextDirection.rtl,
                                    child: pw.Text("الجمهورية اليمنية\nوزارة التعليم العالي والبحث العلمي\nجامعة سيئون", textAlign: pw.TextAlign.right, style: pw.TextStyle(font: boldFont, fontSize: 11)),
                                  ),
                                ],
                              ),
                            ),
                    ),
                    // --- Footer Image & Barcode ---
                    pw.Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: pw.Stack(
                        children: [
                          if (footerImage != null)
                            pw.Image(footerImage, fit: pw.BoxFit.fitWidth)
                          else
                            pw.Padding(
                              padding: const pw.EdgeInsets.only(left: 30, right: 30, bottom: 20),
                              child: pw.Column(
                                mainAxisSize: pw.MainAxisSize.min,
                                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                                children: [
                                  pw.Divider(thickness: 1, color: PdfColors.black),
                                  pw.SizedBox(height: 5),
                                  pw.Directionality(
                                    textDirection: pw.TextDirection.rtl,
                                    child: pw.Text("وثيقة صادرة إلكترونياً من نظام التراسل الإلكتروني - جامعة سيئون", textAlign: pw.TextAlign.center, style: pw.TextStyle(font: font, fontSize: 9, color: PdfColors.grey700)),
                                  ),
                                ],
                              ),
                            ),
                          pw.Positioned(
                            left: 15,
                            bottom: 8,
                            child: pw.Container(
                              height: 50,
                              width: 50,
                              child: pw.BarcodeWidget(
                                barcode: pw.Barcode.qrCode(),
                                data: verifyUrl,
                                drawText: false,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        header: (pw.Context context) {
          // في الصفحة الثانية وما بعدها، نضيف مساحة فارغة لكي ينزل النص عن الترويسة
          if (context.pageNumber > 1) {
            return pw.SizedBox(height: 0.8 * PdfPageFormat.cm);
          }
          return pw.SizedBox.shrink();
        },
        // === المحتوى: يتدفق تلقائياً بين الصفحات ===
        build: (pw.Context context) {
          List<pw.Widget> content = [];

          // المرجع والتاريخ
          content.add(
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    if (!isInternal) pw.Text('المرجع: $refNumber', style: pw.TextStyle(fontFallback: [font], fontSize: 12)),
                    pw.SizedBox(height: 6), // مسافة بين المرجع والتاريخ
                    pw.Text('التاريخ: $dateStr', style: pw.TextStyle(fontFallback: [font], fontSize: 12)),
                  ],
                ),
                pw.Directionality(
                  textDirection: pw.TextDirection.ltr,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      if (!isInternal) pw.Text('Ref: S U /', style: pw.TextStyle(fontFallback: [font], fontSize: 12)),
                      pw.SizedBox(height: 6),
                      pw.Text('Date:    /    / ', style: pw.TextStyle(fontFallback: [font], fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),
          );

          // الأخ الفاضل
          content.add(pw.SizedBox(height: 35)); // زيادة المسافة
          content.add(
            pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.RichText(
                text: pw.TextSpan(
                  children: [
                    pw.TextSpan(text: 'الاخ الفاضل/  ', style: pw.TextStyle(fontFallback: [boldFont], fontSize: 15, fontWeight: pw.FontWeight.bold)),
                    pw.TextSpan(text: '$targetName ', style: pw.TextStyle(fontFallback: [font], fontSize: 14)),
                    pw.TextSpan(text: ' المحترم', style: pw.TextStyle(fontFallback: [boldFont], fontSize: 16, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
              ),
            ),
          );

          // السلام عليكم
          content.add(pw.SizedBox(height: 25)); // زيادة المسافة
          content.add(
            pw.Center(
              child: pw.Text('السلام عليكم ورحمة الله وبركاته،،', style: pw.TextStyle(fontFallback: [boldFont], fontSize: 14, fontWeight: pw.FontWeight.bold)),
            ),
          );

          // الموضوع
          content.add(pw.SizedBox(height: 15)); // زيادة المسافة
          content.add(
            pw.Center(
              child: pw.RichText(
                textAlign: pw.TextAlign.center,
                text: pw.TextSpan(
                  children: [
                    pw.TextSpan(
                      text: 'الموضوع:  ',
                      style: pw.TextStyle(fontFallback: [boldFont], fontSize: 16, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
                    ),
                    pw.TextSpan(
                      text: subject,
                      style: pw.TextStyle(fontFallback: [boldFont], fontSize: 15, fontWeight: pw.FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ),
          );

          // نص المخاطبة مع الجدول
          content.add(pw.SizedBox(height: 25)); // زيادة المسافة قبل المحتوى
          final parts = bodyText.split('[الجدول]');
          
          for (int i = 0; i < parts.length; i++) {
            if (parts[i].trim().isNotEmpty) {
              content.add(
                pw.Text(
                  parts[i].trim(),
                  style: pw.TextStyle(fontFallback: [font], fontSize: 14, lineSpacing: 8), // زيادة التباعد بين السطور
                  textAlign: pw.TextAlign.justify,
                ),
              );
            }

            if (i == 0 && tableData != null && tableData.isNotEmpty) {
              content.add(pw.SizedBox(height: 5));
              content.add(
                pw.TableHelper.fromTextArray(
                  context: context,
                  data: tableData,
                  border: pw.TableBorder.all(width: 1, color: PdfColors.black),
                  headerStyle: pw.TextStyle(fontFallback: [boldFont], fontWeight: pw.FontWeight.bold, fontSize: 12),
                  cellStyle: pw.TextStyle(fontFallback: [font], fontSize: 12),
                  headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
                  cellAlignment: pw.Alignment.center,
                  cellAlignments: {
                    0: pw.Alignment.center,
                  },
                ),
              );
              content.add(pw.SizedBox(height: 15)); // إضافة مسافة بعد الجدول مباشرة
            }
          }

          // الختام والتوقيع (مجمعين في Column واحد لضمان عدم فصلهم في صفحة لحالهم)
          content.add(
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.SizedBox(height: 20), // مسافة معقولة
                pw.Center(
                  child: pw.Text(
                    'هذا ولكم خالص تقديري واحترامي ،،',
                    style: pw.TextStyle(fontFallback: [boldFont], fontSize: 15, fontWeight: pw.FontWeight.bold),
                  ),
                ),
                pw.SizedBox(height: 15), // مسافة بين الختام والتوقيع
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, // الختم يسار والاسم يمين
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    // الختم (قريب من التذييل / يسار الصفحة)
                    if (sealImage != null)
                      pw.Container(
                        height: 90,   // حجم الختم
                        width: 90,
                        margin: const pw.EdgeInsets.only(bottom: 10, left: 20),
                        child: pw.Image(sealImage, fit: pw.BoxFit.contain),
                      )
                    else
                      pw.SizedBox(), // مساحة فارغة إذا لم يوجد ختم

                    // الاسم والتوقيع (يمين الصفحة)
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        pw.Text(
                          senderName,
                          style: pw.TextStyle(fontFallback: [boldFont], fontSize: 14, fontWeight: pw.FontWeight.bold),
                        ),
                        if (signatureImage != null)
                          pw.Container(
                            height: 70,   // حجم التوقيع
                            width: 100,
                            margin: const pw.EdgeInsets.only(top: 5),
                            child: pw.Image(signatureImage, fit: pw.BoxFit.contain),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            )
          );
          
          return content;
        },
      ),
    );

    final Uint8List pdfBytes = await pdf.save();
    return _uploadFile(pdfBytes, 'comm_${now.millisecondsSinceEpoch}.pdf');
  }

  Future<Uint8List> _downloadFile(String url) async {
    final response = await http.get(Uri.parse(url));
    if (response.statusCode != 200) {
      throw 'فشل في تحميل الصورة (خطأ ${response.statusCode})';
    }
    return response.bodyBytes;
  }

  Future<String> _uploadFile(Uint8List bytes, String fileName) async {
    final pathName = 'communications/pdf/$fileName';
    final bucket = _storage.bucket;
    final uploadUrl = Uri.parse(
      'https://firebasestorage.googleapis.com/v0/b/$bucket/o?name=${Uri.encodeQueryComponent(pathName)}',
    );

    final headers = <String, String>{};
    final idToken = await _auth.currentUser?.getIdToken();
    if (idToken != null) {
      headers['Authorization'] = 'Bearer $idToken';
    }
    headers['Content-Type'] = 'application/pdf';

    final postRes = await http.post(uploadUrl, headers: headers, body: bytes);
    final postBody = postRes.body;

    if (postRes.statusCode != 200) {
      throw 'فشل رفع المستند المولد: ${postRes.statusCode}';
    }
    final uploadData = jsonDecode(postBody);
    return 'https://firebasestorage.googleapis.com/v0/b/$bucket/o/${Uri.encodeComponent(pathName)}?alt=media&token=${uploadData['downloadTokens']}';
  }
}
