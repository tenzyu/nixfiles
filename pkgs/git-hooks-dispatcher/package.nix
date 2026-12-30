{
  withPackageTest,
  runCommand,
  python3,
  gitMinimal,
  ...
}:
withPackageTest "git-hooks-dispatcher" ./test.nix (runCommand "git-hooks-dispatcher" {} ''
  mkdir -p "$out/hooks"
  substitute ${./dispatch.py} "$out/dispatch" \
    --replace-fail '@python@' '${python3.interpreter}' \
    --replace-fail '@git@' '${gitMinimal}/bin/git' \
    --replace-fail '@checkout@' '${../../lib/agent_index}'
  chmod +x "$out/dispatch"
  for hook in applypatch-msg pre-applypatch post-applypatch pre-commit pre-merge-commit \
    prepare-commit-msg commit-msg post-commit pre-rebase post-checkout post-merge \
    pre-push pre-receive update proc-receive post-receive post-update push-to-checkout \
    reference-transaction pre-auto-gc post-rewrite sendemail-validate fsmonitor-watchman p4-changelist \
    p4-prepare-changelist p4-post-changelist p4-pre-submit post-index-change; do
    ln -s ../dispatch "$out/hooks/$hook"
  done
'')
