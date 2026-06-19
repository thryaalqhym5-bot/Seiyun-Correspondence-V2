import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/services/delegation_service.dart';

class DelegationManagementPage extends StatefulWidget {
  const DelegationManagementPage({super.key});

  @override
  _DelegationManagementPageState createState() => _DelegationManagementPageState();
}

class _DelegationManagementPageState extends State<DelegationManagementPage> {
  final DelegationService _delegationService = DelegationService();
  final _notesController = TextEditingController();
  String? _selectedDelegateeId;
  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now().add(const Duration(days: 3));
  bool _isLoading = false;
  
  List<Map<String, dynamic>> _availableUsers = [];
  bool _isLoadingUsers = true;

  @override
  void initState() {
    super.initState();
    _fetchColleagues();
  }

  Future<void> _fetchColleagues() async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) return;

      final userDoc = await FirebaseFirestore.instance.collection('users').doc(currentUser.uid).get();
      if (!userDoc.exists) return;
      
      
      final snapshot = await FirebaseFirestore.instance.collection('users').get();
      final allDocs = snapshot.docs.toList();
      
      final uniqueUsers = <String, Map<String, dynamic>>{};
      
      for (var d in allDocs) {
        if (d.id == currentUser.uid) continue;
        
        final docData = d.data();
        // Ignore inactive users or guests
        if (docData['is_active'] != true || docData['role'] == 'guest') continue;
        
        // Allow delegating to ANY active user in the system. 
        // This solves the issue where users couldn't find their intended delegatees.
        bool matches = true; 
        
        if (matches) {
          uniqueUsers[d.id] = {'id': d.id, ...docData};
        }
      }

      setState(() {
        _availableUsers = uniqueUsers.values.toList();
        _isLoadingUsers = false;
      });
    } catch (e) {
      debugPrint('Error fetching colleagues: $e');
      if (mounted) {
        setState(() => _isLoadingUsers = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ في جلب الموظفين: $e')));
      }
    }
  }

  Future<void> _createDelegation() async {
    if (_selectedDelegateeId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الرجاء اختيار الشخص المفوض')));
      return;
    }
    setState(() => _isLoading = true);
    try {
      await _delegationService.createDelegation(
        delegateeId: _selectedDelegateeId!,
        startDate: _startDate,
        endDate: _endDate,
        notes: _notesController.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تفويض الصلاحيات بنجاح')));
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: ${e.toString()}')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        title: const Text('تفويض الصلاحيات', style: TextStyle(color: Color(0xFFD4AF37))),
        backgroundColor: const Color(0xFF0F172A),
        iconTheme: const IconThemeData(color: Color(0xFFD4AF37)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('الشخص المفوض إليه:', style: TextStyle(color: Colors.white, fontSize: 16)),
            const SizedBox(height: 8),
            _isLoadingUsers
                ? const CircularProgressIndicator(color: Color(0xFFD4AF37))
                : DropdownButtonFormField<String>(
                    decoration: InputDecoration(
                      hintText: 'اختر الموظف...',
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: const Color(0xFF1E293B),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    dropdownColor: const Color(0xFF1E293B),
                    style: const TextStyle(color: Colors.white),
                    initialValue: _selectedDelegateeId,
                    items: _availableUsers.map((u) {
                      return DropdownMenuItem<String>(
                        value: u['id'],
                        child: Text('${u['full_name'] ?? 'بدون اسم'} - ${u['administrative_title'] ?? ''}'),
                      );
                    }).toList(),
                    onChanged: (val) => setState(() => _selectedDelegateeId = val),
                  ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: ListTile(
                    title: const Text('تاريخ البدء', style: TextStyle(color: Colors.white)),
                    subtitle: Text('${_startDate.toLocal()}'.split(' ')[0], style: const TextStyle(color: Color(0xFFD4AF37))),
                    onTap: () async {
                      final d = await showDatePicker(context: context, initialDate: _startDate, firstDate: DateTime.now(), lastDate: DateTime(2030));
                      if (d != null) setState(() => _startDate = d);
                    },
                  ),
                ),
                Expanded(
                  child: ListTile(
                    title: const Text('تاريخ الانتهاء', style: TextStyle(color: Colors.white)),
                    subtitle: Text('${_endDate.toLocal()}'.split(' ')[0], style: const TextStyle(color: Color(0xFFD4AF37))),
                    onTap: () async {
                      final d = await showDatePicker(context: context, initialDate: _endDate, firstDate: DateTime.now(), lastDate: DateTime(2030));
                      if (d != null) setState(() => _endDate = d);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _notesController,
              decoration: InputDecoration(
                hintText: 'ملاحظات (مثال: تفويض خلال فترة السفر)',
                hintStyle: const TextStyle(color: Colors.white38),
                filled: true,
                fillColor: const Color(0xFF1E293B),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
              style: const TextStyle(color: Colors.white),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD4AF37)),
                onPressed: _isLoading ? null : _createDelegation,
                child: _isLoading
                    ? const CircularProgressIndicator(color: Colors.black)
                    : const Text('تأكيد التفويض', style: TextStyle(color: Colors.black, fontSize: 18, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}