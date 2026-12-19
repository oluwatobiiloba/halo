#!/bin/zsh
# Visual check of the lid logo. Watch the back of the lid (a mirror or a phone camera helps).
# Every step is announced out loud. At the end Apple's curves, fade and mode 2 are restored.
set -e
here=${0:A:h}
bin=${TMPDIR:-/tmp}/halo-logo-probe
swiftc -O "$here/logo-probe.swift" -o "$bin" 2>/dev/null

step() { echo "\n== $1"; say "$1"; sleep 1; }

step "Test 1. Four fast blinks."
"$bin" blink 4 0.1 0.5 0.5 >/dev/null

step "Test 2. Two slow breaths."
"$bin" blink 2 2.0 2.5 2.5 >/dev/null

step "Test 3. Brightness steps. Dim, medium, bright, maximum."
"$bin" level 15 60 150 400 | grep -E '^level|AppliedNits' | awk '/^level/{print; n=0; next} {n++; if (n==8) print "   ", $4}'

step "Done. Restored Apple defaults."
"$bin" state | tail -1
