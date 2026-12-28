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

if [calls | .Cmd.Assigns[]? | .Value? | objects | literal(0)
    | select(test("^/nix/store/[0-9abcdfghijklmnpqrsvwxyz]{32}-"))] | length >= 2
then "Use nix shell .#git .#delta -c COMMAND or nix build -o DIR/name .#name. For pinned inputs, save nix flake archive --dry-run --json once and query .inputs[\"NAME\"].path with jq."
elif any(calls | select(.Redirs == null and .Cmd.Args[0].Parts[0].Value == "cat")
         | .Cmd.Args[1:][] | literal(-1); test("[.](log|jsonl)$"))
then "Select log lines with rg -n or tail -n 40. For byte-exact input use a file argument or redirection."
else empty end
