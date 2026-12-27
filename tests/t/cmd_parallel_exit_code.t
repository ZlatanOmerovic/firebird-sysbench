########################################################################
Exit code of custom commands, with and without parallel execution
########################################################################

  $ cat >$CRAMTMP/cmd.lua <<'EOF'
  > sysbench.cmdline.commands = {
  >   good = {function () end, sysbench.cmdline.PARALLEL_COMMAND},
  >   bad = {function () error("failed") end, sysbench.cmdline.PARALLEL_COMMAND},
  >   one_bad = {function () if sysbench.tid == 2 then error("failed") end end,
  >              sysbench.cmdline.PARALLEL_COMMAND},
  >   refused = {function () return false end, sysbench.cmdline.PARALLEL_COMMAND}
  > }
  > EOF

  $ for cmd in good bad one_bad refused; do
  >   for threads in 1 4; do
  >     rc=0; sysbench $CRAMTMP/cmd.lua --threads=$threads $cmd >/dev/null 2>&1 || rc=$?
  >     echo "$cmd threads=$threads: $rc"
  >   done
  > done
  good threads=1: 0
  good threads=4: 0
  bad threads=1: 1
  bad threads=4: 1
  one_bad threads=1: 0
  one_bad threads=4: 1
  refused threads=1: 1
  refused threads=4: 1
