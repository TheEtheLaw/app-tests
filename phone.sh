#!/bin/bash
# Unlocks what came in (in.bin), runs it, and sends back what it found, locked. The first run makes the lock. Then it waits a
# while for more (in.bin on the branch phone-in), so that a small change doesn't need a new Mac.
set -u
export N=${N:-1}
OUT=phone-out
[ "$N" = 1 ] || OUT=phone-out-$N
O=/opt/homebrew/opt/openssl@3/bin/openssl
[ -x "$O" ] || O=openssl
HERE=$PWD
# send BRANCH FILE: one file, on a branch of its own (each one takes the last one's place).
send() {
    local d
    d=$(mktemp -d)
    cp "$2" "$d/"
    (
        cd "$d" && git init -q -b x . && git add -A &&
            git -c user.name=check -c user.email=check@users.noreply.github.com commit -q -m "$1" &&
            git push -q -f "https://x-access-token:$TOKEN@github.com/$GITHUB_REPOSITORY.git" "x:$1"
    ) > /dev/null 2>&1 || echo "$1 didn't go"
}
if [ ! -f .lock/key.pem ]; then
    mkdir -p .lock
    "$O" req -x509 -newkey rsa:3072 -nodes -keyout .lock/key.pem -out .lock/lock.pem -subj /CN=check -days 90 2> /dev/null
    send phone-lock .lock/lock.pem
    echo "A new lock."
    exit 0
fi
[ -f in.bin ] || { echo "Nothing came."; exit 0; }
W="$RUNNER_TEMP/w"
mkdir -p "$W"
# back: what's found so far, locked, sent back.
back() {
    find out -name "*.mp4" -size +70M -delete 2> /dev/null # (GitHub takes no file over 100 MB)
    tar czf ../out.tgz --exclude '*.xcresult' out
    "$O" cms -encrypt -binary -aes-256-cbc -outform DER -in ../out.tgz -out ../out.bin ci/back.pem && send "$OUT" ../out.bin
}
export -f send back
export O OUT TOKEN
# once FILE: what's in it, on top of what was there.
once() {
    "$O" cms -decrypt -binary -inform DER -in "$1" -inkey "$HERE/.lock/key.pem" -out "$W.tgz" || { echo "It doesn't open."; return 1; }
    rm -rf "$W.new"
    mkdir "$W.new"
    tar xzf "$W.tgz" -C "$W.new"
    rsync -a --delete --exclude /build --exclude /out "$W.new/" "$W/"
    cd "$W" || return 1
    rm -rf out
    mkdir out
    bash ci/run.sh > out/all.txt 2>&1
    echo $? > out/done.txt
    back
    echo "$(date +%T) done: $(cat out/done.txt)"
    cd "$HERE" || return 1
}
last() { git ls-remote origin refs/heads/phone-in | cut -f1; }
SEEN=$(last)
once in.bin
[ -f "$W/out/none" ] && { echo "Nothing for this one."; exit 0; }
IDLE=0
while [ $SECONDS -lt 3200 ] && [ $IDLE -lt 900 ]; do
    NOW=$(last)
    if [ -n "$NOW" ] && [ "$NOW" != "$SEEN" ]; then
        SEEN=$NOW
        git fetch -q origin phone-in && git show FETCH_HEAD:in.bin > "$RUNNER_TEMP/more.bin" && once "$RUNNER_TEMP/more.bin"
        IDLE=0
    else
        sleep 8
        IDLE=$((IDLE + 8))
    fi
done
echo "That's it."
