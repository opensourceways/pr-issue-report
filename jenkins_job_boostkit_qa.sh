#!/bin/bash

# Jenkins job script for the BoostKit community wide PR/Issue summary
# (community level report for the QA SIG maintainers, separate from the weekly per-reviewer mails)

# Exit on any error
set -e

# Initialize or update git repository
REPO_URL=https://github.com/opensourceways/pr-issue-report.git
BRANCH=lei_dev
if [[ ! -d .git ]]; then
    git init &> /dev/null
    git remote add origin "$REPO_URL"
    git config http.retry 2
    git fetch --depth=1 origin "$BRANCH" || exit 1
    git checkout -b "$BRANCH" "origin/$BRANCH" || exit 1
else
    git remote set-url origin "$REPO_URL"
    git config http.retry 2
    git fetch origin --recurse-submodules=no --progress --prune
    git reset --hard "origin/$BRANCH"
fi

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
