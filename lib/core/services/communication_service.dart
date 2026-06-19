import 'package:universal_io/io.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'archive_service.dart';
import 'pdf_generator_service.dart';
import 'routing_service.dart';
import 'communication_actions_service.dart';
import 'notification_service.dart';
import 'delegation_service.dart';
import 'wall_reminder_service.dart';
import 'communication_sender_service.dart';
import 'communication_approver_service.dart';

class CommunicationService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final ArchiveService _archiveService = ArchiveService();

  final PdfGeneratorService pdfGenerator = PdfGeneratorService();
  final RoutingService routing = RoutingService();
  final CommunicationActionsService actions = CommunicationActionsService();
  final WallReminderService reminders = WallReminderService();

  Future<List<Map<String, dynamic>>> fetchAllowedTargets() =>
      routing.fetchStructuredTargets();

  Future<void> markAsReadIfNeeded(String commId) =>
      actions.markAsReadIfNeeded(commId);
  Future<void> rejectCommunication(String commId, String reason) =>
      actions.rejectCommunication(commId, reason);
  Future<void> acknowledgeCircularRead(String commId) =>
      actions.acknowledgeCircularRead(commId);
  Future<void> archiveCommunication(String commId) =>
      actions.archiveCommunication(commId);

  Future<void> markExternalAsReviewed(String commId) =>
      actions.markExternalAsReviewed(commId);
  Future<void> forwardExternalCommunication(
    String commId,
    String targetUserId,
    String targetName,
    String targetDeptId,
    String comment,
  ) => actions.forwardExternalCommunication(
    commId,
    targetUserId,
    targetName,
    targetDeptId,
    comment,
  );
  Future<void> circulateExternalCommunication(
    String commId,
    String targetGroup,
    String comment,
  ) => actions.circulateExternalCommunication(commId, targetGroup, comment);
  Future<void> acknowledgeExternalCommunication(String commId) =>
      actions.acknowledgeExternalCommunication(commId);
  Future<void> forwardCommunication(
    String commId,
    String targetUserId,
    String targetName,
    String targetDeptId,
    String comment,
  ) => actions.forwardCommunication(
    commId,
    targetUserId,
    targetName,
    targetDeptId,
    comment,
  );
  Future<void> replyToCommunication(String commId, String replyText) =>
      actions.replyToCommunication(commId, replyText);
  Future<void> returnDraftToSecretary(String commId, String managerNotes) =>
      actions.returnDraftToSecretary(commId, managerNotes);

  Future<void> requestDraftFromSecretary(
    String subject,
    String instructions, {
    String? overrideSenderTitle,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw 'غير مسجل الدخول';

    final userDoc = await _firestore.collection('users').doc(uid).get();
    final userData = userDoc.data() ?? {};
    final myTitle =
        overrideSenderTitle ?? userData['administrative_title'] ?? 'staff';

    final deanRoles = [
      'dean',
      'deputy_dean',
      'center_director',
      'admin_director',
      'university_president',
      'university_vp',
      'general_secretary',
    ];
    if (!deanRoles.contains(myTitle)) {
      throw 'ليس لديك الصلاحية لطلب صياغة خطاب. هذه الخاصية متاحة للمدراء فقط.';
    }

    final myName = userData['full_name'] ?? 'مجهول';

    final secQuery = await _firestore
        .collection('users')
        .where('manager_id', isEqualTo: uid)
        .where(
          'administrative_title',
          whereIn: ['secretary', 'executive_secretary'],
        )
        .limit(1)
        .get();

    if (secQuery.docs.isEmpty) {
      throw 'لم يتم العثور على سكرتير مرتبط بحسابك لإرسال الطلب إليه.';
    }

    final secId = secQuery.docs.first.id;
    final secName = secQuery.docs.first.data()['full_name'] ?? 'سكرتير';

    final docRef = _firestore.collection('communications').doc();
    await docRef.set({
      'id': docRef.id,
      'sender_id': uid,
      'sender_name': myName,
      'sender_title': myTitle,
      'target_id': secId,
      'target_name': secName,
      'current_rcv_id': secId,
      'subject': subject,
      'body_text': instructions,
      'status': 'draft_requested',
      'type': 'draft_request',
      'priority': 'normal',
      'security_level': 'normal',
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
      'history': [
        {
          'action': 'draft_requested',
          'actor_id': uid,
          'actor_name': myName,
          'timestamp': DateTime.now().toIso8601String(),
          'notes': 'طلب صياغة خطاب: $instructions',
        },
      ],
    });

    // ✅ إرسال تنبيه للسكرتير بطلب مسودة
    await NotificationService().sendNotification(
      targetUserId: secId,
      title: 'طلب صياغة خطاب',
      body: 'طلب منك $myName صياغة خطاب بموضوع: $subject',
      type: 'draft_request',
      relatedDocId: docRef.id,
    );
  }

  Future<void> addWallReminder(
    String commId,
    String commTitle,
    String noteText,
  ) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('المستخدم غير مسجل الدخول');

    await _firestore.collection('user_reminders').add({
      'user_id': user.uid,
      'communication_id': commId,
      'communication_title': commTitle,
      'note_text': noteText,
      'is_done': false,
      'created_at': FieldValue.serverTimestamp(),
    });
  }

  Stream<QuerySnapshot> getUserRemindersStream() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    // إزالة orderBy لتجنب الحاجة إلى إنشاء Composite Index في فايربيس
    // سيتم الترتيب لاحقاً في الواجهة إذا لزم الأمر، أو الاعتماد على جلب الوثائق بدون ترتيب
    return _firestore
        .collection('user_reminders')
        .where('user_id', isEqualTo: user.uid)
        .where('is_done', isEqualTo: false)
        .snapshots();
  }

  Future<void> deleteWallReminder(String reminderId) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('المستخدم غير مسجل الدخول');

    final doc = await _firestore
        .collection('user_reminders')
        .doc(reminderId)
        .get();
    if (!doc.exists) throw Exception('التذكير غير موجود');
    if (doc.data()?['user_id'] != user.uid) {
      throw Exception('ليس لديك صلاحية لحذف هذا التذكير');
    }

    await _firestore.collection('user_reminders').doc(reminderId).update({
      'is_done': true,
    });
  }

  final CommunicationSenderService sender = CommunicationSenderService();
  final CommunicationApproverService approver = CommunicationApproverService();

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
  }) => sender.sendCommunication(
    subject: subject,
    bodyText: bodyText,
    selectedType: selectedType,
    selectedPriority: selectedPriority,
    selectedTemplateId: selectedTemplateId,
    selectedTargetId: selectedTargetId,
    selectedTargetName: selectedTargetName,
    selectedTargetDeptId: selectedTargetDeptId,
    enteredPin: enteredPin,
    attachedFiles: attachedFiles,
    isCircular: isCircular,
    targetGroup: targetGroup,
    draftId: draftId,
    existingAttachments: existingAttachments,
    parentCommId: parentCommId,
    parentRefNumber: parentRefNumber,
    securityLevel: securityLevel,
    isExternalOutgoing: isExternalOutgoing,
    overrideSenderTitle: overrideSenderTitle,
    overrideSenderDeptId: overrideSenderDeptId,
    overrideSenderCollegeId: overrideSenderCollegeId,
    tableData: tableData,
    senderRole: senderRole,
    targetRole: targetRole,
    targetCollegeId: targetCollegeId,
    senderDeptId: senderDeptId,
    senderCollegeId: senderCollegeId,
  );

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
  }) => sender.updateCommunication(
    commId: commId,
    subject: subject,
    bodyText: bodyText,
    selectedType: selectedType,
    selectedPriority: selectedPriority,
    selectedTemplateId: selectedTemplateId,
    selectedTargetId: selectedTargetId,
    selectedTargetName: selectedTargetName,
    selectedTargetDeptId: selectedTargetDeptId,
    isCircular: isCircular,
    selectedTargetGroup: selectedTargetGroup,
    attachments: attachments,
    existingAttachments: existingAttachments,
  );

  Future<void> approveCommunication(String commId) => approver.approveCommunication(commId);
}
