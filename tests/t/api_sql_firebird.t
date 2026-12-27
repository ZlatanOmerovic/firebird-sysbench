########################################################################
SQL Lua API + Firebird tests
########################################################################

  $ . ${SBTEST_INCDIR}/firebird_common.sh

  $ SB_ARGS="--verbosity=1 --events=1 $DB_DRIVER_ARGS $CRAMTMP/api_sql.lua"

########################################################################
# Basic driver info and bulk insert
########################################################################
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > function event()
  >   local drv = sysbench.sql.driver()
  >   local con = drv:connect()
  >   local inspect = require("inspect")
  >   print("drv:name() = " .. drv:name())
  >   print("SQL types:")
  >   print(inspect(sysbench.sql.type))
  >   print('--')
  >   print("SQL error codes:")
  >   print(inspect(sysbench.sql.error))
  >   print('--')
  >   local e, m = pcall(sysbench.sql.driver, "non-existing")
  >   print(m)
  > end
  > EOF
  $ sysbench $SB_ARGS run
  drv:name() = firebird
  SQL types:
  {
    BIGINT = 4,
    CHAR = 11,
    DATE = 8,
    DATETIME = 9,
    DOUBLE = 6,
    FLOAT = 5,
    INT = 3,
    NONE = 0,
    SMALLINT = 2,
    TIME = 7,
    TIMESTAMP = 10,
    TINYINT = 1,
    VARCHAR = 12
  }
  --
  SQL error codes:
  {
    FATAL = 2,
    IGNORABLE = 1,
    NONE = 0
  }
  --
  FATAL: invalid database driver name: 'non-existing'
  failed to initialize the DB driver

########################################################################
# Bulk insert and query_row
########################################################################
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > function event()
  >   local drv = sysbench.sql.driver()
  >   local con = drv:connect()
  >   con:query("EXECUTE BLOCK AS BEGIN IF (EXISTS(SELECT 1 FROM RDB$RELATIONS WHERE RDB$RELATION_NAME='T')) THEN EXECUTE STATEMENT 'DROP TABLE T'; END")
  >   con:query("CREATE TABLE t(a INT NOT NULL)")
  >   con:bulk_insert_init("INSERT INTO t VALUES")
  >   for i = 1,100 do
  >     con:bulk_insert_next(string.format("(%d)", i))
  >   end
  >   con:bulk_insert_done()
  >   print(con:query_row("SELECT COUNT(DISTINCT a) FROM t"))
  >   con:query("DROP TABLE t")
  > end
  > EOF
  $ sysbench $SB_ARGS run
  100

########################################################################
# SELECT with NULLs and fetch_row
########################################################################
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > function event()
  >   local drv = sysbench.sql.driver()
  >   local con = drv:connect()
  >   con:query("EXECUTE BLOCK AS BEGIN IF (EXISTS(SELECT 1 FROM RDB$RELATIONS WHERE RDB$RELATION_NAME='T2')) THEN EXECUTE STATEMENT 'DROP TABLE T2'; END")
  >   con:query("CREATE TABLE t2(a INT, b VARCHAR(120), c DOUBLE PRECISION)")
  >   con:query("INSERT INTO t2 VALUES (1, 'foo', 0.4)")
  >   con:query("INSERT INTO t2 VALUES (NULL, 'bar', 0.2)")
  >   con:query("INSERT INTO t2 VALUES (2, NULL, 0.3)")
  >   con:query("INSERT INTO t2 VALUES (NULL, NULL, 0.1)")
  >   local rs = con:query("SELECT * FROM t2 ORDER BY a NULLS LAST, b NULLS LAST, c")
  >   for i = 1, rs.nrows do
  >      local row = rs:fetch_row()
  >      print(string.format("%s %s %s", row[1], row[2], row[3]))
  >   end
  >   print('--')
  >   print(string.format("%s %s", con:query_row("SELECT b, a FROM t2 ORDER BY b NULLS LAST, a")))
  >   print('--')
  >   con:query("DROP TABLE t2")
  > end
  > EOF
  $ sysbench $SB_ARGS run
  1 foo 0.* (re)
  2 nil 0.* (re)
  nil bar 0.* (re)
  nil nil 0.* (re)
  --
  bar nil
  --

########################################################################
# Multiple connections
########################################################################
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > function thread_init()
  >   drv = sysbench.sql.driver()
  >   con = {}
  >   for i=1,5 do
  >     con[i] = drv:connect()
  >   end
  > end
  > function event()
  >   con[1]:query("EXECUTE BLOCK AS BEGIN IF (EXISTS(SELECT 1 FROM RDB$RELATIONS WHERE RDB$RELATION_NAME='T')) THEN EXECUTE STATEMENT 'DROP TABLE T'; END")
  >   con[2]:query("CREATE TABLE t(a INT NOT NULL)")
  >   for i=1,5 do
  >     con[i]:query("INSERT INTO t VALUES (" .. i .. ")")
  >   end
  >   rs = con[1]:query("SELECT * FROM t ORDER BY a")
  >   for i = 1, rs.nrows do
  >      print(string.format("%s", unpack(rs:fetch_row(), 1, rs.nfields)))
  >   end
  >   con[1]:query("DROP TABLE t")
  > end
  > EOF
  $ sysbench $SB_ARGS run
  1
  2
  3
  4
  5

########################################################################
# Incorrect bulk API usage
########################################################################
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > c = sysbench.sql.driver():connect()
  > c:query("EXECUTE BLOCK AS BEGIN IF (EXISTS(SELECT 1 FROM RDB$RELATIONS WHERE RDB$RELATION_NAME='T1')) THEN EXECUTE STATEMENT 'DROP TABLE T1'; END")
  > c:query("CREATE TABLE t1(a INT NOT NULL)")
  > c:bulk_insert_init("INSERT INTO t1 VALUES")
  > c:bulk_insert_next("(1)")
  > c:bulk_insert_done()
  > e,m = pcall(function () c:bulk_insert_next("(2)") end)
  > print(m)
  > c:bulk_insert_done()
  > c:query("DROP TABLE t1")
  > EOF
  $ sysbench $SB_ARGS
  ALERT: attempt to call bulk_insert_next() before bulk_insert_init()
  */api_sql.lua:*: db_bulk_insert_next() failed (glob)

########################################################################
# query_row() with an empty result set
########################################################################
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > c = sysbench.sql.driver():connect()
  > c:query("EXECUTE BLOCK AS BEGIN IF (EXISTS(SELECT 1 FROM RDB$RELATIONS WHERE RDB$RELATION_NAME='T1')) THEN EXECUTE STATEMENT 'DROP TABLE T1'; END")
  > c:query("CREATE TABLE t1(a INT)")
  > print(c:query_row("SELECT * FROM t1"))
  > c:query("DROP TABLE t1")
  > EOF
  $ sysbench $SB_ARGS
  nil

########################################################################
# SELECT UNION (fetch_row iteration)
########################################################################
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > connection = sysbench.sql.driver():connect()
  > rows = connection:query("SELECT 1 FROM RDB$DATABASE UNION ALL SELECT 2 FROM RDB$DATABASE")
  > r = rows:fetch_row()
  > while ( r ) do
  >   print( r[ 1 ] )
  >   r = rows:fetch_row()
  > end
  > EOF
  $ sysbench $SB_ARGS
  1
  2

########################################################################
# Reconnect
########################################################################
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > function sysbench.hooks.report_cumulative(stat)
  >   print("reconnects = " .. stat.reconnects)
  > end
  > function thread_init()
  >   drv = sysbench.sql.driver()
  >   con = drv:connect()
  > end
  > function event()
  >   print(con:query_row("SELECT 1 FROM RDB$DATABASE"))
  >   con:reconnect()
  >   print(con:query_row("SELECT 2 FROM RDB$DATABASE"))
  >   print('--')
  > end
  > EOF
  $ sysbench $SB_ARGS run
  1
  2
  --
  reconnects = 1

########################################################################
# Failed connection handling
########################################################################
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > function event()
  >   local drv = sysbench.sql.driver()
  >   local e,m = pcall(drv.connect, drv)
  >   print(m)
  > end
  > EOF
  $ sysbench $SB_ARGS --firebird-db="non-existing:/tmp/noexist.fdb" run
  FATAL: attachDatabase() failed: * (glob)
  .* (re)
  .* (re)
  connection creation failed

# Reject the commit, then verify rollback and reuse of the same connection.
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > function event()
  >   local drv = sysbench.sql.driver()
  >   local c = drv:connect()
  >   c:query("CREATE EXCEPTION reject_commit 'forced commit failure'")
  >   c:query([[CREATE TRIGGER reject_tx ACTIVE ON TRANSACTION COMMIT AS
  >     BEGIN
  >       IF (RDB$GET_CONTEXT('USER_TRANSACTION', 'FAIL') = '1') THEN
  >         EXCEPTION reject_commit;
  >     END]])
  >   c:query([[CREATE TRIGGER observe_tx ACTIVE ON TRANSACTION ROLLBACK AS
  >     BEGIN
  >       RDB$SET_CONTEXT('USER_SESSION', 'ROLLED_BACK', 'yes');
  >     END]])
  >   c:query([[CREATE TRIGGER reject_create BEFORE CREATE TABLE AS
  >     BEGIN
  >       RDB$SET_CONTEXT('USER_TRANSACTION', 'FAIL', '1');
  >     END]])
  >   assert(not pcall(c.query, c, "/* metadata */ CREATE TABLE rejected_ddl (id INT)"))
  >   assert(c:query_row("SELECT RDB$GET_CONTEXT('USER_SESSION', 'ROLLED_BACK') FROM RDB$DATABASE") == "yes")
  >   c:query("DROP TRIGGER reject_create")
  >   c:query("CREATE TABLE rejected_ddl (id INT)")
  >   c:query("DROP TABLE rejected_ddl")
  >   print("DDL rollback verified")
  >   for _, command in ipairs({"COMMIT", "BEGIN"}) do
  >     c:query("BEGIN")
  >     c:query_row("SELECT RDB$SET_CONTEXT('USER_SESSION', 'ROLLED_BACK', 'no') FROM RDB$DATABASE")
  >     c:query_row("SELECT RDB$SET_CONTEXT('USER_TRANSACTION', 'FAIL', '1') FROM RDB$DATABASE")
  >     assert(not pcall(c.query, c, command))
  >     assert(c:query_row("SELECT RDB$GET_CONTEXT('USER_SESSION', 'ROLLED_BACK') FROM RDB$DATABASE") == "yes")
  >     c:query("BEGIN")
  >     c:query("COMMIT")
  >     print(command .. " rollback verified")
  >   end
  >   c:query("DROP TRIGGER observe_tx")
  >   c:query("DROP TRIGGER reject_tx")
  >   c:query("DROP EXCEPTION reject_commit")
  >   c:disconnect()
  > end
  > EOF
  $ sysbench $SB_ARGS run >commit.log 2>&1
  $ grep -Fc "commit(DDL)() failed" commit.log
  1
  $ grep 'rollback verified' commit.log
  DDL rollback verified
  COMMIT rollback verified
  BEGIN rollback verified

# IF [NOT] EXISTS must only hide a table that exists or is missing.
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > c = sysbench.sql.driver():connect()
  > c:query("CREATE TABLE cond_ddl (id INT)")
  > c:query("CREATE TABLE IF NOT EXISTS cond_ddl (id INT)")
  > c:query("DROP TABLE IF EXISTS cond_missing")
  > assert(not pcall(c.query, c, "CREATE TABLE IF NOT EXISTS cond_bad (id NOSUCHTYPE)"))
  > c:query("DROP TABLE IF EXISTS cond_ddl")
  > print("conditional DDL verified")
  > EOF
  $ sysbench $SB_ARGS 2>&1 | grep verified
  conditional DDL verified

# A failed commit during a bulk insert must be reported, and no row kept.
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > c = sysbench.sql.driver():connect()
  > c:query("CREATE TABLE bulk_fail (id INT)")
  > c:query("CREATE EXCEPTION bulk_reject 'forced commit failure'")
  > c:query([[CREATE TRIGGER bulk_commit ACTIVE ON TRANSACTION COMMIT AS
  >   BEGIN
  >     IF (RDB$GET_CONTEXT('USER_TRANSACTION', 'FAIL') = '1') THEN
  >       EXCEPTION bulk_reject;
  >   END]])
  > c:query([[CREATE TRIGGER bulk_mark FOR bulk_fail BEFORE INSERT AS
  >   BEGIN
  >     RDB$SET_CONTEXT('USER_TRANSACTION', 'FAIL', '1');
  >   END]])
  > c:bulk_insert_init("INSERT INTO bulk_fail VALUES")
  > for i = 1, 999 do c:bulk_insert_next("(" .. i .. ")") end
  > assert(not pcall(c.bulk_insert_next, c, "(1000)"))
  > -- the bulk layer still holds the last row and sends it again
  > assert(not pcall(c.bulk_insert_done, c))
  > print("rows kept: " .. c:query_row("SELECT COUNT(*) FROM bulk_fail"))
  > c:query("DROP TRIGGER bulk_commit")
  > c:query("DROP TABLE bulk_fail")
  > c:query("DROP EXCEPTION bulk_reject")
  > EOF
  $ sysbench $SB_ARGS >bulk.log 2>&1
  $ grep -q "commitRetaining() failed" bulk.log && echo reported
  reported
  $ grep "rows kept" bulk.log
  rows kept: 0

# A duplicate key in a bulk insert must fail the load, both when a full batch
# is flushed and in the last partial one, and keep no row of that batch.
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > c = sysbench.sql.driver():connect()
  > function load(rows, dup)
  >   c:query("CREATE TABLE bulk_dup (id INT NOT NULL PRIMARY KEY)")
  >   local ok = pcall(function()
  >     c:bulk_insert_init("INSERT INTO bulk_dup VALUES")
  >     for i = 1, rows do
  >       c:bulk_insert_next("(" .. (i == dup and i - 1 or i) .. ")")
  >     end
  >     c:bulk_insert_done()
  >   end)
  >   c:disconnect()
  >   c = sysbench.sql.driver():connect()
  >   print(rows, dup, ok, (c:query_row("SELECT COUNT(*) FROM bulk_dup")))
  >   c:query("DROP TABLE bulk_dup")
  > end
  > load(10, 0)
  > load(10, 5)
  > load(1000, 500)
  > load(1500, 1200)
  > EOF
  $ sysbench $SB_ARGS >dup.log 2>&1
  $ grep -E '^[0-9]' dup.log | tr '\t' ' '
  10 0 true 10
  10 5 false 0
  1000 500 false 0
  1500 1200 false 1000
  $ grep "failed at row" dup.log
  FATAL: bulk insert failed at row 5 of a batch of 10
  FATAL: bulk insert failed at row 500 of a batch of 1000
  FATAL: bulk insert failed at row 200 of a batch of 500

# A statement sent with query() after a prepared SELECT must be committed, but
# not inside BEGIN.
  $ cat >$CRAMTMP/api_sql.lua <<'EOF'
  > a = sysbench.sql.driver():connect()
  > b = sysbench.sql.driver():connect()
  > function seen() return (b:query_row("SELECT COUNT(*) FROM implicit_txn")) end
  > a:query("CREATE TABLE implicit_txn (id INT)")
  > s = a:prepare("SELECT COUNT(*) FROM implicit_txn")
  > a:query("INSERT INTO implicit_txn VALUES (1)")
  > print("after prepare: " .. seen())
  > s:execute()
  > a:query("INSERT INTO implicit_txn VALUES (2)")
  > print("after prepared SELECT: " .. seen())
  > s:execute()
  > a:query("CREATE TABLE implicit_ddl (id INT)")
  > print("table visible: " .. b:query_row("SELECT COUNT(*) FROM implicit_ddl"))
  > s:execute()
  > a:query("DROP TABLE IF EXISTS implicit_ddl")
  > a:query("BEGIN")
  > s:execute()
  > a:query("INSERT INTO implicit_txn VALUES (3)")
  > print("inside BEGIN: " .. seen())
  > a:query("COMMIT")
  > print("after COMMIT: " .. seen())
  > s:close()
  > a:disconnect()
  > b:query("DROP TABLE implicit_txn")
  > EOF
  $ sysbench $SB_ARGS
  after prepare: 1
  after prepared SELECT: 2
  table visible: 0
  inside BEGIN: 2
  after COMMIT: 3
