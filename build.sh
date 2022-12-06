#!/bin/bash

# Set the list of platforms to compile for
PLATFORMS="linux/amd64 windows/amd64"

# Set the name of the Go program to compile
PROGRAM_NAME="goaway"
rm -rf bin
mkdir bin
# Compile the Go program for each platform
for PLATFORM in $PLATFORMS; do
    GOOS=${PLATFORM%/*}
    GOARCH=${PLATFORM#*/}
    # Check if the platform is Windows and set the executable extension
    if [ "$GOOS" = "windows" ]; then
        GOOS=${PLATFORM%/*} GOARCH=${PLATFORM#*/} CGO_ENABLED=1 CC=x86_64-w64-mingw32-gcc CXX=x86_64-w64-mingw32-g++ go build -ldflags "-H=windowsgui" -x ./
        mv goaway.exe bin/${PROGRAM_NAME}-${GOOS}-${GOARCH}.exe
    else
        GOOS=${PLATFORM%/*} GOARCH=${PLATFORM#*/} CGO_ENABLED=1 go build -trimpath -o bin/${PROGRAM_NAME}-${GOOS}-${GOARCH}
    fi
  
done
