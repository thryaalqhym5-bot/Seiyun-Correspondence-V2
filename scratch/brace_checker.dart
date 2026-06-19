import 'dart:io';

void main(List<String> args) {
  final file = File(args[0]);
  final lines = file.readAsLinesSync();
  
  void checkBraces(int startLine) {
    int depth = 0;
    bool inSingleQuote = false;
    bool inDoubleQuote = false;
    bool escape = false;

    for (int i = startLine - 1; i < lines.length; i++) {
      String line = lines[i];
      for (int j = 0; j < line.length; j++) {
        String char = line[j];
        if (escape) {
          escape = false;
          continue;
        }
        if (char == '\\') {
          escape = true;
          continue;
        }
        if (char == "'" && !inDoubleQuote) {
          inSingleQuote = !inSingleQuote;
        } else if (char == '"' && !inSingleQuote) {
          inDoubleQuote = !inDoubleQuote;
        }
        if (inSingleQuote || inDoubleQuote) continue;

        // Skip comments //
        if (j < line.length - 1 && char == '/' && line[j+1] == '/') {
          break; // skip rest of line
        }

        if (char == '{') depth++;
        else if (char == '}') depth--;

        if (depth < 0) {
          print('Extra closing brace at line ${i + 1}: ${line.trim()}');
          return;
        }
      }
      if (depth == 0 && i > startLine - 1) {
        print('Function ends at line ${i + 1}');
        return;
      }
    }
    print('Missing $depth closing braces. EOF reached.');
  }
  
  print('Checking sendCommunication...');
  checkBraces(178);
  print('Checking class...');
  checkBraces(17);
}
