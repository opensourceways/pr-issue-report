#!/bin/bash

# Jenkins job script for the BoostKit community wide PR/Issue summary
# (community level report for the QA SIG maintainers, separate from the weekly per-reviewer mails)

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

# Select the active community (see communities.yaml). The QA report runs in its own
# working directory (boostkit-qa/, see qa_report.workdir) so it can run side by side
# with the weekly BoostKit job and the docs report without touching their directories.
export COMMUNITY=boostkit
WORKDIR=boostkit-qa

# GitCode API access token (required for the boostkit data source)
if [[ -z "$GITCODE_TOKEN" ]]; then
    echo "ERROR: GITCODE_TOKEN is required (GitCode API access for boostkit)."
    exit 1
fi

# Test mode settings (test_output lives inside the per-community directory)
if [[ "$DRY_RUN" == "true" ]]; then
    rm -rf "$WORKDIR/test_output"
fi

# Reply-To for unsubscribe emails
export email_reply_to="${email_reply_to:-huanglei227@h-partners.com}"

# Run the QA statistics (one run sends two emails: community wide PR report + Issue report).
# Wednesday builds carry the closure trend (two Wednesday-to-Wednesday weeks); Friday builds
# send the plain PR/Issue reminder without any statistics. The weekday is detected in the
# script (UTC+8); tick the QA_CLOSURE_TREND boolean build parameter to force the trend on a
# manual run (for a preview outside Wednesday). Leave it unchecked for scheduled builds.
python3 qa_statistics.py

# Archive test output when DRY_RUN is enabled
if [[ "$DRY_RUN" == "true" ]]; then
    tar -czf test_output.tar.gz -C "$WORKDIR" test_output/
    echo "Test HTML files generated in $WORKDIR/test_output/"
fi
