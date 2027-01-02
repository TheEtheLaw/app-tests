#!/bin/bash
# Unlocks what came in (in.bin), runs it, and sends back what it found, locked. The first run makes the lock.
set -u
O=/opt/homebrew/opt/openssl@3/bin/openssl
[ -x "$O" ] || O=openssl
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
"$O" cms -decrypt -binary -inform DER -in in.bin -inkey .lock/key.pem -out "$W/in.tgz" || { echo "It doesn't open."; exit 1; }
tar xzf "$W/in.tgz" -C "$W"
cd "$W" || exit 1
# back: what's found so far, locked, sent back.
back() {
    tar czf out.tgz out
    "$O" cms -encrypt -binary -aes-256-cbc -outform DER -in out.tgz -out out.bin ci/back.pem && send phone-out out.bin
}
mkdir -p out
export -f send back
export O TOKEN
bash ci/run.sh > out/all.txt 2>&1
GOOD=$?
echo "$GOOD" > out/done.txt
back
[ $GOOD = 0 ] && echo "All good." || echo "Something's not right."
exit $GOOD
