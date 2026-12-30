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

def literal(index):
  .Parts[index] | if .Type == "DblQuoted" then .Parts[index] else . end
  | select(.Type == "Lit" or .Type == "SglQuoted") | .Value;

def argv:
  (.Args // []) | map([.Parts[] | if .Type == "DblQuoted" then .Parts[] else . end
    | if .Type == "Lit" or .Type == "SglQuoted" then .Value else "\u0000" end] | join(""));
def commands: .. | objects | select(.Type == "CallExpr") | argv;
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
  .[0:2] == ["sed","-n"] or .[0] == "jq" or .[0:2] == ["nix","eval"] or
  any(.[]; test("^--(json|jq|porcelain|message-format=json[^ ]*)(=|$)")) or
  (.[0] == "cat" and any(.[]; endswith(".json")));

if [calls | .Cmd.Assigns[]? | .Value? | objects | literal(0)
    | select(test("^/nix/store/[0-9abcdfghijklmnpqrsvwxyz]{32}-"))] | length >= 2
then "Use nix shell .#git .#delta -c COMMAND or nix build -o DIR/name .#name. For pinned inputs, save nix flake archive --dry-run --json once and query .inputs[\"NAME\"].path with jq."
elif any(calls | select(.Redirs == null and .Cmd.Args[0].Parts[0].Value == "cat")
         | .Cmd.Args[1:][] | literal(-1); test("[.](log|jsonl)$"))
then "Select log lines with rg -n or tail -n 40. For byte-exact input use a file argument or redirection."
elif any(commands | git_args; .[0] == "add" and any(.[]; . == "--all" or test("^-[a-zA-Z]*A")))
then "Stage reviewed paths with git add -- FILE."
elif any(commands | git_args; .[0] == "commit" and any(.[]; . == "--no-verify" or . == "-n"))
then "Run git commit with verification enabled."
elif any(commands | git_args; unsafe_push)
then "Use a fast-forward git push to main or master."
elif any(calls | select(.Redirs == null) | .Cmd | argv; . == ["rg","."] or . == ["rg",".*"] or
         . == ["grep","-R",".","."] or . == ["grep","-r",".","."])
then "Scope the search to an identifier or path. Use rg --files for names."
elif any(commands; raw) then "bypass"
else empty end
