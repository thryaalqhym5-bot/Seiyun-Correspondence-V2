lines = []
with open('lib/features/dashboard/presentation/pages/colleges_page.dart', 'r', encoding='utf-8') as f:
    lines = f.readlines()
# Delete lines 122 to 166 (0-indexed 121 to 166)
del lines[121:166]
with open('lib/features/dashboard/presentation/pages/colleges_page.dart', 'w', encoding='utf-8') as f:
    f.writelines(lines)
