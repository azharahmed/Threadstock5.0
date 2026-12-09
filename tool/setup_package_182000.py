#!/usr/bin/env python3
"""
ThreadStock 5.0 - Setup review package 20261019_182000
Copies reviewed sources, tests, tools, and unmodified documentation from 20261019_180000.
"""

import os
import shutil

BASE_DIR = r"d:\Threadstock5.0"
SRC_PACKAGE = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "20261019_180000")
DEST_PACKAGE = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "20261019_182000")

def main():
    os.makedirs(DEST_PACKAGE, exist_ok=True)
    os.makedirs(os.path.join(DEST_PACKAGE, "sources"), exist_ok=True)
    os.makedirs(os.path.join(DEST_PACKAGE, "tests"), exist_ok=True)
    os.makedirs(os.path.join(DEST_PACKAGE, "tools"), exist_ok=True)

    # Copy sources, tests, tools
    for item in os.listdir(os.path.join(SRC_PACKAGE, "sources")):
        shutil.copy2(os.path.join(SRC_PACKAGE, "sources", item), os.path.join(DEST_PACKAGE, "sources", item))
    for item in os.listdir(os.path.join(SRC_PACKAGE, "tests")):
        shutil.copy2(os.path.join(SRC_PACKAGE, "tests", item), os.path.join(DEST_PACKAGE, "tests", item))
    for item in os.listdir(os.path.join(SRC_PACKAGE, "tools")):
        shutil.copy2(os.path.join(SRC_PACKAGE, "tools", item), os.path.join(DEST_PACKAGE, "tools", item))

    # Copy unchanged documents
    unchanged_docs = [
        "AUTHENTICATION_HANDOFF_AND_SESSION_ANALYSIS.md",
        "BUILD_EVIDENCE.md",
        "FOCUSED_VERIFICATION_MODE_DIFFS.patch",
        "QA_STATUS_AND_HANDOVER.md",
        "TIER_A_ACCEPTANCE_DECISION.md",
        "TIER_B_ENFORCEABLE_VERIFICATION_MODE.md",
        "TIER_B_OFFLINE_PROTECTION_TEST_REPORT.md",
    ]
    for doc in unchanged_docs:
        shutil.copy2(os.path.join(SRC_PACKAGE, doc), os.path.join(DEST_PACKAGE, doc))

    print(f"Copied base artifacts from {SRC_PACKAGE} to {DEST_PACKAGE}")

if __name__ == "__main__":
    main()
