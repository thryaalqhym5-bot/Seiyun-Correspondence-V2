import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class WallReminderService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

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
}
