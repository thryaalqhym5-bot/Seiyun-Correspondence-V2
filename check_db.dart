import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  final snapshot = await FirebaseFirestore.instance.collection('communications').limit(10).get();
  for (var doc in snapshot.docs) {
    debugPrint('Doc: ${doc.id}');
    debugPrint('  sender_id: ${doc.data()['sender_id']}');
    debugPrint('  current_rcv_id: ${doc.data()['current_rcv_id']}');
    debugPrint('  target_id: ${doc.data()['target_id']}');
    debugPrint('  status: ${doc.data()['status']}');
    debugPrint('  type: ${doc.data()['type']}');
    debugPrint('  sender_name: ${doc.data()['sender_name']}');
    debugPrint('  target_name: ${doc.data()['target_name']}');
    debugPrint('  target_role: ${doc.data()['target_role']}');
  }
}
