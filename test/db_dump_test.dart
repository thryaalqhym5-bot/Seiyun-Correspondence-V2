import 'package:flutter_test/flutter_test.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:seiyun_correspondence/firebase_options.dart';
import 'package:flutter/widgets.dart';

void main() {
  testWidgets('Dump DB', (WidgetTester tester) async {
    WidgetsFlutterBinding.ensureInitialized();
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    
    print('--- USERS ---');
    final users = await FirebaseFirestore.instance.collection('users').get();
    for (var doc in users.docs) {
      print('UID: ${doc.id}');
      print('Name: ${doc.data()['full_name']}');
      print('Title: ${doc.data()['administrative_title']}');
      print('Role: ${doc.data()['role']}');
      print('Email: ${doc.data()['email']}');
      print('Manager: ${doc.data()['manager_id']}');
      print('College: ${doc.data()['college_id']}');
      print('-------------------');
    }

    print('--- COMMUNICATIONS ---');
    final comms = await FirebaseFirestore.instance.collection('communications').orderBy('created_at', descending: true).limit(5).get();
    for (var doc in comms.docs) {
      print('Subj: ${doc.data()['subject']}');
      print('Sender: ${doc.data()['sender_name']}');
      print('Target ID: ${doc.data()['target_id']}');
      print('Target Role: ${doc.data()['target_role']}');
      print('Current RCV: ${doc.data()['current_rcv_id']}');
      print('-------------------');
    }
  });
}
