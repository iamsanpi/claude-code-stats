#!/bin/bash
# Generate Claude Code statistics
# Run: ./generate-stats.sh

set -e

CODE_DIR="$HOME/Documents/code"
OUTPUT_FILE="$(dirname "$0")/stats.json"

# Find all repos with Claude commits
REPOS=()
while IFS= read -r gitdir; do
    repo=$(dirname "$gitdir")
    count=$(git -C "$repo" log --all --oneline --grep="Co-Authored-By.*Claude" 2>/dev/null | wc -l | tr -d ' ')
    if [ "$count" -gt 0 ]; then
        REPOS+=("$repo")
    fi
done < <(find "$CODE_DIR" -name ".git" -type d 2>/dev/null)

# Generate JSON
echo "{"
echo "  \"generated\": \"$(date '+%Y-%m-%d %H:%M')\","

# Summary stats
total_projects=${#REPOS[@]}
total_commits=0
total_code=0
total_files=0

for repo in "${REPOS[@]}"; do
    commits=$(git -C "$repo" log --all --oneline --grep="Co-Authored-By.*Claude" 2>/dev/null | wc -l | tr -d ' ')
    total_commits=$((total_commits + commits))
done

# Run cloc for totals
cloc_output=$(cloc "${REPOS[@]}" --json --quiet --exclude-dir=node_modules,.next,dist,build,venv,.venv,__pycache__ 2>/dev/null)
total_code=$(echo "$cloc_output" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('SUM',{}).get('code',0))")
total_files=$(echo "$cloc_output" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('SUM',{}).get('nFiles',0))")

echo "  \"summary\": {"
echo "    \"projects\": $total_projects,"
echo "    \"commits\": $total_commits,"
echo "    \"code\": $total_code,"
echo "    \"files\": $total_files"
echo "  },"

# Projects detail
echo "  \"projects\": ["
first=true
for repo in "${REPOS[@]}"; do
    name=$(basename "$repo")
    commits=$(git -C "$repo" log --all --oneline --grep="Co-Authored-By.*Claude" 2>/dev/null | wc -l | tr -d ' ')

    proj_cloc=$(cloc "$repo" --json --quiet --exclude-dir=node_modules,.next,dist,build,venv,.venv,__pycache__ 2>/dev/null)
    code=$(echo "$proj_cloc" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('SUM',{}).get('code',0))")
    files=$(echo "$proj_cloc" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('SUM',{}).get('nFiles',0))")

    # Get main language
    lang=$(echo "$proj_cloc" | python3 -c "
import sys, json
d = json.load(sys.stdin)
langs = [(k, v.get('code', 0)) for k, v in d.items() if k not in ['header', 'SUM']]
if langs:
    print(max(langs, key=lambda x: x[1])[0])
else:
    print('Unknown')
")

    if [ "$first" = true ]; then
        first=false
    else
        echo ","
    fi
    echo -n "    {\"name\": \"$name\", \"commits\": $commits, \"files\": $files, \"code\": $code, \"language\": \"$lang\"}"
done
echo ""
echo "  ],"

# Languages
echo "  \"languages\": ["
echo "$cloc_output" | python3 -c "
import sys, json
d = json.load(sys.stdin)
total = d.get('SUM', {}).get('code', 1)
langs = [(k, v.get('code', 0)) for k, v in d.items() if k not in ['header', 'SUM']]
langs.sort(key=lambda x: -x[1])
for i, (name, code) in enumerate(langs[:8]):
    pct = round(code / total * 100, 1)
    comma = ',' if i < min(len(langs), 8) - 1 else ''
    print(f'    {{\"name\": \"{name}\", \"code\": {code}, \"percent\": {pct}}}{comma}')
"
echo "  ],"

# Recent commits
echo "  \"recentCommits\": ["
first=true
for repo in "${REPOS[@]}"; do
    name=$(basename "$repo")
    while IFS='|' read -r hash date msg; do
        if [ "$first" = true ]; then
            first=false
        else
            echo ","
        fi
        # Escape quotes in message
        msg=$(echo "$msg" | sed 's/"/\\"/g' | head -c 80)
        echo -n "    {\"hash\": \"$hash\", \"date\": \"$date\", \"message\": \"$msg\", \"project\": \"$name\"}"
    done < <(git -C "$repo" log --all --grep="Co-Authored-By.*Claude" --format="%h|%ad|%s" --date=short -5 2>/dev/null)
done | head -20
echo ""
echo "  ]"

echo "}"
