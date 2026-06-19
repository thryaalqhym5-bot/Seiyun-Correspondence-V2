import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  final snap = await FirebaseFirestore.instance.collection('users').get();
  for (var doc in snap.docs) {
    print('UID: ${doc.id}');
    print('Name: ${doc.data()['full_name']}');
    print('Title: ${doc.data()['administrative_title']}');
    print('Manager: ${doc.data()['manager_id']}');
    print('Email: ${doc.data()['email']}');
    print('-------------------');
  }
}
