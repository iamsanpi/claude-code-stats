#!/usr/bin/env python3
"""Generate Claude Code statistics as JSON"""

import json
import os
import subprocess
from datetime import datetime
from pathlib import Path

CODE_DIR = Path.home() / "Documents" / "code"
SCRIPT_DIR = Path(__file__).parent
OUTPUT_FILE = SCRIPT_DIR / "stats.json"


def run(cmd, cwd=None):
    """Run command and return output"""
    result = subprocess.run(cmd, shell=True, capture_output=True, text=True, cwd=cwd)
    return result.stdout.strip()


def find_claude_repos():
    """Find all repos with Claude commits"""
    repos = []
    for gitdir in CODE_DIR.glob("*/.git"):
        repo = gitdir.parent
        count = run(
            'git log --all --oneline --grep="Co-Authored-By.*Claude" 2>/dev/null | wc -l',
            cwd=repo
        )
        if int(count.strip()) > 0:
            repos.append(repo)
    return repos


def get_cloc_stats(paths):
    """Run cloc and return parsed JSON"""
    paths_str = " ".join(f'"{p}"' for p in paths)
    output = run(
        f"cloc {paths_str} --json --quiet --exclude-dir=node_modules,.next,dist,build,venv,.venv,__pycache__"
    )
    try:
        return json.loads(output)
    except json.JSONDecodeError:
        return {}


def main():
    repos = find_claude_repos()
    print(f"Found {len(repos)} repos with Claude commits")

    # Get overall cloc stats
    overall_cloc = get_cloc_stats(repos)

    # Summary
    total_commits = 0
    for repo in repos:
        count = run(
            'git log --all --oneline --grep="Co-Authored-By.*Claude" 2>/dev/null | wc -l',
            cwd=repo
        )
        total_commits += int(count.strip())

    summary = {
        "projects": len(repos),
        "commits": total_commits,
        "code": overall_cloc.get("SUM", {}).get("code", 0),
        "files": overall_cloc.get("SUM", {}).get("nFiles", 0),
    }

    # Projects detail
    projects = []
    for repo in repos:
        name = repo.name
        commits = int(run(
            'git log --all --oneline --grep="Co-Authored-By.*Claude" 2>/dev/null | wc -l',
            cwd=repo
        ).strip())

        proj_cloc = get_cloc_stats([repo])

        # Find main language
        langs = [
            (k, v.get("code", 0))
            for k, v in proj_cloc.items()
            if k not in ["header", "SUM"]
        ]
        main_lang = max(langs, key=lambda x: x[1])[0] if langs else "Unknown"

        projects.append({
            "name": name,
            "commits": commits,
            "files": proj_cloc.get("SUM", {}).get("nFiles", 0),
            "code": proj_cloc.get("SUM", {}).get("code", 0),
            "language": main_lang,
        })

    # Sort by code lines
    projects.sort(key=lambda x: -x["code"])

    # Languages
    total_code = overall_cloc.get("SUM", {}).get("code", 1)
    languages = []
    for lang, data in overall_cloc.items():
        if lang in ["header", "SUM"]:
            continue
        code = data.get("code", 0)
        languages.append({
            "name": lang,
            "code": code,
            "percent": round(code / total_code * 100, 1),
        })
    languages.sort(key=lambda x: -x["code"])
    languages = languages[:8]  # Top 8

    # Recent commits
    recent_commits = []
    for repo in repos:
        output = run(
            'git log --all --grep="Co-Authored-By.*Claude" --format="%h|%ad|%s" --date=short -5 2>/dev/null',
            cwd=repo
        )
        for line in output.split("\n"):
            if "|" in line:
                parts = line.split("|", 2)
                if len(parts) == 3:
                    recent_commits.append({
                        "hash": parts[0],
                        "date": parts[1],
                        "message": parts[2][:80],
                        "project": repo.name,
                    })

    # Sort by date and take top 10
    recent_commits.sort(key=lambda x: x["date"], reverse=True)
    recent_commits = recent_commits[:10]

    # Build output
    data = {
        "generated": datetime.now().strftime("%Y-%m-%d %H:%M"),
        "summary": summary,
        "projects": projects,
        "languages": languages,
        "recentCommits": recent_commits,
    }

    # Write JSON
    with open(OUTPUT_FILE, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)

    print(f"Stats written to {OUTPUT_FILE}")
    print(f"  Projects: {summary['projects']}")
    print(f"  Commits: {summary['commits']}")
    print(f"  Code: {summary['code']:,} lines")


if __name__ == "__main__":
    main()
