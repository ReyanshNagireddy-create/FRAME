#!/bin/sh
# Renders FRILLION stage frames on the Mac. Usage: render.sh "scene@seconds,scene@seconds" out.png [scale] [w h]
cd "$(dirname "$0")" && S=../../FRAME/Frillion/Rendering && B=${TMPDIR:-/tmp}/frillion-stage && mkdir -p "$B"
swiftc -O -swift-version 5 -o "$B/render" main.swift DevScenes.swift $S/StageShaders.swift $S/StageMeshes.swift $S/StageParts.swift $S/StageRenderer.swift $S/StageDirector.swift 2>&1 | grep -E "error" ; "$B/render" "$@"
