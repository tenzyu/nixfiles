set -eu
bin=${1:?pass the Nix-built agenttransfer binary}
client=$(dirname "$0")/client.sh
umask 077
tmp=$(mktemp -d /tmp/drive.XXXXXXXX)
export RUNTIME_DIRECTORY=$tmp DATA_DIR=$tmp/data ACCOUNTS=true ADMIN_TOKEN=$(python3 -c 'import secrets; print(secrets.token_hex(32))') HTTP_ADDR=127.0.0.1:18446 BEHIND_PROXY=true SMTP_ADDR=off PUBLIC_URL=http://127.0.0.1:18446 OPEN_SIGNUP=false STORAGE_QUOTA=128MB
export DRIVE_SANDBOX_UID=$(id -u)
start(){
 "$bin" serve >"$tmp/log" 2>&1 &
 pid=$!
 for i in {1..80}; do if curl -fsS "$PUBLIC_URL/login" >/dev/null 2>&1;then return;fi;sleep .1;done
 grep -iE 'error|failed|invalid|required' "$tmp/log" | head
 exit 1
}
trap 'kill "$pid" 2>/dev/null || true; rm -rf "$tmp"' EXIT
start
web(){ curl -sS -c "$tmp/jar" -b "$tmp/jar" "$PUBLIC_URL$1" "${@:2}"; }
test "$(web /mcp -X POST -o /dev/null -w '%{http_code}')" = 404
test "$(web /static/site/account.js -o /dev/null -w '%{http_code}')" = 200
echo web-ok
curl -fsS --unix-socket "$tmp/admin.sock" -H "Authorization: Bearer $ADMIN_TOKEN" -H 'Content-Type: application/json' -d '{"email":"probe@example.org","handle":"probe","password":"isolated-test-1234"}' http://localhost/v1/admin/accounts >/dev/null
web /login -d 'email=probe%40example.org&password=isolated-test-1234' >/dev/null
csrf=$(web /account |sed -n 's/.*data-csrf="\([^"]*\)".*/\1/p')
test -n "$csrf"
echo login-ok
for key in chat sandbox;do
 web /account/agents -d "csrf=$csrf&tag=$key" >"$tmp/$key"
 token=$(grep -oE 'at_live_[a-zA-Z0-9_-]+' "$tmp/$key"|head -1)
 test -n "$token"
 if test "$key" = chat;then export DRIVE_CHAT_KEY=$token;else export DRIVE_SANDBOX_KEY=$token;fi
done
echo keys-ok
kill "$pid";wait "$pid" || true
start
sock(){ curl -fsS --unix-socket "$tmp/$1.sock" "http://localhost$2" "${@:3}"; }
sha=$(printf probe|sha256sum|cut -d' ' -f1)
sock bridge/sandbox /v1/files -X PUT -d probe |grep -q "$sha"
test "$(sock bridge/sandbox /v1/files/$sha/content)" = probe
sed "s|/run/neko-drive/|$tmp/bridge/|" "$client" >"$tmp/client"
bash "$tmp/client" get "$sha" "$tmp/file"
test "$(cat "$tmp/file")" = probe
if bash "$tmp/client" get "$sha" "$tmp/file" 2>/dev/null; then exit 1; fi
echo sandbox-ok
rpc(){ sock chat /mcp -H "Authorization: Bearer ignored" -H 'Content-Type: application/json' -d "$1"; }
rpc '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}'|grep -q 'openai/fileParams'
rpc '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"list_files","arguments":{}}}'|grep -q "$sha"
rpc '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"get_link","arguments":{}}}'|grep -q 'unknown tool'
echo chat-ok
kill "$pid";wait "$pid" || true
start
test "$(sock bridge/sandbox /v1/files/$sha/content)" = probe
echo persistence-ok
kill "$pid";wait "$pid" || true
export DRIVE_SANDBOX_UID=$(( $(id -u) + 1 ))
start
test -S "$tmp/bridge/sandbox.sock"
if sock bridge/sandbox /v1/files >/dev/null 2>&1;then exit 1;fi
echo uid-denied
