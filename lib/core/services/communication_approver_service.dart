import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'archive_service.dart';
import 'package:flutter/foundation.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'dart:convert';
import 'notification_service.dart';
import 'delegation_service.dart';

class CommunicationApproverService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final ArchiveService _archiveService = ArchiveService();

  Future<String> _getCurrentUserName() async {
    final user = _auth.currentUser;
    if (user == null) return '';
    final doc = await _firestore.collection('users').doc(user.uid).get();
    final data = doc.data();
    return (data?['full_name'] ?? '').toString();
  }

  Future<void> approveCommunication(String commId) async {
    final user = _auth.currentUser;
    if (user == null) throw 'غير مسجل الدخول. يرجى تسجيل الدخول مرة أخرى.';
    final currentUserName = await _getCurrentUserName();
    final ref = _firestore.collection('communications').doc(commId);

    final doc = await ref.get();
    if (!doc.exists) throw 'المخاطبة غير موجودة';
    final data = doc.data() as Map<String, dynamic>;
    final oldStatus = (data['status'] ?? '').toString();

    final oboContext = await DelegationService().getOnBehalfOfContext(
      data,
      user.uid,
    );

    if (oldStatus != 'pending_approval') {
      throw 'هذه المخاطبة تم اعتمادها مسبقاً أو أن حالتها لا تسمح بالاعتماد.';
    }

    if (data['current_rcv_id'] != user.uid && data['sender_id'] != user.uid) {
      throw 'غير مصرح لك باعتماد هذه المخاطبة.';
    }

    final userDoc = await _firestore.collection('users').doc(user.uid).get();
    final userDocData = userDoc.data() ?? {};

    final allowedTitles = [
      'dean',
      'vice_dean',
      'vice_dean_student',
      'vice_dean_academic',
      'vice_dean_postgraduate',
      'center_director',
      'vice_director',
      'general_director',
      'head_of_department',
      'university_president',
      'university_vp',
      'general_secretary',
    ];
    if (!allowedTitles.contains(userDocData['administrative_title'])) {
      throw 'غير مصرح لرتبتك الإدارية باعتماد المراسلات.';
    }

    final isCircular = data['is_circular'] == true;

    if (oldStatus == 'pending_approval') {
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      final userDocData = userDoc.data() ?? {};

      final templateId = data['template_id'];
      String senderFolderId = '';
      String refNumber = '';
      String senderSealUrl = '';
      String? signatureUrl;

      bool isExternalToCollege = true;
      String entityId = data['sender_dept_id']?.toString() ?? '';
      if (entityId.isEmpty) entityId = userDocData['dept_id'] ?? '';
      String entityCode = 'بدون';
      final senderTitleTemp =
          data['sender_role']?.toString() ??
          data['sender_title']?.toString() ??
          userDocData['administrative_title'] ??
          'staff';

      if (entityId.isEmpty ||
          [
            'dean',
            'university_president',
            'center_director',
            'general_director',
          ].contains(senderTitleTemp)) {
        entityId = data['sender_college_id']?.toString() ?? '';
        if (entityId.isEmpty) entityId = userDocData['college_id'] ?? '';
        if (entityId.isNotEmpty) {
          final colDoc = await _firestore
              .collection('colleges')
              .doc(entityId)
              .get();
          final rawCollegeCode = colDoc.data()?['entity_code'] ?? '';
          entityCode = 'ك $rawCollegeCode'.trim();
        }
      } else {
        final deptDoc = await _firestore
            .collection('departments')
            .doc(entityId)
            .get();
        entityCode = deptDoc.data()?['dept_code'] ?? 'ق';
      }

      try {
        final outgoingQuery = await _firestore
            .collection('archive_folders')
            .where('entity_id', isEqualTo: entityId)
            .where('folder_type', isEqualTo: 'outgoing')
            .limit(1)
            .get();

        if (outgoingQuery.docs.isNotEmpty) {
          senderFolderId = outgoingQuery.docs.first.id;
          String senderCollegeId = data['sender_college_id']?.toString() ?? '';
          if (senderCollegeId.isEmpty) {
            senderCollegeId = userDocData['college_id'] ?? '';
          }
          String receiverCollegeId = '';
          final targetId = data['target_id']?.toString() ?? '';
          if (targetId.startsWith('ROLE:')) {
            final parts = targetId.split(':');
            if (parts.length > 3) {
              receiverCollegeId = parts[3];
            }
          } else {
            final targetUserDoc = await _firestore
                .collection('users')
                .doc(targetId)
                .get();
            if (targetUserDoc.exists) {
              receiverCollegeId = targetUserDoc.data()?['college_id'] ?? '';
            }
          }
          isExternalToCollege = senderCollegeId != receiverCollegeId;

          if (senderCollegeId.isNotEmpty) {
            final senderColDoc = await _firestore
                .collection('colleges')
                .doc(senderCollegeId)
                .get();
            if (senderColDoc.exists) {
              if (isExternalToCollege) {
                senderSealUrl = senderColDoc.data()?['seal_url'] ?? '';
              }
            }
          }

          if (isExternalToCollege) {
            refNumber = await _archiveService.generateReferenceNumber(
              folderId: senderFolderId,
              entityCode: entityCode,
            );
          }
        }
      } catch (e) {
        debugPrint('Error getting folder or generating ref: $e');
      }

      signatureUrl = userDocData['signature_url'];

      List<List<String>>? parsedTableData;
      if (data['table_data'] != null) {
        final raw = data['table_data'];
        final list = raw is String ? jsonDecode(raw) as List : raw as List;
        parsedTableData = list
            .map((row) => (row as List).map((e) => e.toString()).toList())
            .toList();
      }

      try {
        String senderTemplateUrl = '';
        if (templateId != null && templateId.toString().isNotEmpty) {
          final templateDoc = await _firestore
              .collection('templates')
              .doc(templateId.toString())
              .get();
          if (templateDoc.exists) {
            senderTemplateUrl = templateDoc.data()?['docx_path'] ?? '';
          }
        }

        if (senderTemplateUrl.isEmpty) {
          throw 'تعذر العثور على قالب المخاطبة.';
        }

        final functions = FirebaseFunctions.instance;
        final callable = functions.httpsCallable('generateCorrespondencePDF');

        final result = await callable.call({
          'templateUrl': senderTemplateUrl,
          'commId': commId,
          'docData': {
            'ref_number': refNumber,
            'date': DateTime.now().toString().split(' ')[0],
            'subject': data['subject'] ?? '',
            'body': data['body_text'] ?? data['body'] ?? '',
            'tableData': parsedTableData,
            'recipient': data['target_name'] ?? '',
            'sender_name': userDocData['full_name'] ?? '',
            'sender_role': userDocData['administrative_title'] ?? '',
            'sender_signature_url': userDocData['signature_url'] ?? '',
            'sender_seal_url': senderSealUrl,
            'digital_signature': data['digital_signature'] ?? '',
          },
        });

        if (result.data['success'] == true) {
          await ref.update({'generated_pdf_url': result.data['pdfUrl']});
        }
      } catch (e) {
        debugPrint('Error generating pdf during approval: $e');
        throw 'فشل توليد الخطاب عبر السيرفر أثناء الاعتماد. يرجى مراجعة الرصيد المجاني.';
      }

      final newStatus = isCircular ? 'published' : 'sent';

      await ref.update({
        'status': newStatus,
        'reference_number': refNumber,
        if (senderFolderId.isNotEmpty)
          'sender_archive_folder_id': senderFolderId,
        if (senderFolderId.isNotEmpty)
          'archive_folder_ids': FieldValue.arrayUnion([senderFolderId]),
        if (senderSealUrl.isNotEmpty) 'sender_seal_url': senderSealUrl,
        if (signatureUrl != null && signatureUrl.isNotEmpty)
          'sender_signature_url': signatureUrl,
        'sender_name': userDocData['full_name'],
        'sender_id': user.uid,
        'sender_title': userDocData['administrative_title'],
        if (!isCircular) 'current_rcv_id': data['target_id'],
        'is_approved': true,
        'approved_at': FieldValue.serverTimestamp(),
        if (isCircular) 'published_at': FieldValue.serverTimestamp(),
        'last_action_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      });

      await ref.collection('tracking').add({
        'action': isCircular ? 'publish' : 'approve_and_send',
        'from_id': user.uid,
        'from_name': currentUserName,
        'to_id': isCircular ? 'all' : data['target_id'],
        'to_name': isCircular ? 'المجموعة المستهدفة' : data['target_name'],
        'from_status': oldStatus,
        'to_status': newStatus,
        'comment': isCircular
            ? 'تم اعتماد ونشر التعميم'
            : 'تم اعتماد المخاطبة من قبل المدير وإرسالها للجهة المعنية',
        'timestamp': FieldValue.serverTimestamp(),
        if (oboContext != null) 'on_behalf_of_id': oboContext['id'],
        if (oboContext != null) 'on_behalf_of_name': oboContext['name'],
      });

      // ✅ إرسال تنبيه بتم الاعتماد للمرسل الأصلي للمسودة
      if (data['sender_id'] != null && data['sender_id'] != user.uid) {
        await NotificationService().sendNotification(
          targetUserId: data['sender_id'],
          title: 'تم الاعتماد',
          body:
              'تم اعتماد وإرسال المسودة التي قمت بصياغتها (موضوع: ${data['subject']})',
          type: 'approved',
          relatedDocId: commId,
        );
      }
      return;
    }

    final newStatus = isCircular ? 'published' : 'archived';
    final actionComment = isCircular
        ? 'تم اعتماد ونشر التعميم'
        : 'تم اعتماد وأرشفة المخاطبة رسميا';

    await ref.update({
      'status': newStatus,
      'is_approved': true,
      'approved_at': FieldValue.serverTimestamp(),
      if (!isCircular) 'archived_at': FieldValue.serverTimestamp(),
      if (!isCircular) 'archived_by_name': currentUserName,
      if (isCircular) 'published_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    });

    await ref.collection('tracking').add({
      'action': isCircular ? 'publish' : 'approve',
      'from_id': user.uid,
      'from_name': currentUserName,
      'to_id': isCircular ? 'all' : data['sender_id'],
      'to_name': isCircular ? 'المجموعة المستهدفة' : data['sender_name'],
      'from_status': oldStatus,
      'to_status': newStatus,
      'comment': actionComment,
      'timestamp': FieldValue.serverTimestamp(),
      if (oboContext != null) 'on_behalf_of_id': oboContext['id'],
      if (oboContext != null) 'on_behalf_of_name': oboContext['name'],
    });

    // ✅ إرسال تنبيه بتم الاعتماد للمرسل الأصلي للمسودة
    if (data['sender_id'] != null && data['sender_id'] != user.uid) {
      await NotificationService().sendNotification(
        targetUserId: data['sender_id'],
        title: 'تم الاعتماد',
        body:
            'تم اعتماد وأرشفة المسودة التي قمت بصياغتها (موضوع: ${data['subject']})',
        type: 'approved',
        relatedDocId: commId,
      );
    }
  }
}
