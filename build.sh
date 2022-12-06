#!/bin/bash

# Set the list of platforms to compile for
PLATFORMS="darwin/amd64 linux/amd64 windows/amd64"

# Set the name of the Go program to compile
PROGRAM_NAME="goaway"

# Compile the Go program for each platform
for PLATFORM in $PLATFORMS; do
  GOOS=${PLATFORM%/*}
  GOARCH=${PLATFORM#*/}
  # Check if the platform is Windows and set the executable extension
if [ "$GOOS" = "windows" ]; then
    EXT=".exe"
else
    EXT=""
fi
  go build -o bin/${PROGRAM_NAME}-${GOOS}-${GOARCH}${EXT} -trimpath
done
