import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/models/communication_model.dart';
import '../../../../core/services/delegation_service.dart';

class CommunicationsRepository {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Stream<List<CommunicationModel>> getDelegatedInboxStream() async* {
    final user = _auth.currentUser;
    if (user == null) {
      yield [];
      return;
    }

    final delegationService = DelegationService();
    final delegators = await delegationService.getActiveDelegatorsForUser();

    if (delegators.isEmpty) {
      yield [];
      return;
    }

    yield* _firestore
        .collection('communications')
        .where('current_rcv_id', whereIn: delegators)
        .where('status', whereIn: ['sent', 'pending', 'قيد المعالجة', 'قيد الانتظار', ''])
        .snapshots()
        .map((snapshot) {
      final docs = snapshot.docs.map((doc) => CommunicationModel.fromJson(doc.data(), doc.id)).toList();
      docs.sort((a, b) {
        final dateA = a.createdAt ?? DateTime.now();
        final dateB = b.createdAt ?? DateTime.now();
        return dateB.compareTo(dateA);
      });
      // إضافة علامة لتمييز المعاملة بأنها مفوضة
      for (var doc in docs) {
        doc.isDelegated = true; // نفترض إضافة هذا الحقل لاحقاً
      }
      return docs;
    });
  }

  Stream<List<CommunicationModel>> getInboxStream() async* {
    final user = _auth.currentUser;
    if (user == null) {
      yield [];
      return;
    }

    final userDoc = await _firestore.collection('users').doc(user.uid).get();
    final userData = userDoc.data() ?? {};
    
    List<String> targetIds = [user.uid];
    if (userData['administrative_title'] == 'secretary' && userData['manager_id'] != null) {
      targetIds.add(userData['manager_id']);
    }

    final prefs = await SharedPreferences.getInstance();
    int savedIndex = prefs.getInt('active_affiliation_${user.uid}') ?? 0;
    String activeRole = userData['administrative_title'] ?? 'staff';
    if (userData['affiliations'] != null) {
      final affs = List.from(userData['affiliations']);
      if (savedIndex < affs.length) {
        activeRole = affs[savedIndex]['administrative_title'] ?? 'staff';
      }
    }

    yield* _firestore
        .collection('communications')
        .where('current_rcv_id', whereIn: targetIds)
        .where('status', whereIn: ['sent', 'pending', 'قيد المعالجة', 'قيد الانتظار', ''])
        .snapshots()
        .map((snapshot) {
      var docs = snapshot.docs.map((doc) => CommunicationModel.fromJson(doc.data(), doc.id)).toList();
      docs = docs.where((d) => d.type != 'draft_request').toList();
      docs = docs.where((d) => d.targetRole == null || d.targetRole == activeRole).toList();
      
      // إخفاء المعاملات "سرية جداً" عن السكرتير إذا كانت موجهة للمدير
      docs = docs.where((d) {
        if (d.securityLevel == 'سري جداً' && d.currentRcvId != user.uid) {
          return false;
        }
        return true;
      }).toList();

      docs.sort((a, b) {
        final dateA = a.createdAt ?? DateTime.now();
        final dateB = b.createdAt ?? DateTime.now();
        return dateB.compareTo(dateA);
      });
      return docs;
    });
  }

  Stream<List<CommunicationModel>> getPendingApprovalStream() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    return _firestore
        .collection('communications')
        .where('current_rcv_id', isEqualTo: user.uid)
        .where('status', isEqualTo: 'pending_approval')
        .snapshots()
        .map((snapshot) {
      final docs = snapshot.docs.map((doc) => CommunicationModel.fromJson(doc.data(), doc.id)).toList();
      docs.sort((a, b) {
        final dateA = a.createdAt ?? DateTime.now();
        final dateB = b.createdAt ?? DateTime.now();
        return dateB.compareTo(dateA);
      });
      return docs;
    });
  }

  Stream<List<CommunicationModel>> getOutboxStream() async* {
    final user = _auth.currentUser;
    if (user == null) {
      yield [];
      return;
    }

    final userDoc = await _firestore.collection('users').doc(user.uid).get();
    final userData = userDoc.data() ?? {};

    final prefs = await SharedPreferences.getInstance();
    int savedIndex = prefs.getInt('active_affiliation_${user.uid}') ?? 0;
    String activeRole = userData['administrative_title'] ?? 'staff';
    if (userData['affiliations'] != null) {
      final affs = List.from(userData['affiliations']);
      if (savedIndex < affs.length) {
        activeRole = affs[savedIndex]['administrative_title'] ?? 'staff';
      }
    }

    yield* _firestore
        .collection('communications')
        .where('sender_id', isEqualTo: user.uid)
        .snapshots()
        .map((snapshot) {
      final docs = snapshot.docs.map((doc) => CommunicationModel.fromJson(doc.data(), doc.id)).toList();
      final filteredDocs = docs.where((doc) => 
          doc.status != 'draft' && 
          doc.status != 'returned_for_edit' && 
          doc.status != 'archived' && 
          doc.status != 'rejected' &&
          doc.status != 'completed' &&
          doc.type != 'draft_request' &&
          doc.isExternal != true &&
          (doc.senderRole == null || doc.senderRole == activeRole)
      ).toList();
      
      filteredDocs.sort((a, b) {
        final dateA = a.createdAt ?? DateTime.now();
        final dateB = b.createdAt ?? DateTime.now();
        return dateB.compareTo(dateA);
      });
      return filteredDocs;
    });
  }

  Stream<List<CommunicationModel>> getCircularsStream() async* {
    final user = _auth.currentUser;
    if (user == null) {
      yield [];
      return;
    }

    final userDoc = await _firestore.collection('users').doc(user.uid).get();
    final userData = userDoc.data() ?? {};
    final String role = userData['administrative_title'] ?? 'staff';
    final String collegeId = userData['college_id'] ?? '';
    final String deptId = userData['dept_id'] ?? '';

    yield* _firestore
        .collection('communications')
        .where('is_circular', isEqualTo: true)
        .where('status', isEqualTo: 'published')
        .snapshots()
        .map((snapshot) {
      final docs = snapshot.docs.map((doc) => CommunicationModel.fromJson(doc.data(), doc.id)).toList();
      
      final filteredDocs = docs.where((doc) {
        final tg = doc.targetGroup ?? '';
        
        if (tg == 'all_university') return true;
        if (tg == 'all_deans' && ['dean', 'university_president', 'university_vp', 'general_secretary'].contains(role)) return true;
        if (tg == 'all_college' && doc.senderCollegeId == collegeId) return true;
        if (tg == 'college_management' && doc.senderCollegeId == collegeId && ['dean', 'vice_dean', 'head_of_department'].contains(role)) return true;
        if (tg == 'all_department' && doc.senderDeptId == deptId) return true;
        
        return false;
      }).toList();

      filteredDocs.sort((a, b) {
        final dateA = a.createdAt ?? DateTime.now();
        final dateB = b.createdAt ?? DateTime.now();
        return dateB.compareTo(dateA);
      });
      return filteredDocs;
    });
  }

  Stream<List<CommunicationModel>> getReturnedDraftsStream() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    return _firestore
        .collection('communications')
        .where('sender_id', isEqualTo: user.uid)
        .where('status', isEqualTo: 'returned_for_edit')
        .snapshots()
        .map((snapshot) {
      final docs = snapshot.docs.map((doc) => CommunicationModel.fromJson(doc.data(), doc.id)).toList();
      docs.sort((a, b) {
        final dateA = a.createdAt ?? DateTime.now();
        final dateB = b.createdAt ?? DateTime.now();
        return dateB.compareTo(dateA);
      });
      return docs;
    });
  }

  Stream<List<CommunicationModel>> getSecretaryTasksStream() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    return _firestore
        .collection('communications')
        .where('sender_id', isEqualTo: user.uid)
        .where('type', isEqualTo: 'draft_request')
        .snapshots()
        .map((snapshot) {
      final docs = snapshot.docs.map((doc) => CommunicationModel.fromJson(doc.data(), doc.id)).toList();
      docs.sort((a, b) {
        final dateA = a.createdAt ?? DateTime.now();
        final dateB = b.createdAt ?? DateTime.now();
        return dateB.compareTo(dateA);
      });
      return docs;
    });
  }

  Stream<List<CommunicationModel>> getManagerSentTasksStream() {
    final user = _auth.currentUser;
    if (user == null) return const Stream.empty();

    return _firestore
        .collection('communications')
        .where('target_id', isEqualTo: user.uid)
        .where('type', isEqualTo: 'draft_request')
        .snapshots()
        .map((snapshot) {
      final docs = snapshot.docs.map((doc) => CommunicationModel.fromJson(doc.data(), doc.id)).toList();
      docs.sort((a, b) {
        final dateA = a.createdAt ?? DateTime.now();
        final dateB = b.createdAt ?? DateTime.now();
        return dateB.compareTo(dateA);
      });
      return docs;
    });
  }

  Stream<List<CommunicationModel>> getExternalInboxStream() async* {
    final user = _auth.currentUser;
    if (user == null) {
      yield [];
      return;
    }

    final userDoc = await _firestore.collection('users').doc(user.uid).get();
    final userData = userDoc.data() ?? {};
    
    final prefs = await SharedPreferences.getInstance();
    int savedIndex = prefs.getInt('active_affiliation_${user.uid}') ?? 0;
    String activeRole = userData['administrative_title'] ?? 'staff';
    if (userData['affiliations'] != null) {
      final affs = List.from(userData['affiliations']);
      if (savedIndex < affs.length) {
        activeRole = affs[savedIndex]['administrative_title'] ?? 'staff';
      }
    }

    yield* _firestore
        .collection('communications')
        .where('current_rcv_id', isEqualTo: user.uid)
        .snapshots()
        .map((snapshot) {
      final docs = snapshot.docs
          .map((doc) => CommunicationModel.fromJson(doc.data(), doc.id))
          .where((model) => 
              model.isExternal == true && 
              (!['published', 'forwarded', 'replied', 'مؤرشف', 'acknowledged', 'external_reviewed', 'archived', 'completed'].contains(model.status) || model.isReadByDean == false) &&
              (model.targetRole == null || model.targetRole == activeRole))
          .toList();
      docs.sort((a, b) {
        final dateA = a.createdAt ?? DateTime.now();
        final dateB = b.createdAt ?? DateTime.now();
        return dateB.compareTo(dateA);
      });
      return docs;
    });
  }

  Stream<int> getUnreadExternalCount() {
    final user = _auth.currentUser;
    if (user == null) return Stream.value(0);
    
    return _firestore
        .collection('communications')
        .where('current_rcv_id', isEqualTo: user.uid)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.where((doc) {
        final data = doc.data();
        return data['is_external'] == true && data['is_read_by_dean'] == false;
      }).length;
    });
  }

  Future<void> archiveCommunication(String communicationId) async {
    await _firestore.collection('communications').doc(communicationId).update({
      'status': 'مؤرشف',
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<CommunicationModel>> getPendingDispatchStream(String collegeId) {
    if (collegeId.isEmpty) return const Stream.empty();

    return _firestore
        .collection('communications')
        .where('sender_college_id', isEqualTo: collegeId)
        .where('is_external_outgoing', isEqualTo: true)
        .where('status', isEqualTo: 'ready_for_dispatch')
        .snapshots()
        .map((snapshot) {
      final docs = snapshot.docs.map((doc) => CommunicationModel.fromJson(doc.data(), doc.id)).toList();
      docs.sort((a, b) {
        final dateA = a.createdAt ?? DateTime.now();
        final dateB = b.createdAt ?? DateTime.now();
        return dateB.compareTo(dateA);
      });
      return docs;
    });
  }

  Stream<List<Map<String, dynamic>>> getTrackingStream(String commId) {
    return _firestore
        .collection('communications')
        .doc(commId)
        .collection('tracking')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
    });
  }
}
