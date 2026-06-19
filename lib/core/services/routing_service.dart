import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RoutingResult {
  final String actualRecipientId;
  final String status;

  RoutingResult({
    required this.actualRecipientId,
    required this.status,
  });
}

class RoutingService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Future<RoutingResult> resolveRecipient({
    required String senderId,
    required String selectedTargetId,
    String? securityLevel,
  }) async {
    String actualRecipientId = selectedTargetId;
    String status = 'sent';

    if (selectedTargetId.startsWith('ROLE:')) {
      final parts = selectedTargetId.split(':');
      final role = parts[1];
      final col = parts.length > 3 ? parts[3] : '';
      
      Query q = _firestore.collection('users').where('administrative_title', isEqualTo: role);
      if (col.isNotEmpty && col != 'null' && col != 'university') {
        q = q.where('college_id', isEqualTo: col);
      }
      final snap = await q.limit(1).get();
      if (snap.docs.isNotEmpty) {
        actualRecipientId = snap.docs.first.id;
      } else {
        throw 'لم يتم العثور على حساب مسجل لهذا المنصب حالياً';
      }
    }

    final userDoc = await _firestore.collection('users').doc(senderId).get();
    if (!userDoc.exists) throw 'بيانات المرسل غير موجودة';
    final userData = userDoc.data()!;

    if (userData['administrative_title'] == 'secretary') {
      actualRecipientId = userData['manager_id'] ?? actualRecipientId;
      status = 'pending_approval';
    }

    final now = DateTime.now();
    Set<String> visitedIds = {actualRecipientId};
    bool delegationFound = true;

    while (delegationFound) {
      delegationFound = false;
      final delegationQuery = await _firestore
          .collection('delegations')
          .where('delegator_id', isEqualTo: actualRecipientId)
          .where('status', isEqualTo: 'active')
          .get();

      for (var doc in delegationQuery.docs) {
        final data = doc.data();
        final startDate = (data['start_date'] as Timestamp?)?.toDate();
        final endDate = (data['end_date'] as Timestamp?)?.toDate();
        final scope = data['scope'] as String? ?? 'full';

        if (startDate != null && endDate != null) {
          if (now.isAfter(startDate) && now.isBefore(endDate)) {
            // حماية المراسلات السرية
            if (securityLevel == 'top_secret' && scope != 'full') {
              // لا تمرر المراسلة للمفوض إليه، وتجاوز التوجيه
              continue;
            }

            final nextDelegatee = data['delegatee_id'] as String?;
            if (nextDelegatee != null && !visitedIds.contains(nextDelegatee)) {
              actualRecipientId = nextDelegatee;
              visitedIds.add(actualRecipientId);
              delegationFound = true;
              break; // exit for loop to re-query for the new recipient
            }
          }
        }
      }
    }

    return RoutingResult(
      actualRecipientId: actualRecipientId,
      status: status,
    );
  }

  Future<List<Map<String, dynamic>>> fetchStructuredTargets() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return [];

    final userDoc = await _firestore.collection('users').doc(uid).get();
    if (!userDoc.exists) return [];

    final userData = userDoc.data()!;
    final prefs = await SharedPreferences.getInstance();
    int savedIndex = prefs.getInt('active_affiliation_$uid') ?? 0;
    
    String title = userData['administrative_title'] ?? 'staff';
    String collegeId = userData['college_id'] ?? '';
    String deptId = userData['dept_id'] ?? '';

    if (userData['affiliations'] != null) {
      final affs = List.from(userData['affiliations']);
      if (savedIndex < affs.length) {
        title = affs[savedIndex]['administrative_title'] ?? 'staff';
        collegeId = affs[savedIndex]['college_id'] ?? '';
        deptId = affs[savedIndex]['dept_id'] ?? '';
      }
    }

    String? managerEmail;
    if (title == 'secretary' && userData['manager_id'] != null) {
      final managerDoc = await _firestore.collection('users').doc(userData['manager_id']).get();
      if (managerDoc.exists) {
        final mData = managerDoc.data()!;
        title = mData['administrative_title'] ?? title;
        collegeId = mData['college_id'] ?? collegeId;
        deptId = mData['dept_id'] ?? deptId;
        managerEmail = mData['email'] as String?;
      }
    }

    final List<Map<String, dynamic>> results = [];
    final snapshot = await _firestore.collection('users').get();
    final allUsersData = snapshot.docs
        .where((d) => d.data()['is_active'] == true && d.data()['role'] != 'guest')
        .map((d) => {'uid': d.id, ...d.data()})
        .toList();

    List<Map<String, dynamic>> internalTargets = [];
    Set<String> externalRoles = {};

    if (title == 'staff' || title == 'none') {
      internalTargets.addAll(allUsersData.where((u) => u['administrative_title'] == 'head_of_department' && u['dept_id'] == deptId));
    } else if (title == 'head_of_department') {
      internalTargets.addAll(allUsersData.where((u) => u['college_id'] == collegeId && (
        u['administrative_title'] == 'dean' || 
        u['administrative_title'] == 'college_secretary' || 
        u['administrative_title'].toString().startsWith('vice_dean')
      )));
    } else if (title.startsWith('vice_dean') || title == 'college_secretary') {
      internalTargets.addAll(allUsersData.where((u) => u['college_id'] == collegeId));
    } else if (title == 'dean' || title == 'general_director' || title == 'center_director') {
      internalTargets.addAll(allUsersData.where((u) => u['college_id'] == collegeId));
      externalRoles.addAll(['dean', 'center_director', 'general_director', 'university_president', 'university_vp', 'general_secretary']);
    } else if (title == 'university_vp') {
      externalRoles.addAll(['dean', 'center_director', 'general_director', 'university_vp', 'university_president', 'general_secretary']);
    } else if (title == 'university_president') {
      externalRoles.addAll(['dean', 'center_director', 'general_director', 'university_vp', 'general_secretary']);
      internalTargets.addAll(allUsersData);
    } else if (title == 'admin') {
      internalTargets.addAll(allUsersData);
    }

    // Add internals
    final Set<String> addedUids = {};
    for (var u in internalTargets) {
      if (u['uid'] == uid) continue;
      if (managerEmail != null && u['email'] == managerEmail) continue;
      
      // لا تعرض السكرتارية في القائمة لأن النظام يوجه الرسائل لهم تلقائياً عند مراسلة مدرائهم
      final t = u['administrative_title'];
      if (t == 'secretary' || t == 'college_secretary') continue;

      if (addedUids.contains(u['uid'])) continue;
      addedUids.add(u['uid']);
      
      results.add({
        'id': u['uid'],
        'name': u['full_name'] ?? 'مجهول',
        'dept_id': u['dept_id'] ?? '',
        'is_external': false,
        'title': t ?? 'staff',
      });
    }

    // Add externals
    if (externalRoles.isNotEmpty) {
      final collegesSnap = await _firestore.collection('colleges').get();
      for (var doc in collegesSnap.docs) {
        final cName = doc.data()['name'] ?? doc.id;
        final cType = doc.data()['type'] ?? 'college';
        
        if (externalRoles.contains('dean') && cType == 'college') {
          results.add({'id': 'ROLE:dean:COLLEGE:${doc.id}', 'name': 'عميد $cName', 'is_external': true, 'dept_id': cName});
        }
        if (externalRoles.contains('center_director') && cType == 'center') {
          results.add({'id': 'ROLE:center_director:COLLEGE:${doc.id}', 'name': 'مدير $cName', 'is_external': true, 'dept_id': cName});
        }
        if (externalRoles.contains('general_director') && cType == 'administration') {
          results.add({'id': 'ROLE:general_director:COLLEGE:${doc.id}', 'name': 'مدير عام $cName', 'is_external': true, 'dept_id': cName});
        }
      }

      if (externalRoles.contains('university_president')) {
        results.add({'id': 'ROLE:university_president:COLLEGE:university', 'name': 'رئيس الجامعة', 'is_external': true, 'dept_id': 'الرئاسة'});
      }
      if (externalRoles.contains('general_secretary')) {
        results.add({'id': 'ROLE:general_secretary:COLLEGE:university', 'name': 'أمين عام الجامعة', 'is_external': true, 'dept_id': 'الرئاسة'});
      }
      if (externalRoles.contains('university_vp')) {
        final vps = allUsersData.where((u) => u['administrative_title'] == 'university_vp');
        for (var vp in vps) {
          results.add({'id': vp['uid'], 'name': 'نائب رئيس الجامعة - ${vp['full_name'] ?? ''}', 'is_external': true, 'dept_id': 'الرئاسة'});
        }
      }
    }

    return results;
  }
}
