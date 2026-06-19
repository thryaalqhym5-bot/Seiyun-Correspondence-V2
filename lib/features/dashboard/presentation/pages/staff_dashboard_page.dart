import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../communications/presentation/pages/pending_approval_page.dart';
import 'delegation_management_page.dart';
import '../../../auth/presentation/pages/login_page.dart';
import '../../../communications/presentation/pages/user_archive_page.dart';
import '../../../communications/presentation/pages/create_communication_page.dart';
import '../../../communications/presentation/pages/inbox_page.dart';
import '../../../communications/presentation/pages/outbox_page.dart';
import '../widgets/wall_reminders_widget.dart';
import '../widgets/workspace_switcher_widget.dart';
import '../widgets/staff_dashboard_stats_widget.dart';
import '../widgets/action_card_widget.dart';
import '../widgets/external_inbox_card_widget.dart';
import '../widgets/staff_activity_feed_widget.dart';
import '../../../../core/models/user_model.dart';
import '../../../communications/presentation/pages/circulars_page.dart';
import '../../../communications/presentation/pages/secretary_dispatch_page.dart';
import '../../../communications/presentation/pages/returned_drafts_page.dart';
import '../../../communications/presentation/pages/guest_requests_page.dart';
import 'secretary_external_archive_page.dart';
import '../../../../core/widgets/dashboard_layout.dart';
import '../widgets/profile_settings_dialog.dart';
import '../../../../core/services/communication_service.dart';
import '../../../communications/presentation/pages/external_inbox_page.dart';
import 'academic_vp_emails_page.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/models/notification_model.dart';
import '../../../../core/models/communication_model.dart';
import 'college_members_page.dart';
import 'departments_page.dart';

class StaffDashboardPage extends StatefulWidget {
  final String fullName;

  const StaffDashboardPage({
    super.key,
    required this.fullName,
  });

  @override
  State<StaffDashboardPage> createState() => _StaffDashboardPageState();
}

class _StaffDashboardPageState extends State<StaffDashboardPage> {
  final Color darkBlueBg = const Color(0xFF0A192F);
  final Color surfaceColor = const Color(0xFF112240);
  final Color primaryAccent = Colors.blueAccent;

  int inboxCount = 0;
  int outboxCount = 0;
  int archiveCount = 0;
  int pendingCount = 0;
  String userTitle = 'staff';
  String userCollegeId = '';
  bool isLoadingStats = true;
  String? signatureUrl; // إضافة متغير التوقيع
  List<Map<String, dynamic>> recentActivities = [];
  UserModel? currentUserModel;
  int activeAffiliationIndex = 0;
  bool _isPresidentSecretary = false;

  @override
  void initState() {
    super.initState();
    _loadStats();
    _checkPresidentSecretary();
  }

  Future<void> _checkPresidentSecretary() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      if (doc.exists) {
        final managerId = doc.data()?['manager_id'];
        if (managerId != null) {
          final managerDoc = await FirebaseFirestore.instance.collection('users').doc(managerId).get();
          if (managerDoc.exists && managerDoc.data()?['administrative_title'] == 'university_president') {
            if (mounted) setState(() { _isPresidentSecretary = true; });
          }
        }
      }
    } catch (e) {
      debugPrint('Error checking secretary manager: $e');
    }
  }

  Future<void> _loadStats() async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser != null && currentUser.email != null) {
        final userDoc = await FirebaseFirestore.instance.collection('users').doc(currentUser.uid).get();
        final uData = userDoc.data() ?? {};
        final userModel = UserModel.fromJson(uData, currentUser.uid);
        
        final prefs = await SharedPreferences.getInstance();
        int savedIndex = prefs.getInt('active_affiliation_${currentUser.uid}') ?? 0;
        if (savedIndex >= userModel.affiliations.length) savedIndex = 0;
        
        final currentAff = userModel.affiliations.isNotEmpty ? userModel.affiliations[savedIndex] : null;
        
        final title = currentAff?.administrativeTitle ?? 'staff';
        final collegeId = currentAff?.collegeId ?? '';

        final inboxSnap = await FirebaseFirestore.instance
            .collection('communications')
            .where('current_rcv_id', isEqualTo: currentUser.uid)
            .get();

        final outboxSnap = await FirebaseFirestore.instance
            .collection('communications')
            .where('sender_id', isEqualTo: currentUser.uid)
            .get();

        
        int pending = 0;
        int archived = 0;
        int inboxToday = 0;
        int outboxToday = 0;

        final now = DateTime.now();
        final startOfDay = DateTime(now.year, now.month, now.day);

        for (var doc in inboxSnap.docs) {
          final data = doc.data();
          final status = data['status'] ?? '';
          if (status == 'archived' || status == 'مؤرشف') archived++;
          if (status == 'pending' || status == 'قيد المعالجة' || status == 'قيد الانتظار' || status == '') pending++;
          
          final Timestamp? timestamp = data['sent_at'] as Timestamp? ?? data['created_at'] as Timestamp?;
          if (timestamp != null && timestamp.toDate().isAfter(startOfDay)) {
            inboxToday++;
          }
        }
        for (var doc in outboxSnap.docs) {
          final data = doc.data();
          final status = data['status'] ?? '';
          if (status == 'archived' || status == 'مؤرشف') archived++;
          
          final Timestamp? timestamp = data['sent_at'] as Timestamp? ?? data['created_at'] as Timestamp?;
          if (timestamp != null && timestamp.toDate().isAfter(startOfDay)) {
            outboxToday++;
          }
        }

        if (mounted) {
          setState(() {
            currentUserModel = userModel;
            activeAffiliationIndex = savedIndex;
            userTitle = title;
            userCollegeId = collegeId;
            signatureUrl = uData['signature_url'];
            inboxCount = inboxToday;
            outboxCount = outboxToday;
            pendingCount = pending;
            archiveCount = archived;
            isLoadingStats = false;

            // Populate Activity Feed
            var allDocs = [...inboxSnap.docs, ...outboxSnap.docs];
            
            // Remove duplicates (since a user might send to themselves)
            final seenIds = <String>{};
            final uniqueDocs = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
            for (var doc in allDocs) {
              if (seenIds.add(doc.id)) {
                uniqueDocs.add(doc);
              }
            }

            uniqueDocs.sort((a, b) {
              final ta = a.data()['created_at'] as Timestamp?;
              final tb = b.data()['created_at'] as Timestamp?;
              if (ta == null && tb == null) return 0;
              if (ta == null) return 1;
              if (tb == null) return -1;
              return tb.compareTo(ta);
            });
            
            recentActivities = uniqueDocs.take(5).map((doc) => doc.data()).toList();
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          isLoadingStats = false;
        });
      }
    }
  }

  Future<void> _switchWorkspace(int newIndex) async {
    if (currentUserModel == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('active_affiliation_${FirebaseAuth.instance.currentUser!.uid}', newIndex);
    
    setState(() {
      activeAffiliationIndex = newIndex;
      final currentAff = currentUserModel!.affiliations[newIndex];
      userTitle = currentAff.administrativeTitle;
      userCollegeId = currentAff.collegeId;
      _selectedIndex = 0; // Reset view
    });
  }

  void _handleLogout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    await FirebaseAuth.instance.signOut();
    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const LoginPage()),
      );
    }
  }

  int _selectedIndex = 0;

  Widget _buildBody(List<SidebarItem> items) {
    if (_selectedIndex >= items.length) return _buildDashboardContent();
    final title = items[_selectedIndex].title;
    
    switch (title) {
      case 'الرئيسية':
        return _buildDashboardContent();
      case 'إنشاء مخاطبة':
        return const CreateCommunicationPage();
      case 'الوارد':
        return const InboxPage();
      case 'الصادر':
        return const OutboxPage();
      case 'التعاميم والقرارات':
        return const CircularsPage();
      case 'رسائل جاهزة للإرسال':
      case 'مجهزة للاعتماد':
        return const PendingApprovalPage();
      case 'مسودات معادة للتعديل':
        return const ReturnedDraftsPage();
      case 'الأرشيف':
        return const UserArchivePage();
      case 'أرشفة وارد خارجي':
        return const SecretaryExternalArchivePage();
      case 'وارد خارجي':
        return const ExternalInboxPage();
      case 'تفعيل إيميلات الأكاديميين':
        return const AcademicVpEmailsPage();
      case 'إدارة أعضاء الكلية':
        return CollegeMembersPage(collegeId: userCollegeId);
      case 'إدارة الأقسام':
        return DepartmentsPage(collegeId: userCollegeId, collegeName: 'الكلية', showBackButton: false);
      case 'إدارة التفويض والصلاحيات':
        return const DelegationManagementPage(); // You might need to import this if not imported
      case 'بريد جاهز للتصدير':
        return const SecretaryDispatchPage();
      case 'طلبات الزوار':
        return const GuestRequestsPage();
      default:
        return _buildDashboardContent();
    }
  }

  List<SidebarItem> _getSidebarItems() {
    List<SidebarItem> items = [
      SidebarItem(title: 'الرئيسية', icon: Icons.dashboard),
      SidebarItem(title: 'إنشاء مخاطبة', icon: Icons.create),
      SidebarItem(title: 'الوارد', icon: Icons.inbox),
      SidebarItem(title: 'صندوق التفويضات', icon: Icons.forward_to_inbox),
      SidebarItem(title: 'الصادر', icon: Icons.send),
    ];

    if (userTitle != 'secretary') {
      items.add(SidebarItem(title: 'التعاميم والقرارات', icon: Icons.campaign_outlined));
    }

    if (userTitle != 'staff') {
      items.add(SidebarItem(title: 'الأرشيف', icon: Icons.archive));
    }
    
    if (userTitle == 'secretary') {
      items.add(SidebarItem(title: 'أرشفة وارد خارجي', icon: Icons.move_to_inbox));
      items.add(SidebarItem(title: 'بريد جاهز للتصدير', icon: Icons.outbox));
      items.add(SidebarItem(title: 'مسودات معادة للتعديل', icon: Icons.edit_note));
      if (_isPresidentSecretary) {
        items.add(SidebarItem(title: 'طلبات الزوار', icon: Icons.contact_mail));
      }
    }

    // Managerial features: Approval and Delegation
    if (['dean', 'vice_dean', 'vice_dean_student', 'vice_dean_academic', 'vice_dean_postgraduate', 'center_director', 'vice_director', 'general_director', 'head_of_department', 'university_president', 'university_vp', 'general_secretary'].contains(userTitle)) {
      items.add(SidebarItem(title: 'مجهزة للاعتماد', icon: Icons.checklist_rtl));
      items.add(SidebarItem(title: 'إدارة التفويض والصلاحيات', icon: Icons.supervised_user_circle));
    }

    // External Inbox: Only for top-level college/center/university administrators
    if (['dean', 'center_director', 'general_director', 'university_president', 'university_vp', 'general_secretary'].contains(userTitle)) {
      items.add(SidebarItem(title: 'وارد خارجي', icon: Icons.markunread_mailbox_outlined));
    }

    if (userTitle == 'university_vp_academic') {
      items.add(SidebarItem(title: 'تفعيل إيميلات الأكاديميين', icon: Icons.manage_accounts_outlined));
    }

    if (userTitle == 'vice_dean_academic') {
      items.add(SidebarItem(title: 'إدارة أعضاء الكلية', icon: Icons.people_alt_outlined));
      items.add(SidebarItem(title: 'إدارة الأقسام', icon: Icons.account_tree_outlined));
    }

    return items;
  }

  @override
  Widget build(BuildContext context) {
    final items = _getSidebarItems();

    return DashboardLayout(
      selectedIndex: _selectedIndex,
      onItemSelected: (index) => setState(() => _selectedIndex = index),
      userName: widget.fullName,
      role: userTitle,
      onLogout: _handleLogout,
      onSettings: () {
        if (currentUserModel != null) {
          showDialog(
            context: context,
            builder: (context) => ProfileSettingsDialog(currentUser: currentUserModel!),
          );
        }
      },
      items: items,
      child: _buildBody(items),
    );
  }

  Widget _buildDashboardContent() {
    if (userTitle == 'secretary') {
      return _buildSecretaryDashboardContent();
    } else if (userTitle == 'staff') {
      return _buildStaffDashboardContent();
    } else {
      return _buildGenericDashboardContent();
    }
  }

  Widget _buildSecretaryDashboardContent() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40.0, vertical: 32.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(),
            const SizedBox(height: 24),
            const WallRemindersWidget(),
            const SizedBox(height: 24),

            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'مساحة عمل السكرتارية',
                          style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 24),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              int crossAxisCount = 1;
                              if (constraints.maxWidth > 500) crossAxisCount = 2;
                              if (constraints.maxWidth > 900) crossAxisCount = 3;
                              if (constraints.maxWidth > 1400) crossAxisCount = 4;
                              return GridView(
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: crossAxisCount,
                                  crossAxisSpacing: 16,
                                  mainAxisSpacing: 16,
                                  mainAxisExtent: 95,
                                ),
                                children: [
                              ActionCardWidget(
                                title: 'بريد جاهز للتصدير',
                                subtitle: 'بانتظار التصدير والأرشفة',
                                icon: Icons.outbox,
                                color: Colors.orangeAccent,
                                isPrimary: true,
                                onTap: () => setState(() => _selectedIndex = _getSidebarItems().indexWhere((i) => i.title == 'بريد جاهز للتصدير')),
                              ),
                              ActionCardWidget(
                                title: 'البريد الوارد',
                                subtitle: 'فرز وإحالة للمدير',
                                icon: Icons.move_to_inbox,
                                color: Colors.blueAccent,
                                onTap: () => setState(() => _selectedIndex = 2),
                              ),
                              ActionCardWidget(
                                title: 'المسودات المعادة',
                                subtitle: 'تحتاج إلى تعديل',
                                icon: Icons.edit_note,
                                color: Colors.redAccent,
                                onTap: () => setState(() => _selectedIndex = _getSidebarItems().indexWhere((i) => i.title == 'مسودات معادة للتعديل')),
                              ),
                              ActionCardWidget(
                                title: 'تتبع الصادر',
                                subtitle: 'متابعة الخطابات المرسلة',
                                icon: Icons.outbox,
                                color: Colors.greenAccent,
                                onTap: () => setState(() => _selectedIndex = 3),
                              ),
                              ActionCardWidget(
                                title: 'إنشاء مخاطبة',
                                subtitle: 'صياغة خطاب جديد',
                                icon: Icons.add_box,
                                color: Colors.tealAccent,
                                onTap: () => setState(() => _selectedIndex = 1),
                              ),
                              if (_isPresidentSecretary)
                                ActionCardWidget(
                                  title: 'طلبات الزوار',
                                  subtitle: 'طلبات الضيوف والزوار',
                                  icon: Icons.contact_mail,
                                  color: Colors.pinkAccent,
                                  onTap: () {
                                    final idx = _getSidebarItems().indexWhere((i) => i.title == 'طلبات الزوار');
                                    if (idx != -1) setState(() => _selectedIndex = idx);
                                  },
                                ),
                            ],
                          );
                         },
                        ),
                       ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 40),
                  Expanded(
                    flex: 1,
                    child: StaffActivityFeedWidget(recentActivities: recentActivities, isLoadingStats: isLoadingStats),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStaffDashboardContent() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40.0, vertical: 32.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(),
            const SizedBox(height: 24),
            const WallRemindersWidget(),
            const SizedBox(height: 24),

            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'الإجراءات',
                          style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 24),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              int crossAxisCount = 1;
                              if (constraints.maxWidth > 500) crossAxisCount = 2;
                              if (constraints.maxWidth > 900) crossAxisCount = 3;
                              if (constraints.maxWidth > 1400) crossAxisCount = 4;
                              return GridView(
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: crossAxisCount,
                                  crossAxisSpacing: 16,
                                  mainAxisSpacing: 16,
                                  mainAxisExtent: 95,
                                ),
                                children: [
                              ActionCardWidget(
                                title: 'التعاميم الجديدة',
                                subtitle: 'آخر التعاميم والقرارات',
                                icon: Icons.campaign,
                                color: Colors.purpleAccent,
                                isPrimary: true,
                                onTap: () => setState(() => _selectedIndex = _getSidebarItems().indexWhere((i) => i.title == 'التعاميم والقرارات')),
                              ),
                              ActionCardWidget(
                                title: 'المهام والطلبات (الصادر)',
                                subtitle: 'متابعة طلباتك المرفوعة',
                                icon: Icons.outbox,
                                color: Colors.orangeAccent,
                                onTap: () => setState(() => _selectedIndex = 3),
                              ),
                              ActionCardWidget(
                                title: 'الوارد',
                                subtitle: 'الرسائل المستلمة',
                                icon: Icons.move_to_inbox,
                                color: Colors.blueAccent,
                                onTap: () => setState(() => _selectedIndex = 2),
                              ),
                              ActionCardWidget(
                                title: 'إنشاء طلب',
                                subtitle: 'رفع طلب جديد',
                                icon: Icons.add_box,
                                color: Colors.tealAccent,
                                onTap: () => setState(() => _selectedIndex = 1),
                              ),
                            ],
                          );
                         },
                        ),
                       ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 40),
                  Expanded(
                    flex: 1,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 16),
                        Expanded(child: StaffActivityFeedWidget(recentActivities: recentActivities, isLoadingStats: isLoadingStats)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGenericDashboardContent() {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 40.0, vertical: 32.0),
        children: [
          _buildHeader(),
          const SizedBox(height: 24),
          const WallRemindersWidget(),
          const SizedBox(height: 32),
          Wrap(
            spacing: 40,
            runSpacing: 40,
            crossAxisAlignment: WrapCrossAlignment.start,
            children: [
              SizedBox(
                width: 800,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'الإجراءات السريعة',
                      style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 24),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        int crossAxisCount = 2;
                        if (constraints.maxWidth > 600) crossAxisCount = 3;
                        if (constraints.maxWidth > 900) crossAxisCount = 4;
                        if (constraints.maxWidth > 1400) crossAxisCount = 5;

                        return GridView(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            mainAxisExtent: 95,
                          ),
                          children: [
                              ActionCardWidget(
                                title: 'إنشاء مخاطبة',
                                subtitle: 'صياغة وإرسال معاملة جديدة',
                                icon: Icons.add_box_outlined,
                                color: Colors.blueAccent,
                                isPrimary: true,
                                onTap: () => setState(() => _selectedIndex = 1),
                              ),
                              ActionCardWidget(
                                title: 'الوارد',
                                subtitle: 'المعاملات المستلمة',
                                icon: Icons.move_to_inbox_outlined,
                                color: Colors.greenAccent,
                                onTap: () => setState(() => _selectedIndex = 2),
                              ),
                              ActionCardWidget(
                                title: 'الصادر',
                                subtitle: 'المعاملات المرسلة',
                                icon: Icons.outbox_outlined,
                                color: Colors.orangeAccent,
                                onTap: () => setState(() => _selectedIndex = 3),
                              ),
                              if (userTitle != 'staff')
                                ActionCardWidget(
                                  title: 'الأرشيف',
                                  subtitle: 'السجلات والوثائق المحفوظة',
                                  icon: Icons.archive_outlined,
                                  color: Colors.purpleAccent,
                                  onTap: () => setState(() => _selectedIndex = _getSidebarItems().indexWhere((i) => i.title == 'الأرشيف')),
                                ),
                              if (['dean', 'vice_dean', 'vice_dean_student', 'vice_dean_academic', 'vice_dean_postgraduate', 'center_director', 'vice_director', 'general_director', 'head_of_department', 'university_president', 'university_vp', 'general_secretary'].contains(userTitle))
                                ActionCardWidget(
                                  title: 'مجهزة للاعتماد',
                                  subtitle: 'مسودات بانتظار موافقتك',
                                  icon: Icons.checklist_rtl,
                                  color: Colors.orangeAccent,
                                  isPrimary: true,
                                  onTap: () => setState(() => _selectedIndex = _getSidebarItems().indexWhere((i) => i.title == 'مجهزة للاعتماد')),
                                ),
                              if (['dean', 'center_director', 'general_director', 'university_president', 'university_vp', 'general_secretary'].contains(userTitle))
                                ExternalInboxCardWidget(
                                  onTap: () => setState(() => _selectedIndex = _getSidebarItems().indexWhere((i) => i.title == 'وارد خارجي')),
                                ),
                              if (['dean', 'vice_dean', 'vice_dean_student', 'vice_dean_academic', 'vice_dean_postgraduate', 'center_director', 'vice_director', 'general_director', 'head_of_department', 'university_president', 'university_vp', 'general_secretary'].contains(userTitle))
                                ActionCardWidget(
                                  title: 'طلب صياغة',
                                  subtitle: 'توجيه السكرتير بصياغة مسودة',
                                  icon: Icons.edit_document,
                                  color: Colors.tealAccent,
                                  onTap: () => _showDraftRequestDialog(),
                                ),
                              if (['dean', 'vice_dean', 'vice_dean_student', 'vice_dean_academic', 'vice_dean_postgraduate', 'center_director', 'vice_director', 'general_director', 'head_of_department', 'university_president', 'university_vp', 'general_secretary'].contains(userTitle))
                                ActionCardWidget(
                                  title: 'تفويض الصلاحيات',
                                  subtitle: 'إدارة نوابك ومفوضيك',
                                  icon: Icons.groups,
                                  color: Colors.blueGrey,
                                  onTap: () => setState(() => _selectedIndex = _getSidebarItems().indexWhere((i) => i.title == 'إدارة التفويض والصلاحيات')),
                                ),
                              if (userTitle == 'university_vp_academic')
                                ActionCardWidget(
                                  title: 'تفعيل الحسابات',
                                  subtitle: 'إضافة إيميلات الأكاديميين',
                                  icon: Icons.manage_accounts_outlined,
                                  color: Colors.pinkAccent,
                                  onTap: () => setState(() => _selectedIndex = _getSidebarItems().indexWhere((i) => i.title == 'تفعيل إيميلات الأكاديميين')),
                                ),
                              if (userTitle == 'vice_dean_academic')
                                ActionCardWidget(
                                  title: 'إدارة أعضاء الكلية',
                                  subtitle: 'تعديل وحذف الأعضاء',
                                  icon: Icons.people_alt_outlined,
                                  color: Colors.lightBlueAccent,
                                  onTap: () => setState(() => _selectedIndex = _getSidebarItems().indexWhere((i) => i.title == 'إدارة أعضاء الكلية')),
                                ),
                            ],
                          );
                        }
                      ),
                    const SizedBox(height: 32),
                    StaffDashboardStatsWidget(inboxCount: inboxCount, outboxCount: outboxCount, pendingCount: pendingCount, archiveCount: archiveCount),
                  ],
                ),
              ),
              SizedBox(
                width: 350,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 16),
                    StaffActivityFeedWidget(recentActivities: recentActivities, isLoadingStats: isLoadingStats),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 16,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('الرئيسية / مساحة العمل', style: TextStyle(color: Colors.white54, fontSize: 14)),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  'مرحباً، ${widget.fullName}',
                  style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
                ),
                if (currentUserModel != null && currentUserModel!.affiliations.length > 1) ...[
                  const SizedBox(width: 16),
                  WorkspaceSwitcherWidget(
                    user: currentUserModel!,
                    activeIndex: activeAffiliationIndex,
                    onWorkspaceChanged: _switchWorkspace,
                  ),
                ],
                const SizedBox(width: 32),
                _buildNotificationsBell(),
                const SizedBox(width: 16),
                Container(
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: primaryAccent.withValues(alpha: 0.5), width: 2)),
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor: const Color(0xFF112240),
                    child: IconButton(
                      icon: const Icon(Icons.settings, color: Colors.white70, size: 20),
                      tooltip: 'الإعدادات',
                      onPressed: () {
                        if (currentUserModel != null) {
                          showDialog(
                            context: context,
                            builder: (context) => ProfileSettingsDialog(currentUser: currentUserModel!),
                          );
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        Row(
          children: [
            // Search Bar Placeholder
            Container(
              width: 250,
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.search, color: Colors.white38, size: 20),
                  SizedBox(width: 8),
                  Text('البحث العالمي...', style: TextStyle(color: Colors.white38, fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildNotificationsBell() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return const SizedBox.shrink();

    return StreamBuilder<List<NotificationModel>>(
      stream: NotificationService().streamUnreadNotifications(uid),
      builder: (context, snapshot) {
        final notifications = snapshot.data ?? [];
        final count = notifications.length;

        return PopupMenuButton<NotificationModel>(
          tooltip: 'التنبيهات',
          offset: const Offset(0, 50),
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: surfaceColor, shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: 0.05))),
                child: const Icon(Icons.notifications_none, color: Colors.white70, size: 20),
              ),
              if (count > 0)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                    child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                  ),
                ),
            ],
          ),
          itemBuilder: (context) {
            if (notifications.isEmpty) {
              return [const PopupMenuItem(enabled: false, child: Text('لا توجد تنبيهات'))];
            }
            return notifications.map((notif) {
              IconData icon = Icons.notifications;
              Color color = Colors.blueAccent;
              
              if (notif.type == 'draft_request') {
                icon = Icons.edit_document;
                color = Colors.orange;
              } else if (notif.title.contains('مرفوضة') || notif.title.contains('تعديل')) {
                icon = Icons.cancel;
                color = Colors.red;
              } else if (notif.title.contains('محالة') || notif.title.contains('خارجية')) {
                icon = Icons.forward;
                color = Colors.green;
              }

              return PopupMenuItem<NotificationModel>(
                value: notif,
                child: ListTile(
                  leading: Icon(icon, color: color),
                  title: Text(notif.title, style: const TextStyle(fontSize: 14)),
                  subtitle: Text(notif.body, style: const TextStyle(fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
                  contentPadding: EdgeInsets.zero,
                ),
              );
            }).toList();
          },
          onSelected: (notif) async {
            if (notif.id != null) {
              await NotificationService().markAsRead(notif.id!);
            }
            
            if (notif.type == 'draft_request' && notif.relatedDocId != null) {
              final doc = await FirebaseFirestore.instance.collection('communications').doc(notif.relatedDocId).get();
              if (doc.exists) {
                final data = doc.data() as Map<String, dynamic>;
                final draft = CommunicationModel.fromJson(data, doc.id);
                if (!context.mounted) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CreateCommunicationPage(draftToEdit: draft),
                  ),
                );
              }
            }
          },
        );
      },
    );
  }

  void _showDraftRequestDialog() {
    final subjectController = TextEditingController();
    final instructionsController = TextEditingController();
    bool isSubmitting = false;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateSB) {
          return AlertDialog(
            backgroundColor: surfaceColor,
            title: const Text('طلب صياغة خطاب', style: TextStyle(color: Colors.white)),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: subjectController,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(labelText: 'موضوع الخطاب (العنوان)'),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: instructionsController,
                    maxLines: 4,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(labelText: 'التوجيهات والملاحظات للسكرتير'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
              ElevatedButton(
                onPressed: isSubmitting ? null : () async {
                  if (subjectController.text.isEmpty || instructionsController.text.isEmpty) return;
                  setStateSB(() => isSubmitting = true);
                  try {
                    final activeAffTitle = currentUserModel != null && currentUserModel!.affiliations.isNotEmpty 
                        ? currentUserModel!.affiliations[activeAffiliationIndex].administrativeTitle 
                        : null;
                    await CommunicationService().requestDraftFromSecretary(
                      subjectController.text.trim(),
                      instructionsController.text.trim(),
                      overrideSenderTitle: activeAffTitle,
                    );
                    if (!context.mounted) return;
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم توجيه الطلب للسكرتير بنجاح'), backgroundColor: Colors.green));
                  } catch (e) {
                    setStateSB(() => isSubmitting = false);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e'), backgroundColor: Colors.red));
                  }
                },
                child: isSubmitting ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('إرسال الطلب'),
              ),
            ],
          );
        }
      ),
    );
  }
}