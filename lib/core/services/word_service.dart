import 'package:flutter/material.dart';
import '../../features/communications/presentation/pages/pdf_view_page.dart';

import 'package:url_launcher/url_launcher.dart';

class WordService {
  /// هذه الدالة تفتح الـ PDF وتستخدم في جميع شاشات النظام لفتح المخاطبة
  static Future<void> openCommunicationPdf(
      BuildContext context, Map<String, dynamic> data, String communicationId, String subject,
      {bool applyWatermark = true}) async {
    try {
      String? pdfUrl = data['generated_pdf_url'] as String? ?? data['generated_docx_url'] as String?;

      if (pdfUrl == null || pdfUrl.isEmpty) {
        if (data['attachments'] != null && (data['attachments'] as List).isNotEmpty) {
          pdfUrl = data['attachments'].first['url'] as String?;
        }
      }

      if (pdfUrl == null || pdfUrl.isEmpty) {
        throw 'لا يوجد مستند مرتبط بهذه المخاطبة.';
      }

      if (context.mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PdfViewPage(
              pdfUrl: pdfUrl!,
              title: subject,
              communicationId: communicationId,
              attachments: data['attachments'] as List<dynamic>?,
            ),
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
    }
  }

  /// دالة تنزيل الملف المباشر (عبر فتح الرابط)
  static Future<void> downloadCommunicationPdfToDisk(
      BuildContext context, Map<String, dynamic> data, String communicationId, String subject) async {
    try {
      String? pdfUrl = data['generated_pdf_url'] as String? ?? data['generated_docx_url'] as String?;

      if (pdfUrl == null || pdfUrl.isEmpty) {
        if (data['attachments'] != null && (data['attachments'] as List).isNotEmpty) {
          pdfUrl = data['attachments'].first['url'] as String?;
        }
      }

      if (pdfUrl != null && pdfUrl.isNotEmpty) {
        final Uri url = Uri.parse(pdfUrl);
        if (await canLaunchUrl(url)) {
          await launchUrl(url, mode: LaunchMode.externalApplication);
        } else {
          throw 'لا يمكن فتح الرابط';
        }
      } else {
        throw 'لا يوجد مستند للتنزيل';
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ في التنزيل: $e')));
      }
    }
  }
}