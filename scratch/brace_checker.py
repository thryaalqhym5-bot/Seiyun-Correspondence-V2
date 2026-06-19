import sys

with open(sys.argv[1], 'r', encoding='utf-8') as f:
    lines = f.readlines()

def check_braces(start_line):
    depth = 0
    in_string = False
    in_single_quote = False
    in_double_quote = False
    escape = False

    for i in range(start_line - 1, len(lines)):
        line = lines[i]
        for j, char in enumerate(line):
            if escape:
                escape = False
                continue
            
            if char == '\\':
                escape = True
                continue

            if char == "'" and not in_double_quote:
                in_single_quote = not in_single_quote
            elif char == '"' and not in_single_quote:
                in_double_quote = not in_double_quote
            
            if in_single_quote or in_double_quote:
                continue

            if char == '{':
                depth += 1
            elif char == '}':
                depth -= 1
            
            if depth < 0:
                print(f"Extra closing brace at line {i+1}: {line.strip()}")
                return
        
        if depth == 0 and i > start_line - 1:
            print(f"Function ends at line {i+1}")
            return
            
    print(f"Missing {depth} closing braces. EOF reached.")

print("Checking sendCommunication...")
check_braces(178)
print("Checking class CommunicationService...")
check_braces(17)
