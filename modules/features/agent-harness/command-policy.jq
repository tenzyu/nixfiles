def calls:
  .Stmts[]? |
  recurse(
    if .Redirs != null then empty
    elif .Cmd.Type == "BinaryCmd" and (.Cmd.Op == "&&" or .Cmd.Op == "||")
    then .Cmd.X, .Cmd.Y
    elif .Cmd.Type == "Subshell" or .Cmd.Type == "Block"
    then .Cmd.Stmts[]
    else empty end
  ) | select(.Cmd.Type == "CallExpr");

def unredirected_calls: calls | select(.Redirs == null);

def literal(index):
  .Parts[index] | if .Type == "DblQuoted" then .Parts[index] else . end
  | select(.Type == "Lit" or .Type == "SglQuoted") | .Value;

def argv:
  (.Args // []) | map([.Parts[] | if .Type == "DblQuoted" then .Parts[] else . end
    | if .Type == "Lit" or .Type == "SglQuoted" then .Value else "\u0000" end] | join(""));
def commands: .. | objects | select(.Type == "CallExpr") | argv;
def program: (.[0] // "") | split("/") | last;
def skip_options($takes_value):
  until(length == 0 or (.[0] | startswith("-") | not);
    if .[0] == "--" then .[1:]
    elif .[0] as $flag | $takes_value | index($flag)
    then .[2:] else .[1:] end);
def executable:
  if length == 0 then empty
  elif (program | IN("env", "systemd-run", "nice", "sudo", "time")) then
    (if program == "env" then ["-u", "--unset", "-C", "--chdir"]
     elif program == "systemd-run" then ["-p", "--property", "--unit", "--slice", "--setenv"]
     elif program == "sudo" then ["-u", "--user", "-g", "--group"]
     elif program == "nice" then ["-n", "--adjustment"]
     else ["-f", "--format", "-o", "--output"] end) as $options |
    .[1:] | skip_options($options) |
    until(length == 0 or (.[0] | test("^[A-Za-z_][A-Za-z_0-9]*=") | not); .[1:]) | executable
  elif (program | IN("command", "exec", "nohup")) then
    if (program == "command" and (.[1] | IN("-v", "-V"))) then empty
    else .[1:] | skip_options(["-a"]) | executable end
  elif program == "timeout" then .[1:] | skip_options(["-s", "--signal", "-k", "--kill-after"]) | .[1:] | executable
  elif program == "rtk" and (.[1] | IN("bypass", "proxy")) then .[2:] | executable
  elif program == "nix" and (.[1] // "" | startswith("-")) then
    if .[1] == "--option" then [.[0]] + .[4:] | executable
    else [.[0]] + (.[1:] | skip_options(["--store", "--extra-experimental-features"])) | executable end
  elif program == "nix" and (.[1] | IN("shell", "develop")) then
    ([index("-c"), index("--command")] | map(select(. != null)) | min) as $pos |
    if $pos then .[$pos+1:] | executable else empty end
  else . end;
def forbidden:
  executable | (program == "nix-eval-jobs" or
    (program == "nix" and .[1] == "run" and (.[2] // "" | test("(^|#|[.])nix-eval-jobs$"))) or
    (program == "iets" and .[1] == "nix-eval-jobs"));

def git_args:
  select(.[0] == "git") | .[1:] |
  until(length == 0 or (.[0] | startswith("-") | not);
    if (.[0] == "-C" or .[0] == "-c" or .[0] == "--git-dir" or .[0] == "--work-tree")
    then .[2:] else .[1:] end) | .[:index("--")];
def unsafe_push:
  .[0] == "push" and
  ((any(.[]; . == "--force" or test("^-[a-zA-Z]*f")) and
    any(.[]; test("(^|:)(refs/heads/)?(main|master)$"))) or
    any(.[]; test("^[+](.*:)?(refs/heads/)?(main|master)$")));
def raw:
  program == "rtk" or
  any(executable; program == "rtk" or
    any(git_args; .[0] | IN("diff", "show", "diff-tree", "diff-index", "diff-files", "format-patch")) or
    (.[0] == "git" and any(.[]; . == "-p" or . == "--patch"))) or
  .[0:2] == ["sed","-n"] or .[0] == "jq" or .[0:2] == ["nix","eval"] or
  any(.[]; test("^--(json|jq|porcelain|message-format=json[^ ]*)(=|$)")) or
  (.[0] == "cat" and any(.[]; endswith(".json")));

if $ARGS.named.mode == "scripts" then
  commands | executable | select(program | IN("bash","sh","zsh","dash")) |
  select(.[1] // "" | test("^-[a-zA-Z]*c$")) | .[2] | strings | select(contains("nix-eval-jobs"))
elif any(commands; forbidden)
then "nix-eval-jobs は GC_DONT_GC=1 でメモリを解放せず OOM やスワップ詰まりを招くため使用禁止です。just eval-checks、just check または単一の nix eval を使ってください。"
elif $ARGS.named.mode == "nested" then empty
elif [calls | .Cmd.Assigns[]? | .Value? | objects | literal(0)
    | select(test("^/nix/store/[0-9abcdfghijklmnpqrsvwxyz]{32}-"))] | length >= 2
then "Use nix shell .#git .#delta -c COMMAND or nix build -o DIR/name .#name. For pinned inputs, save nix flake archive --dry-run --json once and query .inputs[\"NAME\"].path with jq."
elif any(unredirected_calls | select(.Cmd.Args[0].Parts[0].Value == "cat")
         | .Cmd.Args[1:][] | literal(-1); test("[.](log|jsonl)$"))
then "Select log lines with rg -n or tail -n 40. For byte-exact input use a file argument or redirection."
elif any(commands | git_args; .[0] == "add" and any(.[]; . == "--all" or test("^-[a-zA-Z]*A")))
then "Stage reviewed paths with git add -- FILE."
elif any(commands | git_args; .[0] == "commit" and any(.[]; . == "--no-verify" or . == "-n"))
then "Run git commit with verification enabled."
elif any(commands | git_args; unsafe_push)
then "Use a fast-forward git push to main or master."
elif any(unredirected_calls | .Cmd | argv; . == ["rg","."] or . == ["rg",".*"] or
         . == ["grep","-R",".","."] or . == ["grep","-r",".","."])
then "Scope the search to an identifier or path. Use rg --files for names."
elif any(commands; raw) then "bypass"
else empty end
