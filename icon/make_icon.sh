#/bin/sh

# if [ -z "$HOME/go" ]; then
#     echo GOPATH environment variable not set
#     exit
# fi

if [ ! -e "$HOME/go/bin/2goarray" ]; then
    echo "Installing 2goarray..."
    go install github.com/cratonica/2goarray@latest
    if [ $? -ne 0 ]; then
        echo Failure executing go get github.com/cratonica/2goarray
        exit
    fi
fi

if [ -z "$1" ]; then
    echo Please specify a PNG file
    exit
fi

if [ ! -f "$1" ]; then
    echo $1 is not a valid file
    exit
fi    

# remove the extension from the filename if it exists and add unix.go
TMP_ICONNAME=$1
if [ "${TMP_ICONNAME##*.}" = "png" ]; then
    TMP_ICONNAME=${TMP_ICONNAME%.*}
fi
OUTPUT=${TMP_ICONNAME}unix.go
echo Generating $OUTPUT
echo "//+build linux darwin" > $OUTPUT
echo >> $OUTPUT
cat "$1" | $HOME/go/bin/2goarray Data${TMP_ICONNAME} icon >> $OUTPUT
if [ $? -ne 0 ]; then
    echo Failure generating $OUTPUT
    exit
fi


OUTPUT=${TMP_ICONNAME}win.go
echo Generating $OUTPUT
echo "//+build windows" > $OUTPUT
echo >> $OUTPUT
cat "$1" | $HOME/go/bin/2goarray Data${TMP_ICONNAME} icon >> $OUTPUT
if [ $? -ne 0 ]; then
    echo Failure generating $OUTPUT
    exit
fi
echo Finished
