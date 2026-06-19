class TitleTranslator {
  static String translate(String? title) {
    if (title == null) return 'موظف';
    switch (title) {
      case 'university_president': return 'رئيس الجامعة';
      case 'university_vp': return 'نائب رئيس الجامعة';
      case 'general_secretary': return 'أمين عام الجامعة';
      case 'dean': return 'عميد الكلية';
      case 'vice_dean': return 'نائب العميد';
      case 'vice_dean_academic': return 'نائب العميد للشؤون الأكاديمية';
      case 'vice_dean_student': return 'نائب العميد لشؤون الطلاب';
      case 'vice_dean_postgraduate': return 'نائب العميد للدراسات العليا';
      case 'head_of_department': return 'رئيس قسم';
      case 'center_director': return 'مدير مركز';
      case 'general_director': return 'مدير عام';
      case 'manager': return 'مدير الإدارة';
      case 'secretary': return 'سكرتير';
      case 'college_secretary': return 'أمين الكلية';
      case 'staff': return 'موظف';
      case 'admin': return 'مدير النظام';
      default: return title;
    }
  }
}
