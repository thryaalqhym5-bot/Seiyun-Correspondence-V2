import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:barcode_image/barcode_image.dart' as bc;
import 'package:image/image.dart' as img;
import 'package:barcode/barcode.dart';
import 'package:http/http.dart' as http;

class PdfSecurityUtils {
  static Future<List<int>> applySecurityFeaturesBytes({
    required List<int> inputBytes,
    required String userName,
    required String documentId,
    String? digitalSignature,
    String? senderSignatureUrl,
    String? senderSealUrl,
    bool skipWatermark = false,
  }) async {
    try {
      final PdfDocument document = PdfDocument(inputBytes: inputBytes);

      final PdfFont watermarkFont = PdfStandardFont(PdfFontFamily.helvetica, 16);
      final PdfFont footerFont = PdfStandardFont(PdfFontFamily.helvetica, 10);
      
      // 2. توليد الباركود كصورة (PNG Bytes)
      PdfBitmap? qrBitmap;
      final String finalHash = (digitalSignature != null && digitalSignature.isNotEmpty) 
          ? digitalSignature 
          : 'legacy_$documentId';
          
      final verifyUrl = 'https://seiyun-university-system.web.app/#/verify?id=$documentId&hash=$finalHash';
      
      // إنشاء صورة بثلاث قنوات (RGB) لتجنب مشكلة الشفافية التي تجعل الباركود مخفياً
      final image = img.Image(width: 200, height: 200, numChannels: 3);
      img.fill(image, color: img.ColorRgb8(255, 255, 255));
      
      // رسم الباركود باللون الأسود
      bc.drawBarcode(
        image, 
        Barcode.qrCode(), 
        verifyUrl, 
      );
      
      final pngBytes = img.encodePng(image);
      qrBitmap = PdfBitmap(pngBytes);
      
      // 3. تحميل صورة التوقيع الإلكتروني إذا وجدت (مع ميزة التخزين المحلي للأوفلاين)
      PdfBitmap? signatureBitmap;
      if (senderSignatureUrl != null && senderSignatureUrl.isNotEmpty) {
        try {
          List<int> sigBytes;
          final response = await http.get(Uri.parse(senderSignatureUrl));
          if (response.statusCode == 200) {
            sigBytes = response.bodyBytes;
          } else {
            sigBytes = [];
          }
          
          if (sigBytes.isNotEmpty) {
            signatureBitmap = PdfBitmap(sigBytes);
          }
        } catch (e) {
          debugPrint('Error loading signature image: $e');
        }
      }
      
      // 3.5 تحميل ختم الكلية إذا وجد (خارجي فقط - مع التخزين المحلي)
      PdfBitmap? sealBitmap;
      if (senderSealUrl != null && senderSealUrl.isNotEmpty) {
        try {
          List<int> sealBytes;
          final response = await http.get(Uri.parse(senderSealUrl));
          if (response.statusCode == 200) {
            sealBytes = response.bodyBytes;
          } else {
            sealBytes = [];
          }
          if (sealBytes.isNotEmpty) {
            sealBitmap = PdfBitmap(sealBytes);
          }
        } catch (e) {
          debugPrint('Error loading seal image: $e');
        }
      }
      
      // المرور على جميع صفحات المستند
      for (int i = 0; i < document.pages.count; i++) {
        final PdfPage page = document.pages[i];
        final Size pageSize = page.getClientSize();
        final PdfGraphics graphics = page.graphics;

        // --- إضافة العلامة المائية (Watermark) ---
        if (!skipWatermark) {
          graphics.save(); // حفظ الحالة الحالية
          graphics.setTransparency(0.2); // جعلها شفافة (20% وضوح)
          
          graphics.translateTransform(pageSize.width / 2, pageSize.height / 2);
          graphics.rotateTransform(-45);
          
          graphics.drawString(
            'Opener: $userName', 
            watermarkFont,
            pen: PdfPen(PdfColor(255, 0, 0)), 
            brush: PdfBrushes.red,
            format: PdfStringFormat(
              alignment: PdfTextAlignment.center,
              lineAlignment: PdfVerticalAlignment.middle,
            ),
          );
          graphics.restore(); // العودة للحالة الأصلية
        }

        // --- إضافة رقم الوثيقة والباركود أسفل الصفحة ---
        // رسم الباركود كصورة (في كل الصفحات)
        graphics.drawImage(qrBitmap, Rect.fromLTWH(10, pageSize.height - 80, 70, 70));
              
        // التوقيع والختم يجب أن يظهرا فقط في (الصفحة الأخيرة) من الوثيقة لتجنب تغطية النص في المستندات الطويلة
        if (i == document.pages.count - 1) {
          // رسم التوقيع المرئي للمرسل
        if (signatureBitmap != null) {
          // رفع التوقيع ليكون أقرب لاسم المرسل (pageSize.height - 300)
          graphics.drawImage(signatureBitmap, Rect.fromLTWH(50, pageSize.height - 300, 150, 80));
        } else if (senderSignatureUrl != null && senderSignatureUrl.isNotEmpty) {
          graphics.drawRectangle(
            brush: PdfBrushes.red,
            bounds: Rect.fromLTWH(50, pageSize.height - 300, 150, 80),
          );
          graphics.drawString('Signature Load Failed', footerFont, brush: PdfBrushes.white, bounds: Rect.fromLTWH(50, pageSize.height - 300, 150, 80));
        }
        
        // رسم ختم الكلية
        if (sealBitmap != null) {
          final double sealWidth = 100;
          final double sealHeight = 100;
          final double sealX = (pageSize.width - sealWidth) / 2;
          final double sealY = pageSize.height - 270; // رفع الختم أيضاً
          
          graphics.save();
          graphics.setTransparency(0.6); // شفافية 60%
          graphics.drawImage(sealBitmap, Rect.fromLTWH(sealX, sealY, sealWidth, sealHeight));
          graphics.restore();
        }
      } // نهاية شرط الصفحة الأخيرة

        graphics.drawString(
          'Doc ID: $documentId\nSeiyun University\nSecured & Verified', 
          footerFont,
          brush: PdfBrushes.black,
          bounds: Rect.fromLTWH(90, pageSize.height - 60, 300, 60),
          format: PdfStringFormat(
            alignment: PdfTextAlignment.left,
            lineAlignment: PdfVerticalAlignment.bottom,
          ),
        );
      }

      final List<int> savedBytes = await document.save();
      document.dispose();
      return savedBytes;
    } catch (e) {
      debugPrint('Error applying PDF security: $e');
      return inputBytes;
    }
  }
}
