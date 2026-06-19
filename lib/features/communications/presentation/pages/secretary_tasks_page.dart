import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/models/communication_model.dart';
import '../viewmodels/communications_viewmodel.dart';
import '../widgets/message_list_widget.dart';
import '../widgets/message_detail_widget.dart';
import 'create_communication_page.dart';

class SecretaryTasksPage extends StatefulWidget {
  const SecretaryTasksPage({super.key});

  @override
  State<SecretaryTasksPage> createState() => _SecretaryTasksPageState();
}

class _SecretaryTasksPageState extends State<SecretaryTasksPage> {
  final CommunicationsViewModel _viewModel = CommunicationsViewModel();

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  void _onMessageSelected(CommunicationModel message) {
    _viewModel.selectMessage(message);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: AppCard(
            padding: EdgeInsets.zero,
            child: Row(
              children: [
                // Right Pane (List of Tasks)
                Expanded(
                  flex: 2,
                  child: StreamBuilder<List<CommunicationModel>>(
                    stream: _viewModel.getSecretaryTasksStream(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator(color: AppColors.primary));
                      }
                      if (snapshot.hasError) {
                        return Center(child: Text('خطأ: ${snapshot.error}', style: const TextStyle(color: AppColors.danger)));
                      }

                      final messages = snapshot.data ?? [];

                      return AnimatedBuilder(
                        animation: _viewModel,
                        builder: (context, child) {
                          return MessageListWidget(
                            title: 'طلبات العميد (التكليفات)',
                            emptyIcon: Icons.assignment_outlined,
                            messages: messages,
                            selectedMessage: _viewModel.selectedMessage,
                            onSelect: _onMessageSelected,
                          );
                        },
                      );
                    },
                  ),
                ),

                // Left Pane (Details View)
                Expanded(
                  flex: 3,
                  child: Container(
                    decoration: const BoxDecoration(
                      border: Border(right: BorderSide(color: Colors.white10)),
                    ),
                    child: AnimatedBuilder(
                      animation: _viewModel,
                      builder: (context, child) {
                        if (_viewModel.selectedMessage == null) {
                          return const Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.assignment, size: 64, color: Colors.white24),
                                SizedBox(height: 16),
                                Text(
                                  'اختر تكليفاً لعرض تفاصيله',
                                  style: TextStyle(color: Colors.white54, fontSize: 18),
                                ),
                              ],
                            ),
                          );
                        }
                        return MessageDetailWidget(
                          message: _viewModel.selectedMessage!,
                          isDraftRequestView: true,
                          customActions: [
                            ElevatedButton.icon(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CreateCommunicationPage(
                                      originalRequest: _viewModel.selectedMessage,
                                    ),
                                  ),
                                ).then((_) {
                                  // Clear selection or refresh after returning
                                  _viewModel.clearSelection();
                                });
                              },
                              icon: const Icon(Icons.edit_document),
                              label: const Text('بدء صياغة الخطاب', style: TextStyle(fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.orangeAccent,
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                              ),
                            )
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
