#!/bin/sh
# Build or test FRAME for the simulator, printing only problems.
#   b.sh build                      the app
#   b.sh prep                       app + tests, once
#   b.sh run Class [Class...]       run already-built tests (no compiling)
#   b.sh test Class [Class...]      both
# LOG=name keeps parallel runs' logs apart. SIM=udid picks another simulator.
cd "$(dirname "$0")/.." ; A=$1; shift; T=""; for c in "$@"; do T="$T -only-testing:FRAMETests/$c"; done
case $A in prep) A=build-for-testing;; run) A=test-without-building;; esac
L=${TMPDIR:-/tmp}/frame-${LOG:-build}.log
xcodebuild $A -project FRAME.xcodeproj -scheme FRAME -configuration Debug -destination "platform=iOS Simulator,id=${SIM:-5A6801D0-16A4-41FB-9917-D7D74121A730}" -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile -skipMacroValidation -skipPackagePluginValidation -derivedDataPath .build/DerivedData-trailers -clonedSourcePackagesDirPath .build/SourcePackages $T > $L 2>&1
grep -E "error:|warning: .*Frillion|Executed|\*\* |failed \(" $L | sort -u | head -${LINES_MAX:-40}
