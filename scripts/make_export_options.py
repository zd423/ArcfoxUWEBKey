#!/usr/bin/env python3
"""生成 xcodebuild -exportArchive 需要的 ExportOptions.plist。

不把 plist 内联进 workflow，是为了避免 YAML 块标量里 heredoc 终止符
必须顶格、与 YAML 缩进冲突的问题。
"""
import os
import plistlib
import sys


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: make_export_options.py <output.plist>", file=sys.stderr)
        return 2

    team_id = os.environ.get("TEAM_ID", "").strip()
    profile_name = os.environ.get("PROFILE_NAME", "").strip()
    bundle_id = os.environ.get("BUNDLE_ID", "com.arcfox.passivekey").strip()
    method = os.environ.get("EXPORT_METHOD", "development").strip()

    if not team_id or not profile_name:
        print("TEAM_ID / PROFILE_NAME 未设置", file=sys.stderr)
        return 1

    options = {
        "method": method,
        "teamID": team_id,
        "signingStyle": "manual",
        "provisioningProfiles": {bundle_id: profile_name},
        "stripSwiftSymbols": True,
        "compileBitcode": False,
        "destination": "export",
    }

    with open(sys.argv[1], "wb") as fp:
        plistlib.dump(options, fp)

    print("wrote", sys.argv[1])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
