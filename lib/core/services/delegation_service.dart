import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class DelegationService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  /// إضافة تفويض جديد
  /// لا يسمح بإنشاء تفويض إذا كان المفوض إليه مفوضاً لشخص آخر (منع سلسلة التفويض)
  Future<void> createDelegation({
    required String delegateeId,
    required DateTime startDate,
    required DateTime endDate,
    required String notes,
    String scope = 'full', // 'full' or 'normal_only'
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('المستخدم غير مسجل الدخول');

    if (user.uid == delegateeId) {
      throw Exception('لا يمكن للمستخدم التفويض لنفسه.');
    }

    final delegateeDoc = await _firestore.collection('users').doc(delegateeId).get();
    if (!delegateeDoc.exists || delegateeDoc.data()?['is_active'] != true) {
      throw Exception('المستخدم المفوض إليه غير موجود أو غير مفعل.');
    }

    // منع السلاسل: هل المفوض إليه قام بتفويض شخص آخر؟
    final outQuery = await _firestore.collection('delegations')
        .where('delegator_id', isEqualTo: delegateeId)
        .where('status', isEqualTo: 'active')
        .get();
    if (outQuery.docs.isNotEmpty) {
      throw Exception('لا يمكن التفويض لهذا المستخدم لأنه مفوض لشخص آخر حالياً (يمنع سلسلة التفويض).');
    }

    // منع السلاسل: هل المستخدم الحالي مفوض من شخص آخر؟
    final inQuery = await _firestore.collection('delegations')
        .where('delegatee_id', isEqualTo: user.uid)
        .where('status', isEqualTo: 'active')
        .get();
    if (inQuery.docs.isNotEmpty) {
      throw Exception('لا يمكنك التفويض لأنك حالياً تمارس مهامك بتفويض من شخص آخر.');
    }

    await _firestore.collection('delegations').add({
      'delegator_id': user.uid,
      'delegatee_id': delegateeId,
      'start_date': Timestamp.fromDate(startDate),
      'end_date': Timestamp.fromDate(endDate),
      'notes': notes,
      'scope': scope,
      'status': 'active',
      'created_at': FieldValue.serverTimestamp(),
    });
  }

  /// إلغاء التفويض
  Future<void> revokeDelegation(String delegationId) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('المستخدم غير مسجل الدخول');

    final doc = await _firestore.collection('delegations').doc(delegationId).get();
    if (!doc.exists) throw Exception('التفويض غير موجود');
    if (doc.data()?['delegator_id'] != user.uid) {
      throw Exception('ليس لديك صلاحية لإلغاء هذا التفويض');
    }

    await _firestore.collection('delegations').doc(delegationId).update({
      'status': 'revoked',
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  /// جلب التفويضات التي أعطاها المستخدم (سواء نشطة أو سابقة حسب السجل)
  Stream<QuerySnapshot> getMyDelegations() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    return _firestore
        .collection('delegations')
        .where('delegator_id', isEqualTo: user.uid)
        .orderBy('created_at', descending: true)
        .snapshots();
  }

  /// التحقق مما إذا كان المستخدم الحالي لديه تفويض نشط من مدير معين
  Future<bool> hasActiveDelegation(String delegatorId) async {
    final user = _auth.currentUser;
    if (user == null) return false;

    final now = DateTime.now();
    final query = await _firestore
        .collection('delegations')
        .where('delegatee_id', isEqualTo: user.uid)
        .where('delegator_id', isEqualTo: delegatorId)
        .where('status', isEqualTo: 'active')
        .get();

    for (var doc in query.docs) {
      final start = (doc['start_date'] as Timestamp).toDate();
      final end = (doc['end_date'] as Timestamp).toDate();
      if (now.isAfter(start) && now.isBefore(end)) {
        return true;
      }
    }
    return false;
  }

  /// جلب قائمة بالمعرفات (المدراء) الذين فوضوا المستخدم الحالي وتفويضهم نشط حالياً
  Future<List<String>> getActiveDelegatorsForUser() async {
    final user = _auth.currentUser;
    if (user == null) return [];

    final now = DateTime.now();
    final query = await _firestore
        .collection('delegations')
        .where('delegatee_id', isEqualTo: user.uid)
        .where('status', isEqualTo: 'active')
        .get();

    List<String> delegatorIds = [];
    for (var doc in query.docs) {
      final start = (doc['start_date'] as Timestamp).toDate();
      final end = (doc['end_date'] as Timestamp).toDate();
      if (now.isAfter(start) && now.isBefore(end)) {
        delegatorIds.add(doc['delegator_id']);
      }
    }
    return delegatorIds;
  }

  /// مساعد لاستنتاج صفة النيابة (On Behalf Of) في حال كان المستخدم الحالي يتخذ إجراء بالنيابة عن الأصيل
  Future<Map<String, String>?> getOnBehalfOfContext(Map<String, dynamic> docData, String currentUserId) async {
    String? principalId;
    
    // 1. هل المستخدم الحالي ينوب عن المستهدف الأصلي؟
    final targetId = docData['target_id'] as String?;
    if (targetId != null && targetId != currentUserId && !targetId.startsWith('ROLE:')) {
      final isDelegatee = await hasActiveDelegation(targetId);
      if (isDelegatee) principalId = targetId;
    }

    // 2. أو هل هو ينوب عن المرسل؟
    if (principalId == null) {
      final senderId = docData['sender_id'] as String?;
      if (senderId != null && senderId != currentUserId) {
        final isDelegatee = await hasActiveDelegation(senderId);
        if (isDelegatee) principalId = senderId;
      }
    }

    if (principalId != null) {
      final pDoc = await _firestore.collection('users').doc(principalId).get();
      if (pDoc.exists) {
        return {
          'id': principalId,
          'name': pDoc.data()?['full_name'] ?? 'مجهول',
        };
      }
    }
    return null;
  }
}
