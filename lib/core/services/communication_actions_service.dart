import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'routing_service.dart';
import 'notification_service.dart';
import 'archive_service.dart';
import 'delegation_service.dart';

/// =====================================================
/// CommunicationActionsService — إجراءات المراسلات
/// =====================================================
/// مسؤول عن جميع العمليات التي تتم على مراسلة موجودة:
/// الإحالة، الرفض، الأرشفة، الرد، إعادة المسودة، إلخ.
///
/// كل إجراء يقوم بـ 3 أشياء:
///  1. التحقق من هوية المستخدم الحالي
///  2. تحديث حالة المراسلة + الحقول المطلوبة
///  3. تسجيل الإجراء في سجل التتبع (tracking subcollection)
/// =====================================================
class CommunicationActionsService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final RoutingService _routing = RoutingService();
  final ArchiveService _archiveService = ArchiveService();

  // =====================================================
  // المساعدات الداخلية (Private Helpers)
  // =====================================================

  /// يجلب المستخدم الحالي أو يرمي استثناء واضح
  User _requireCurrentUser() {
    final user = _auth.currentUser;
    if (user == null) {
      throw Exception('غير مسجل الدخول. يرجى تسجيل الدخول مرة أخرى.');
    }
    return user;
  }

  /// يجلب اسم المستخدم الحالي من قاعدة البيانات
  Future<String> _getCurrentUserName(String uid) async {
    try {
      final doc = await _firestore.collection('users').doc(uid).get();
      return (doc.data()?['full_name'] ?? 'مستخدم').toString();
    } catch (e) {
      debugPrint('خطأ في جلب اسم المستخدم: $e');
      return 'مستخدم';
    }
  }

  /// التحقق من أن المستخدم الحالي هو المستلم الفعلي أو مفوض له
  Future<void> _requireCurrentRecipient(String commId, String uid) async {
    final doc = await _firestore.collection('communications').doc(commId).get();
    if (!doc.exists) throw Exception('المراسلة غير موجودة');
    
    final currentRcvId = doc.data()?['current_rcv_id'] as String?;
    if (currentRcvId != uid) {
      // السماح في حال كانت المراسلة تعميماً (is_circular == true)
      final isCircular = doc.data()?['is_circular'] == true;
      if (!isCircular) {
        throw Exception('غير مصرح لك باتخاذ إجراء على هذه المراسلة. لست المستلم الحالي.');
      }
    }
  }

  /// يسجل إجراء في سجل التتبع (Tracking Subcollection)
  Future<void> _addTrackingEntry({
    required String commId,
    required String action,
    required String fromId,
    required String fromName,
    required String toId,
    required String toName,
    required String fromStatus,
    required String toStatus,
    required String comment,
    String? onBehalfOfId,
    String? onBehalfOfName,
  }) async {
    final Map<String, dynamic> data = {
      'action': action,
      'from_id': fromId,
      'from_name': fromName,
      'to_id': toId,
      'to_name': toName,
      'from_status': fromStatus,
      'to_status': toStatus,
      'comment': comment,
      'timestamp': FieldValue.serverTimestamp(),
    };

    if (onBehalfOfId != null && onBehalfOfName != null) {
      data['on_behalf_of_id'] = onBehalfOfId;
      data['on_behalf_of_name'] = onBehalfOfName;
    }

    await _firestore
        .collection('communications')
        .doc(commId)
        .collection('tracking')
        .add(data);
  }

  /// إرسال تنبيه للسكرتير عند اتخاذ إجراء على المراسلات الخارجية
  Future<void> _notifySecretaryOfExternalAction(String managerId, String managerName, String commId, String securityLevel, String actionName) async {
    if (securityLevel == 'top_secret') return; // لا يتم تنبيه السكرتير إذا كانت سرية جداً

    try {
      final secQuery = await _firestore.collection('users')
          .where('manager_id', isEqualTo: managerId)
          .where('administrative_title', whereIn: ['secretary', 'executive_secretary'])
          .limit(1)
          .get();

      if (secQuery.docs.isNotEmpty) {
        final secId = secQuery.docs.first.id;
        await NotificationService().sendNotification(
          targetUserId: secId,
          title: 'إجراء على مراسلة خارجية',
          body: 'قام $managerName بـ $actionName على مراسلة خارجية',
          type: 'info',
          relatedDocId: commId,
        );
      }
    } catch (e) {
      debugPrint('Error notifying secretary: $e');
    }
  }

  // =====================================================
  // القراءة والعلم بالاستلام
  // =====================================================

  /// تعليم المراسلة كمقروءة
  Future<void> markAsReadIfNeeded(String commId) async {
    final user = _requireCurrentUser();
    
    final doc = await _firestore.collection('communications').doc(commId).get();
    if (!doc.exists) return;
    final data = doc.data()!;
    final isCircular = data['is_circular'] == true;
    
    if (isCircular) {
      // It's a circular, do implicit tracking only once
      final trackingQuery = await _firestore.collection('communications')
          .doc(commId).collection('tracking')
          .where('action', isEqualTo: 'acknowledge_circular')
          .where('from_id', isEqualTo: user.uid)
          .limit(1)
          .get();
          
      if (trackingQuery.docs.isEmpty) {
        await acknowledgeCircularRead(commId);
      }
      return;
    }

    // Normal communication
    await _requireCurrentRecipient(commId, user.uid);

    if (data['is_read'] == true) return;

    await _firestore.collection('communications').doc(commId).update({
      'is_read': true,
      'read_at': FieldValue.serverTimestamp(),
    });

    // إخفاء إشعارات هذه الرسالة لجميع الأطراف (العميد والسكرتير)
    await NotificationService().dismissNotificationsForDocument(commId);

    final userName = await _getCurrentUserName(user.uid);
    await _addTrackingEntry(
      commId: commId,
      action: 'read',
      fromId: user.uid,
      fromName: userName,
      toId: '',
      toName: '',
      fromStatus: 'sent',
      toStatus: 'read',
      comment: 'تم فتح وقراءة المراسلة',
    );

    final senderId = data['sender_id']?.toString() ?? '';
    if (senderId.isNotEmpty && senderId != user.uid) {
      await NotificationService().sendNotification(
        targetUserId: senderId,
        title: 'إشعار بالاطلاع',
        body: 'قام $userName بالاطلاع على المراسلة',
        relatedDocId: commId,
        type: 'read_receipt',
      );
    }
  }

  // =====================================================
  // الإحالة الداخلية (Forward)
  // =====================================================

  /// إحالة مراسلة داخلية لمستخدم آخر
  /// يُحدّث current_rcv_id لضمان ظهور المراسلة في بريد المستلم الجديد
  Future<void> forwardCommunication(
    String commId,
    String targetUserId,
    String targetName,
    String targetDeptId,
    String comment,
  ) async {
    final user = _requireCurrentUser();
    final userName = await _getCurrentUserName(user.uid);
    await _requireCurrentRecipient(commId, user.uid);

    // جلب الحالة الحالية قبل التحديث
    final doc = await _firestore.collection('communications').doc(commId).get();
    final docData = doc.data() ?? {};
    final oldStatus = (docData['status'] ?? '').toString();
    final securityLevel = docData['security_level'] as String?;
    
    final oboContext = await DelegationService().getOnBehalfOfContext(docData, user.uid);

    final routingResult = await _routing.resolveRecipient(
      senderId: user.uid,
      selectedTargetId: targetUserId,
      securityLevel: securityLevel,
    );

    String? newReceiverFolderId;
    if (targetDeptId.isNotEmpty && targetDeptId != 'group') {
      newReceiverFolderId = await _archiveService.getIncomingFolderId(targetDeptId);
    }

    await _firestore.collection('communications').doc(commId).update({
      'target_id': targetUserId,
      'target_name': targetName,
      'target_dept_id': targetDeptId,
      'current_dept_id': targetDeptId,
      'current_rcv_id': routingResult.actualRecipientId,
      'target_role': targetUserId.startsWith('ROLE:') ? targetUserId.split(':')[1] : null,
      'target_college_id': targetUserId.startsWith('ROLE:') ? targetUserId.split(':')[3] : null,
      'manager_notes': comment,
      'status': routingResult.status,
      'is_read': false, // إعادة تعيين حالة القراءة للمستلم الجديد
      if (newReceiverFolderId != null) 'archive_folder_ids': FieldValue.arrayUnion([newReceiverFolderId]),
      'updated_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
    });

    await _addTrackingEntry(
      commId: commId,
      action: 'forward',
      fromId: user.uid,
      fromName: userName,
      toId: targetUserId,
      toName: targetName,
      fromStatus: oldStatus,
      toStatus: 'forwarded',
      comment: comment.isNotEmpty ? comment : 'تمت إحالة المراسلة',
      onBehalfOfId: oboContext?['id'],
      onBehalfOfName: oboContext?['name'],
    );

    // ✅ إرسال تنبيه للمستلم الجديد
    await NotificationService().sendNotification(
      targetUserId: routingResult.actualRecipientId,
      title: 'مراسلة محالة',
      body: 'تمت إحالة مراسلة إليك من $userName',
      type: 'new_message',
      relatedDocId: commId,
    );
  }

  // =====================================================
  // إحالة المراسلات الخارجية
  // =====================================================

  /// إحالة مراسلة خارجية لمستخدم داخلي
  Future<void> forwardExternalCommunication(
    String commId,
    String targetUserId,
    String targetName,
    String targetDeptId,
    String comment,
  ) async {
    final user = _requireCurrentUser();
    final userName = await _getCurrentUserName(user.uid);
    await _requireCurrentRecipient(commId, user.uid);

    final doc = await _firestore.collection('communications').doc(commId).get();
    final docData = doc.data() ?? {};
    final oldStatus = (docData['status'] ?? '').toString();
    final securityLevel = docData['security_level'] as String?;
    
    final oboContext = await DelegationService().getOnBehalfOfContext(docData, user.uid);

    final routingResult = await _routing.resolveRecipient(
      senderId: user.uid,
      selectedTargetId: targetUserId,
      securityLevel: securityLevel,
    );

    String? newReceiverFolderId;
    if (targetDeptId.isNotEmpty && targetDeptId != 'group') {
      newReceiverFolderId = await _archiveService.getIncomingFolderId(targetDeptId);
    }

    await _firestore.collection('communications').doc(commId).update({
      'target_id': targetUserId,
      'target_name': targetName,
      'target_dept_id': targetDeptId,
      'current_dept_id': targetDeptId,
      'current_rcv_id': routingResult.actualRecipientId,
      'target_role': targetUserId.startsWith('ROLE:') ? targetUserId.split(':')[1] : null,
      'target_college_id': targetUserId.startsWith('ROLE:') ? targetUserId.split(':')[3] : null,
      'manager_notes': comment,
      'status': 'forwarded',
      'is_read': false,
      if (newReceiverFolderId != null) 'archive_folder_ids': FieldValue.arrayUnion([newReceiverFolderId]),
      'updated_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
    });

    await _addTrackingEntry(
      commId: commId,
      action: 'forward_external',
      fromId: user.uid,
      fromName: userName,
      toId: targetUserId,
      toName: targetName,
      fromStatus: oldStatus,
      toStatus: 'forwarded',
      comment: comment.isNotEmpty ? comment : 'تمت إحالة المراسلة الخارجية',
      onBehalfOfId: oboContext?['id'],
      onBehalfOfName: oboContext?['name'],
    );

    // ✅ إرسال تنبيه للمستلم
    await NotificationService().sendNotification(
      targetUserId: targetUserId,
      title: 'مراسلة خارجية',
      body: 'تم تحويل مراسلة خارجية إليك من $userName',
      type: 'urgent',
      relatedDocId: commId,
    );

    await _notifySecretaryOfExternalAction(user.uid, userName, commId, securityLevel ?? 'normal', 'إحالة');
  }

  // =====================================================
  // تعميم المراسلات الخارجية
  // =====================================================

  /// تحويل مراسلة خارجية إلى تعميم داخلي
  Future<void> circulateExternalCommunication(
    String commId,
    String targetGroup,
    String comment,
  ) async {
    final user = _requireCurrentUser();
    final userName = await _getCurrentUserName(user.uid);
    await _requireCurrentRecipient(commId, user.uid);

    final doc = await _firestore.collection('communications').doc(commId).get();
    final oldStatus = (doc.data()?['status'] ?? '').toString();

    await _firestore.collection('communications').doc(commId).update({
      'target_group': targetGroup,
      'manager_notes': comment,
      'status': 'published',
      'is_circular': true,
      'published_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
    });

    await _addTrackingEntry(
      commId: commId,
      action: 'circulate_external',
      fromId: user.uid,
      fromName: userName,
      toId: 'group_$targetGroup',
      toName: targetGroup,
      fromStatus: oldStatus,
      toStatus: 'published',
      comment: comment.isNotEmpty ? comment : 'تم تعميم المراسلة الخارجية',
    );

    final securityLevel = (doc.data()?['security_level'] ?? 'normal').toString();
    await _notifySecretaryOfExternalAction(user.uid, userName, commId, securityLevel, 'تعميم');
  }

  // =====================================================
  // الرد على المراسلات
  // =====================================================

  /// الرد على مراسلة — يُعيد المراسلة للمرسل الأصلي مع الملاحظات
  Future<void> replyToCommunication(String commId, String replyText) async {
    final user = _requireCurrentUser();
    final userName = await _getCurrentUserName(user.uid);
    await _requireCurrentRecipient(commId, user.uid);

    final doc = await _firestore.collection('communications').doc(commId).get();
    if (!doc.exists) throw Exception('المراسلة غير موجودة');

    final data = doc.data()!;
    final oldStatus = (data['status'] ?? '').toString();
    final senderId = (data['sender_id'] ?? '').toString();
    final senderName = (data['sender_name'] ?? '').toString();

    await _firestore.collection('communications').doc(commId).update({
      'manager_notes': replyText,
      'status': 'replied',
      'current_rcv_id': senderId, // ✅ إعادة المراسلة للمرسل الأصلي
      'is_read': false,
      'updated_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
    });

    await _addTrackingEntry(
      commId: commId,
      action: 'reply',
      fromId: user.uid,
      fromName: userName,
      toId: senderId,
      toName: senderName,
      fromStatus: oldStatus,
      toStatus: 'replied',
      comment: replyText,
    );

    // ✅ إرسال تنبيه بالرد
    await NotificationService().sendNotification(
      targetUserId: senderId,
      title: 'رد على مراسلة',
      body: 'قام $userName بالرد على مراسلتك',
      type: 'new_message',
      relatedDocId: commId,
    );
  }

  // =====================================================
  // الرفض
  // =====================================================

  /// رفض مراسلة مع ذكر السبب — يُعيدها للمرسل
  Future<void> rejectCommunication(String commId, String reason) async {
    final user = _requireCurrentUser();
    final userName = await _getCurrentUserName(user.uid);
    await _requireCurrentRecipient(commId, user.uid);

    final doc = await _firestore.collection('communications').doc(commId).get();
    if (!doc.exists) throw Exception('المراسلة غير موجودة');

    final data = doc.data()!;
    final oldStatus = (data['status'] ?? '').toString();
    final senderId = (data['sender_id'] ?? '').toString();
    final senderName = (data['sender_name'] ?? '').toString();

    final oboContext = await DelegationService().getOnBehalfOfContext(data, user.uid);

    await _firestore.collection('communications').doc(commId).update({
      'status': 'rejected',
      'manager_notes': reason,
      'current_rcv_id': senderId, // إعادة المراسلة المرفوضة للمرسل
      'is_read': false,
      'updated_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
    });

    await _addTrackingEntry(
      commId: commId,
      action: 'reject',
      fromId: user.uid,
      fromName: userName,
      toId: senderId,
      toName: senderName,
      fromStatus: oldStatus,
      toStatus: 'rejected',
      comment: 'تم رفض المراسلة: $reason',
      onBehalfOfId: oboContext?['id'],
      onBehalfOfName: oboContext?['name'],
    );

    // ✅ إرسال تنبيه بالرفض
    await NotificationService().sendNotification(
      targetUserId: senderId,
      title: 'مراسلة مرفوضة',
      body: 'تم رفض مراسلتك من قبل $userName بسبب: $reason',
      type: 'returned_draft',
      relatedDocId: commId,
    );
  }

  // =====================================================
  // الأرشفة
  // =====================================================

  /// أرشفة مراسلة
  Future<void> archiveCommunication(String commId) async {
    final user = _requireCurrentUser();
    final userName = await _getCurrentUserName(user.uid);
    await _requireCurrentRecipient(commId, user.uid);

    final doc = await _firestore.collection('communications').doc(commId).get();
    final docData = doc.data() ?? {};
    final oldStatus = (docData['status'] ?? '').toString();

    final oboContext = await DelegationService().getOnBehalfOfContext(docData, user.uid);

    await _firestore.collection('communications').doc(commId).update({
      'status': 'مؤرشف',
      'archived_at': FieldValue.serverTimestamp(),
      'archived_by': user.uid,
      'archived_by_name': userName,
      'updated_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
    });

    await _addTrackingEntry(
      commId: commId,
      action: 'archive',
      fromId: user.uid,
      fromName: userName,
      toId: '',
      toName: '',
      fromStatus: oldStatus,
      toStatus: 'مؤرشف',
      comment: 'تمت أرشفة المراسلة',
      onBehalfOfId: oboContext?['id'],
      onBehalfOfName: oboContext?['name'],
    );
  }

  // =====================================================
  // إعادة المسودة للسكرتير
  // =====================================================

  /// إعادة مسودة خطاب للسكرتير لإعادة التحرير
  Future<void> returnDraftToSecretary(String commId, String managerNotes) async {
    final user = _requireCurrentUser();
    final userName = await _getCurrentUserName(user.uid);
    await _requireCurrentRecipient(commId, user.uid);

    final doc = await _firestore.collection('communications').doc(commId).get();
    if (!doc.exists) throw Exception('المراسلة غير موجودة');

    final data = doc.data()!;
    final oldStatus = (data['status'] ?? '').toString();

    // البحث عن السكرتير (المرسل الأصلي للمسودة)
    final originalSenderId = (data['sender_id'] ?? '').toString();
    final originalSenderName = (data['sender_name'] ?? '').toString();

    await _firestore.collection('communications').doc(commId).update({
      'status': 'returned_for_edit',
      'manager_notes': managerNotes,
      'current_rcv_id': originalSenderId, // إعادة للسكرتير
      'is_read': false,
      'updated_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
    });

    await _addTrackingEntry(
      commId: commId,
      action: 'return_to_secretary',
      fromId: user.uid,
      fromName: userName,
      toId: originalSenderId,
      toName: originalSenderName,
      fromStatus: oldStatus,
      toStatus: 'returned_for_edit',
      comment: 'تمت إعادة المسودة للتعديل: $managerNotes',
    );

    // ✅ إرسال تنبيه بالمسودة المعادة
    await NotificationService().sendNotification(
      targetUserId: originalSenderId,
      title: 'إعادة مسودة للتعديل',
      body: 'تمت إعادة مسودة إليك للتعديل من $userName',
      type: 'returned_draft',
      relatedDocId: commId,
    );
  }

  // =====================================================
  // العلم بالاستلام (التعاميم والمراسلات الخارجية)
  // =====================================================

  /// العلم باستلام وقراءة تعميم
  Future<void> acknowledgeCircularRead(String commId) async {
    final user = _requireCurrentUser();
    final userName = await _getCurrentUserName(user.uid);
    await _requireCurrentRecipient(commId, user.uid);

    await _addTrackingEntry(
      commId: commId,
      action: 'acknowledge_circular',
      fromId: user.uid,
      fromName: userName,
      toId: '',
      toName: '',
      fromStatus: 'published',
      toStatus: 'acknowledged',
      comment: 'تم العلم بالتعميم',
    );

    final doc = await _firestore.collection('communications').doc(commId).get();
    final data = doc.data();
    if (data != null) {
      String targetId = data['sender_id']?.toString() ?? '';
      if (data['is_external'] == true) {
        final pubTracking = await _firestore.collection('communications')
            .doc(commId).collection('tracking')
            .where('action', isEqualTo: 'circulate_external')
            .limit(1)
            .get();
        if (pubTracking.docs.isNotEmpty) {
          targetId = pubTracking.docs.first.data()['from_id']?.toString() ?? targetId;
        }
      }
      
      if (targetId.isNotEmpty && targetId != user.uid) {
        await NotificationService().sendNotification(
          targetUserId: targetId,
          title: 'إشعار بالاطلاع على تعميم',
          body: 'قام $userName بالاطلاع على التعميم',
          relatedDocId: commId,
          type: 'read_receipt',
        );
      }
    }
  }

  /// تعليم مراسلة خارجية كمراجعة
  Future<void> markExternalAsReviewed(String commId) async {
    final user = _requireCurrentUser();
    final userName = await _getCurrentUserName(user.uid);
    await _requireCurrentRecipient(commId, user.uid);

    await _firestore.collection('communications').doc(commId).update({
      'status': 'external_reviewed',
      'is_read_by_dean': true,
      'updated_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
    });

    await _addTrackingEntry(
      commId: commId,
      action: 'review_external',
      fromId: user.uid,
      fromName: userName,
      toId: '',
      toName: '',
      fromStatus: 'sent',
      toStatus: 'external_reviewed',
      comment: 'تمت مراجعة المراسلة الخارجية',
    );

    final doc = await _firestore.collection('communications').doc(commId).get();
    final securityLevel = (doc.data()?['security_level'] ?? 'normal').toString();
    await _notifySecretaryOfExternalAction(user.uid, userName, commId, securityLevel, 'مراجعة');
  }

  /// العلم باستلام مراسلة خارجية
  Future<void> acknowledgeExternalCommunication(String commId) async {
    final user = _requireCurrentUser();
    final userName = await _getCurrentUserName(user.uid);
    
    await _requireCurrentRecipient(commId, user.uid);

    await _firestore.collection('communications').doc(commId).update({
      'status': 'acknowledged',
      'is_read_by_dean': true,
      'updated_at': FieldValue.serverTimestamp(),
      'last_action_at': FieldValue.serverTimestamp(),
    });

    await _addTrackingEntry(
      commId: commId,
      action: 'acknowledge_external',
      fromId: user.uid,
      fromName: userName,
      toId: '',
      toName: '',
      fromStatus: 'sent',
      toStatus: 'acknowledged',
      comment: 'تم العلم بالمراسلة الخارجية',
    );

    final doc = await _firestore.collection('communications').doc(commId).get();
    final securityLevel = (doc.data()?['security_level'] ?? 'normal').toString();
    await _notifySecretaryOfExternalAction(user.uid, userName, commId, securityLevel, 'العلم بالاستلام');
  }


}
