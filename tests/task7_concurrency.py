"""Concurrent SQL ADD_TO_ORDER on an explicitly selected disposable container/DB."""
import os,subprocess,uuid,json
from concurrent.futures import ThreadPoolExecutor
c=os.environ['TASK7_CONTAINER'];db=os.environ['TASK7_DATABASE']
def sql(q):
 return subprocess.run(['docker','exec',c,'psql','-U','postgres','-d',db,'-v','ON_ERROR_STOP=1','-Atc',q],text=True,capture_output=True)
name='sql-race-'+uuid.uuid4().hex[:8]
r=sql(f'''INSERT INTO bom_order("Number","Date","UpdateToken") VALUES ('{name}',current_date,1) RETURNING "Id"''');assert r.returncode==0,r.stderr
oid=int(r.stdout.splitlines()[0])
def add(token):return sql(f'SELECT add_to_order({oid},1,1{","+str(token) if token is not None else ""})')
with ThreadPoolExecutor(max_workers=2) as pool: results=list(pool.map(add,[1,1]))
assert sorted(x.returncode==0 for x in results)==[False,True],[x.stderr for x in results]
with ThreadPoolExecutor(max_workers=2) as pool: results=list(pool.map(add,[None,None]))
assert all(x.returncode==0 for x in results),[x.stderr for x in results]
r=sql(f'''SELECT o."UpdateToken",count(l.*),array_agg(l."SortOrder" ORDER BY l."SortOrder") FROM bom_order o JOIN bom_order_line l ON l."OrderId"=o."Id" WHERE o."Id"={oid} GROUP BY o."Id"''')
assert r.stdout.strip()=='4|3|{0,1,2}',r.stdout
print(json.dumps({'sql_concurrent_expected_token':'one accepted, one rejected','sql_concurrent_append':'both accepted','update_token':4,'line_order':[0,1,2]}))
