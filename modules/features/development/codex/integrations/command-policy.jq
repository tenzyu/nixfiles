def calls:
  .Stmts[] |
  recurse(
    if .Cmd.Type == "BinaryCmd" and (.Cmd.Op == "&&" or .Cmd.Op == "||")
    then .Cmd.X, .Cmd.Y
    elif .Cmd.Type == "Subshell" or .Cmd.Type == "Block"
    then .Cmd.Stmts[]
    else empty end
  ) | select(.Cmd.Type == "CallExpr");

def literal:
  .Parts[] | if .Type == "DblQuoted" then .Parts[] else . end
  | select(.Type == "Lit" or .Type == "SglQuoted") | .Value;

if [calls | .Cmd.Assigns[]? | .Value? | objects | literal
    | select(test("^/nix/store/[0-9abcdfghijklmnpqrsvwxyz]{32}-"))] | length >= 2
then "Use nix shell .#git .#delta -c COMMAND or nix build -o DIR/name .#name. For pinned inputs, save nix flake archive --dry-run --json once and query .inputs[\"NAME\"].path with jq."
else empty end
