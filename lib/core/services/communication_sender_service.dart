import 'package:universal_io/io.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:path/path.dart' as p;
import 'pdf_generator_service.dart';
import 'notification_service.dart';
import 'archive_service.dart';
import 'routing_service.dart';

class CommunicationSenderService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final PdfGeneratorService pdfGenerator = PdfGeneratorService();
  final RoutingService routing = RoutingService();
  final ArchiveService _archiveService = ArchiveService();

  Future<String> _getCurrentUserName() async {
    final user = _auth.currentUser;
    if (user == null) return '';
    final doc = await _firestore.collection('users').doc(user.uid).get();
    final data = doc.data();
    return (data?['full_name'] ?? '').toString();
  }

  Future<void> sendCommunication({
    required String subject,
    required String bodyText,
    required String selectedType,
    required String selectedPriority,
    String? selectedTemplateId,
    required String selectedTargetId,
    required String selectedTargetName,
    required String selectedTargetDeptId,
    required String enteredPin,
    List<dynamic>? attachedFiles,
    bool isCircular = false,
    String? targetGroup,
    String? draftId,
    List<Map<String, dynamic>>? existingAttachments,
    String? parentCommId,
    String? parentRefNumber,
    String securityLevel = 'normal',
    bool isExternalOutgoing = false,
    String? overrideSenderTitle,
    String? overrideSenderDeptId,
    String? overrideSenderCollegeId,
    List<List<String>>? tableData,
    String? senderRole,
    String? targetRole,
    String? targetCollegeId,
    String? senderDeptId,
    String? senderCollegeId,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw 'لا يوجد مستخدم مسجل دخول';

    final userDoc = await _firestore.collection('users').doc(uid).get();
    final userData = userDoc.data() ?? {};

    final dbPin = userData['pin'] ?? userData['pin_code'];
    final enteredHashed = sha256.convert(utf8.encode(enteredPin)).toString();

    if (dbPin != null && dbPin.toString().trim().isNotEmpty) {
      final dbPinStr = dbPin.toString().trim();
      bool isMatch = false;
      if (dbPinStr.length == 64) {
        isMatch = (enteredHashed == dbPinStr);
      } else {
        isMatch = (enteredPin == dbPinStr);
        if (isMatch) {
          // Upgrade to hashed PIN
          await userDoc.reference.update({'pin': enteredHashed});
        }
      }

      if (!isMatch) {
        throw 'الرمز السري (PIN) غير صحيح';
      }
    } else {
      throw 'لم يتم إعداد الرمز السري لهذا الحساب';
    }

    final activeTitleForDraft =
        overrideSenderTitle ?? userData['administrative_title'] ?? 'staff';
    final isDraft = activeTitleForDraft == 'secretary';

    final commRef = draftId != null
        ? _firestore.collection('communications').doc(draftId)
        : _firestore.collection('communications').doc();
    final String rawData =
        '${commRef.id}-$subject-$bodyText-$uid-${DateTime.now().millisecondsSinceEpoch}';
    final hmacObj = Hmac(sha256, utf8.encode(enteredPin));
    final String digitalSignature = hmacObj
        .convert(utf8.encode(rawData))
        .toString();

    bool isExternalToCollege = true;
    String generatedUrl = '';
    String refNumber = '';
    String senderSealUrl = '';
    String effectiveSenderName = userData['full_name'] ?? 'موظف';
    String? signatureUrl = userData['signature_url'];
    String senderFolderId = '';

    if (isDraft && userData['manager_id'] != null) {
      try {
        final managerDoc = await _firestore
            .collection('users')
            .doc(userData['manager_id'])
            .get();
        if (managerDoc.exists) {
          effectiveSenderName =
              managerDoc.data()?['full_name'] ?? effectiveSenderName;
          signatureUrl = managerDoc.data()?['signature_url'];
        }
      } catch (e) {
        debugPrint('Error fetching manager data for draft: $e');
      }
    }

    if (!isDraft) {
      String entityId = overrideSenderDeptId ?? userData['dept_id'] ?? '';
      String entityType = 'department';
      String entityCode = 'بدون';

      final senderTitleTemp =
          overrideSenderTitle ?? userData['administrative_title'] ?? 'staff';

      if (entityId.isEmpty || senderTitleTemp == 'dean') {
        entityId = overrideSenderCollegeId ?? userData['college_id'] ?? '';
        entityType = 'college';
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

      if (entityId.isNotEmpty) {
        await _archiveService.ensureDefaultFoldersExist(
          entityId: entityId,
          entityType: entityType,
        );
      }

      final outgoingQuery = await _firestore
          .collection('archive_folders')
          .where('entity_id', isEqualTo: entityId)
          .where('folder_type', isEqualTo: 'outgoing')
          .limit(1)
          .get();

      if (outgoingQuery.docs.isNotEmpty) {
        senderFolderId = outgoingQuery.docs.first.id;
        final senderTitle =
            overrideSenderTitle ?? userData['administrative_title'] ?? 'staff';
        final senderCollegeId =
            overrideSenderCollegeId ?? userData['college_id'] ?? '';

        String receiverCollegeId = '';
        if (selectedTargetId.startsWith('ROLE:')) {
          final parts = selectedTargetId.split(':');
          if (parts.length > 3) {
            receiverCollegeId = parts[3];
          }
        } else {
          final targetUserDoc = await _firestore
              .collection('users')
              .doc(selectedTargetId)
              .get();
          if (targetUserDoc.exists) {
            receiverCollegeId = targetUserDoc.data()?['college_id'] ?? '';
          }
        }

        isExternalToCollege = senderCollegeId != receiverCollegeId;

        // 1. استدعاء قالب الوورد من إدارة القوالب
        String senderTemplateUrl = '';
        if (selectedTemplateId != null && selectedTemplateId.isNotEmpty) {
          final templateDoc = await _firestore
              .collection('templates')
              .doc(selectedTemplateId)
              .get();
          if (templateDoc.exists) {
            senderTemplateUrl = templateDoc.data()?['docx_path'] ?? '';
          }
        }

        // 2. الختم يُجلب فقط إذا كانت المراسلة خارجية (من الكلية)
        if (isExternalToCollege && senderCollegeId.isNotEmpty) {
          final senderColDoc = await _firestore
              .collection('colleges')
              .doc(senderCollegeId)
              .get();
          if (senderColDoc.exists) {
            senderSealUrl = senderColDoc.data()?['seal_url'] ?? '';
          }
        }

        // 3. المرجع يُولد فقط للمراسلات الخارجية (لعميد الكلية أو رئيس الجامعة)
        if (isExternalToCollege &&
            (senderTitle == 'dean' || senderTitle == 'university_president')) {
          refNumber = await _archiveService.generateReferenceNumber(
            folderId: senderFolderId,
            entityCode: entityCode,
          );
        }

        if (senderTemplateUrl.isEmpty) {
          throw 'تعذر العثور على قالب المخاطبة. الرجاء التأكد من إضافة قوالب في صفحة (إدارة القوالب).';
        }

        try {
          // استدعاء الدالة السحابية لتوليد الـ PDF
          final functions = FirebaseFunctions.instance;
          final callable = functions.httpsCallable('generateCorrespondencePDF');

          final result = await callable.call({
            'templateUrl': senderTemplateUrl,
            'commId': commRef.id,
            'docData': {
              'ref_number': refNumber,
              'date': DateTime.now().toString().split(' ')[0],
              'subject': subject,
              'body': bodyText,
              'tableData': tableData,
              'recipient': selectedTargetName,
              'sender_name': effectiveSenderName,
              'sender_role':
                  senderRole ?? userData['administrative_title'] ?? '',
              'sender_signature_url': signatureUrl ?? '',
              'sender_seal_url': senderSealUrl,
              'digital_signature': digitalSignature,
            },
          });

          if (result.data['success'] == true) {
            generatedUrl = result.data['pdfUrl'];
          } else {
            throw 'فشل في الحصول على رابط الملف من السيرفر.';
          }
        } catch (e) {
          debugPrint('Cloud Function Error: $e');
          throw 'فشل توليد الخطاب عبر السيرفر. ربما انتهت باقة التحويل السحابي (CloudConvert) المجانية.';
        }
      }
    }

    String receiverEntityId = selectedTargetDeptId;
    String receiverEntityType = 'department';

    if (receiverEntityId.isEmpty || receiverEntityId == 'group') {
      try {
        final targetUserDoc = await _firestore
            .collection('users')
            .doc(selectedTargetId)
            .get();
        if (targetUserDoc.exists) {
          receiverEntityId = targetUserDoc.data()?['college_id'] ?? '';
          receiverEntityType = 'college';
        }
      } catch (e) {
        debugPrint('Error fetching target user college: $e');
      }
    }

    if (receiverEntityId.isEmpty) {
      try {
        final allowedQuery = await _firestore
            .collection('allowed_users')
            .where('dept_ids', arrayContains: selectedTargetDeptId)
            .limit(1)
            .get();
        if (allowedQuery.docs.isNotEmpty) {
        } else {
          final emailQuery = await _firestore
              .collection('allowed_users')
              .doc(selectedTargetId)
              .get();
          if (emailQuery.exists) {
            receiverEntityId = emailQuery.data()?['college_id'] ?? '';
            receiverEntityType = 'college';
          }
        }
      } catch (e) {
        debugPrint('Error fetching from allowed_users: $e');
      }
    }

    String? receiverFolderId;
    if (receiverEntityId.isNotEmpty && receiverEntityId != 'group') {
      await _archiveService.ensureDefaultFoldersExist(
        entityId: receiverEntityId,
        entityType: receiverEntityType,
      );
      receiverFolderId = await _archiveService.getIncomingFolderId(
        receiverEntityId,
      );
    }

    final batch = _firestore.batch();

    List<Map<String, dynamic>> uploadedAttachments = existingAttachments != null
        ? List.from(existingAttachments)
        : [];
    if (attachedFiles != null && attachedFiles.isNotEmpty) {
      for (var file in attachedFiles) {
        // file is assumed to be PlatformFile
        final String origName = file.name;
        final String safeName =
            '${DateTime.now().millisecondsSinceEpoch}_$origName';
        final attPath = 'communications/attachments/${commRef.id}/$safeName';

        final attRef = _storage.ref().child(attPath);

        String contentType = 'application/octet-stream';
        final ext = origName.contains('.')
            ? '.${origName.split('.').last.toLowerCase()}'
            : '';
        if (ext == '.pdf') {
          contentType = 'application/pdf';
        } else if (ext == '.jpg' || ext == '.jpeg') {
          contentType = 'image/jpeg';
        } else if (ext == '.png') {
          contentType = 'image/png';
        } else if (ext == '.doc') {
          contentType = 'application/msword';
        } else if (ext == '.docx') {
          contentType =
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
        } else if (ext == '.xls') {
          contentType = 'application/vnd.ms-excel';
        } else if (ext == '.xlsx') {
          contentType =
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
        }

        final metadata = SettableMetadata(contentType: contentType);
        if (file.bytes != null) {
          await attRef.putData(file.bytes!, metadata);
        } else if (file.path != null) {
          await attRef.putFile(File(file.path!), metadata);
        } else {
          continue; // Cannot upload if neither bytes nor path exists
        }

        final downloadUrl = await attRef.getDownloadURL();

        uploadedAttachments.add({
          'name': origName,
          'url': downloadUrl,
          'size': file.size,
          'extension': ext.replaceAll('.', ''),
        });
      }
    }

    // Digital signature already calculated at the top

    String actualRcvId = selectedTargetId;
    String actualStatus = 'sent';

    if (securityLevel == 'top_secret' ||
        selectedPriority == 'highly_confidential') {
      actualRcvId = selectedTargetId;
      actualStatus = 'sent';
    } else {
      final routingResult = await routing.resolveRecipient(
        senderId: uid,
        selectedTargetId: selectedTargetId,
        securityLevel: securityLevel,
      );
      actualRcvId = routingResult.actualRecipientId;
      actualStatus = routingResult.status;
    }

    if (isExternalOutgoing) {
      actualStatus = 'ready_for_dispatch';
      actualRcvId = 'external_entity';
    }

    final Map<String, dynamic> commData = {
      'comm_id': commRef.id,
      'type': selectedType,
      'subject': subject,
      'body': bodyText,
      'body_text': bodyText,
      'sender_id': uid,
      'sender_name': effectiveSenderName,
      'sender_dept_id': overrideSenderDeptId ?? userData['dept_id'] ?? '',
      'sender_title':
          overrideSenderTitle ?? userData['administrative_title'] ?? 'staff',
      'sender_college_id':
          overrideSenderCollegeId ?? userData['college_id'] ?? '',
      'target_id': selectedTargetId,
      'target_name': selectedTargetName,
      'current_rcv_id': actualRcvId,
      'target_dept_id': selectedTargetDeptId,
      'current_dept_id': selectedTargetDeptId,
      'sender_role':
          senderRole ??
          overrideSenderTitle ??
          userData['administrative_title'] ??
          'staff',
      'target_role': targetRole,
      'target_college_id': targetCollegeId,
      'is_circular': isCircular,
      'status': actualStatus,
      'priority': selectedPriority,
      'template_id': selectedTemplateId,
      'generated_pdf_url': generatedUrl,
      'reference_number': refNumber,
      'sender_archive_folder_id': senderFolderId,
      'archive_folder_ids': [
        if (senderFolderId.isNotEmpty) senderFolderId,
        ?receiverFolderId,
      ],
      'digital_signature': digitalSignature,
      'security_level': securityLevel,
      'sender_seal_url': senderSealUrl,
      'is_external_outgoing': isExternalOutgoing,
      if (draftId == null) 'created_at': FieldValue.serverTimestamp(),
      'sent_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
    };

    if (targetGroup != null) commData['target_group'] = targetGroup;
    if (receiverFolderId != null) {
      commData['receiver_archive_folder_id'] = receiverFolderId;
    }
    if (signatureUrl != null) commData['sender_signature_url'] = signatureUrl;
    if (parentCommId != null) commData['parent_comm_id'] = parentCommId;
    if (parentRefNumber != null) {
      commData['parent_ref_number'] = parentRefNumber;
    }
    if (uploadedAttachments.isNotEmpty) {
      commData['attachments'] = uploadedAttachments;
    }
    if (tableData != null) commData['table_data'] = jsonEncode(tableData);

    if (draftId != null) {
      batch.set(commRef, commData, SetOptions(merge: true));
    } else {
      batch.set(commRef, commData);
    }

    String trackingFromName = userData['full_name'] ?? 'مجهول';
    if (isDraft && trackingFromName != effectiveSenderName) {
      trackingFromName = "$trackingFromName (نيابة عن $effectiveSenderName)";
    }

    final trackingRef = commRef.collection('tracking').doc();
    batch.set(trackingRef, {
      'action': 'send',
      'from_id': uid,
      'from_name': trackingFromName,
      'to_id': selectedTargetId,
      'to_name': selectedTargetName,
      'from_status': 'new',
      'to_status': 'sent',
      'timestamp': FieldValue.serverTimestamp(),
      'comment': 'تم إنشاء وإرسال المخاطبة عبر النظام',
      'verification_method': 'pin',
    });

    await batch.commit();

    if (!isCircular &&
        actualRcvId.isNotEmpty &&
        actualRcvId != 'external_entity') {
      String notifTitle = 'رسالة واردة جديدة';
      String notifBody =
          'وصلتك رسالة جديدة من $effectiveSenderName بعنوان: $subject';

      if (actualStatus == 'pending' || actualStatus == 'pending_approval') {
        notifTitle = 'مسودة مجهزة للاعتماد';
        notifBody =
            'قام $effectiveSenderName بتجهيز مسودة ( $subject ) وهي بانتظار اعتمادك.';
      } else if (selectedType == 'draft_request') {
        notifTitle = 'طلب صياغة خطاب';
        notifBody = 'طلب منك $effectiveSenderName صياغة خطاب بعنوان: $subject';
      }

      await NotificationService().sendNotification(
        targetUserId: actualRcvId,
        title: notifTitle,
        body: notifBody,
        type:
            (securityLevel == 'top_secret' ||
                selectedPriority == 'highly_confidential')
            ? 'urgent'
            : 'new_message',
        relatedDocId: commRef.id,
      );

      // إرسال الإشعار للسكرتير أيضاً إذا وجد (ليكون الصندوق متزامناً)
      final secQuery = await _firestore
          .collection('users')
          .where('administrative_title', isEqualTo: 'secretary')
          .where('manager_id', isEqualTo: actualRcvId)
          .limit(1)
          .get();

      if (secQuery.docs.isNotEmpty) {
        await NotificationService().sendNotification(
          targetUserId: secQuery.docs.first.id,
          title: notifTitle,
          body: notifBody,
          type:
              (securityLevel == 'top_secret' ||
                  selectedPriority == 'highly_confidential')
              ? 'urgent'
              : 'new_message',
          relatedDocId: commRef.id,
        );
      }
    }
  }

  Future<void> updateCommunication({
    required String commId,
    required String subject,
    required String bodyText,
    required String selectedType,
    required String selectedPriority,
    String? selectedTemplateId,
    required String selectedTargetId,
    required String selectedTargetName,
    required String selectedTargetDeptId,
    required bool isCircular,
    required String? selectedTargetGroup,
    List<File> attachments = const [],
    List<Map<String, dynamic>> existingAttachments = const [],
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw Exception('غير مسجل الدخول. يرجى تسجيل الدخول مرة أخرى.');
    }
    final currentUserName = await _getCurrentUserName();

    final ref = _firestore.collection('communications').doc(commId);
    final docSnap = await ref.get();
    if (!docSnap.exists) throw Exception('المراسلة غير موجودة');

    final docData = docSnap.data()!;
    if (docData['sender_id'] != user.uid) {
      throw Exception(
        'غير مصرح لك بتعديل هذه المراسلة. أنت لست مرسلها الأصلي.',
      );
    }

    final currentStatus = docData['status'];
    if (currentStatus != 'returned_for_edit' && currentStatus != 'draft') {
      throw Exception('لا يمكن تعديل هذه المراسلة حالياً.');
    }

    final routingResult = await routing.resolveRecipient(
      senderId: user.uid,
      selectedTargetId: selectedTargetId,
      securityLevel: docData['security_level'],
    );

    List<Map<String, dynamic>> updatedAttachments = List.from(
      existingAttachments,
    );
    if (attachments.isNotEmpty) {
      for (var file in attachments) {
        final String origName = p.basename(file.path);
        final String safeName =
            '${DateTime.now().millisecondsSinceEpoch}_$origName';
        final attPath = 'communications/attachments/$commId/$safeName';

        final attRef = _storage.ref().child(attPath);

        String contentType = 'application/octet-stream';
        final ext = p.extension(file.path).toLowerCase();
        if (ext == '.pdf') {
          contentType = 'application/pdf';
        } else if (ext == '.jpg' || ext == '.jpeg')
          contentType = 'image/jpeg';
        else if (ext == '.png')
          contentType = 'image/png';
        else if (ext == '.doc')
          contentType = 'application/msword';
        else if (ext == '.docx')
          contentType =
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
        else if (ext == '.xls')
          contentType = 'application/vnd.ms-excel';
        else if (ext == '.xlsx')
          contentType =
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

        final metadata = SettableMetadata(contentType: contentType);
        await attRef.putFile(file, metadata);
        final downloadUrl = await attRef.getDownloadURL();

        updatedAttachments.add({
          'name': origName,
          'url': downloadUrl,
          'size': await file.length(),
          'extension': p.extension(file.path).replaceAll('.', ''),
        });
      }
    }

    await ref.update({
      'subject': subject,
      'body_text': bodyText,
      'body': bodyText,
      'type': selectedType,
      'priority': selectedPriority,
      'template_id': selectedTemplateId,
      'target_id': selectedTargetId,
      'target_name': selectedTargetName,
      'target_dept_id': selectedTargetDeptId,
      'current_dept_id': selectedTargetDeptId,
      'is_circular': isCircular,
      'target_group': selectedTargetGroup,
      'status': routingResult.status,
      'current_rcv_id': routingResult.actualRecipientId,
      'updated_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
      'attachments': updatedAttachments,
    });

    await ref.collection('tracking').add({
      'action': 'edit_and_resubmit',
      'from_id': user.uid,
      'from_name': currentUserName,
      'to_id': routingResult.actualRecipientId,
      'to_name':
          selectedTargetName, // Name might differ, but acceptable for tracking
      'from_status': currentStatus,
      'to_status': routingResult.status,
      'timestamp': FieldValue.serverTimestamp(),
      'comment': 'تم تعديل المراسلة وإعادة إرسالها',
    });
  }
}
