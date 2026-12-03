#!/bin/bash

# Jenkins job script for BoostKit PR/Issue statistics weekly report

# Exit on any error
set -e

# Initialize or update git repository
# GitCode is the primary source for the domestic CI node; GitHub stays as a fallback.
GITCODE_URL=${GITCODE_URL:-https://gitcode.com/lei0308/pr-statistics-report.git}
GITHUB_URL=${GITHUB_URL:-https://github.com/opensourceways/pr-issue-report.git}
REPO_URL=${REPO_URL:-$GITCODE_URL}
BRANCH=${BRANCH:-prod}

# The node occasionally sees HTTP/2 resets from GitHub; HTTP/1.1 is more stable
git config --global http.version HTTP/1.1 || true
git config --global http.lowSpeedLimit 1000 || true
git config --global http.lowSpeedTime 60 || true

fetch_branch() {
    local url=$1
    [[ -d .git ]] || git init &> /dev/null
    git remote set-url origin "$url" 2>/dev/null || git remote add origin "$url"
    git fetch --depth=1 origin "$BRANCH"
}

if ! fetch_branch "$REPO_URL"; then
    echo "WARNING: fetch from $REPO_URL failed, falling back to $GITHUB_URL"
    fetch_branch "$GITHUB_URL" || { echo "ERROR: cannot fetch $BRANCH"; exit 1; }
fi
git checkout -B "$BRANCH" FETCH_HEAD

# Print current commit for debugging
echo "Current commit: $(git rev-parse --short HEAD)"

# Drop the archive of a previous build: git reset --hard leaves untracked files alone,
# so a non-DRY_RUN build would otherwise upload stale test HTML as an artifact
rm -f test_output.tar.gz

# Load Python 3.11 environment
source python3.11.env.sh

# Install dependencies with mirror (PyPI blocked on this node)
pip install -r requirements.txt -i https://pypi.tuna.tsinghua.edu.cn/simple -q

# Select the active community (see communities.yaml)
export COMMUNITY=boostkit

# GitCode API access token (required for the boostkit data source)
if [[ -z "$GITCODE_TOKEN" ]]; then
    echo "ERROR: GITCODE_TOKEN is required (GitCode API access for boostkit)."
    exit 1
fi

# Test mode settings (test_output lives inside the per-community directory)
if [[ "$DRY_RUN" == "true" ]]; then
    rm -rf "$COMMUNITY/test_output"
fi

# Reply-To for unsubscribe emails
export email_reply_to="${email_reply_to:-huanglei227@h-partners.com}"

# Run statistics. REPORT_ONLY=pr|issue reruns a single report; use it to resend a
# failed Issue report without sending the PR report to everyone a second time.
REPORT_ONLY=${REPORT_ONLY:-all}
case "$REPORT_ONLY" in
    all)   python3 pr_statistics.py; python3 issue_statistics.py ;;
    pr)    python3 pr_statistics.py ;;
    issue) python3 issue_statistics.py ;;
    *)     echo "ERROR: REPORT_ONLY must be one of all|pr|issue"; exit 1 ;;
esac

# Archive test output when DRY_RUN is enabled
if [[ "$DRY_RUN" == "true" ]]; then
    tar -czf test_output.tar.gz -C "$COMMUNITY" test_output/
    echo "Test HTML files generated in $COMMUNITY/test_output/"
fi
