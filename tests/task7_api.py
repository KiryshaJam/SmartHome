"""Task 7 checks on a disposable copy of the current defence fixture.
TASK7_API must never point to the manual demonstration or main database.
"""
import os, json, uuid, urllib.request, urllib.error, copy
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
BASE=os.environ['TASK7_API'].rstrip('/')+'/api'
prefix='t7-'+uuid.uuid4().hex[:8]
checks=0
def req(method,path,body=None,expect=(200,201)):
 global checks
 r=urllib.request.Request(BASE+path,method=method,data=json.dumps(body).encode() if body is not None else None,headers={'Content-Type':'application/json'})
 try:
  with urllib.request.urlopen(r) as f: code=f.status;raw=f.read()
 except urllib.error.HTTPError as e: code=e.code;raw=e.read()
 assert code in expect,(method,path,code,raw.decode())
 checks+=1
 return json.loads(raw) if raw else None

def body(order):
 return dict(number=order['order']['number'],date=order['order']['date'],expectedUpdateToken=order['order']['updateToken'],customer=order['order']['customer'],contactPerson=order['order']['contactPerson'],contactDetails=order['order']['contactDetails'],dueDate=order['order']['dueDate'],lines=order['lines'])
def command(d,action,expect=(200,)):
 return req('POST',f"/bom/orders/{d['order']['id']}/{action}",{'expectedUpdateToken':d['order']['updateToken']},expect)
def save(d,expect=(200,)):
 return req('PUT',f"/bom/orders/{d['order']['id']}",body(d),expect)
# Historic fixture, with the approved class split already migrated.
products=req('GET','/products');base=next(p for p in products if p['shortName']=='smart-home-kit');part=next(p for p in products if p['shortName']=='kit-fastener') if any(p['shortName']=='kit-fastener' for p in products) else next(p for p in products if p['name']=='Крепёж монтажный')
assert base['kind']==1
params=req('GET',f"/bom/products/{base['id']}/configuration")
assert {p['key'] for p in params}=={'p12','p13'}
start=len(req('GET','/products'));boms=len(req('GET','/bom/ready-boms'))
for invalid in [{},{'p12':0,'p13':'wired'},{'p12':11,'p13':'wired'},{'p12':'2','p13':'wired'},{'p12':2.5,'p13':'wired'},{'p12':2,'p13':'wrong'},{'p12':2,'p13':' '},{'p12':2,'p13':'wired','p14':10},{'p12':2,'p13':'wired','p999999':1}]:
 req('POST',f"/bom/products/{base['id']}/variants",dict(name=prefix,values=invalid),(400,))
assert len(req('GET','/products'))==start and len(req('GET','/bom/ready-boms'))==boms
v1=req('POST',f"/bom/products/{base['id']}/variants",dict(name=prefix+' wired',values={'p12':2,'p13':'wired'}))
v2=req('POST',f"/bom/products/{base['id']}/variants",dict(name=prefix+' radio',values={'p12':3,'p13':'radio'}))
assert v1['productId']!=v2['productId'] and v1['configuredRevisionId']!=v2['configuredRevisionId']
card=req('GET',f"/products/{v1['productId']}/parameters/card")
assert card['kind']==2 and card['baseProductId']==base['id']
cp=next(p for p in card['parameters'] if p['parameterDefinitionId']==12)['classParameterId']
req('PUT',f"/products/{v1['productId']}/parameters/{cp}",{'integerValue':5},(400,))
req('DELETE',f"/products/{v1['productId']}/parameters/{cp}",expect=(400,))
req('PUT',f"/products/{v1['productId']}/move",{'newClassNodeId':part['classNodeId']},(400,))
req('PUT',f"/products/{base['id']}/move",{'newClassNodeId':part['classNodeId']},(400,))
req('DELETE',f"/products/{v1['productId']}",expect=(400,409))
# Explicit route application to the exact ready BOM, no matching by parameter name.
routes=req('GET','/routes')
templates=[r for r in routes if r['kind']=='template' and r['productId']==base['id'] and r['revisionId'] is None and r['parameterId']==15 and r['name']=='Типовой монтаж проводного комплекта']
assert len(templates)==1, 'Restore the current defence fixture with one named wired template'
template=templates[0]
a1=req('POST',f"/routes/{template['id']}/apply",dict(name=prefix+' route 1',productId=base['id'],revisionId=v1['configuredRevisionId'],parameterValue=1))['setting']['id']
a2=req('POST',f"/routes/{template['id']}/apply",dict(name=prefix+' route 2',productId=base['id'],revisionId=v2['configuredRevisionId'],parameterValue=2))['setting']['id']
line=lambda p,q=1,r=None,m='None',b=None:dict(productId=p,quantity=q,variantId=b,routeSettingId=r,costMethod=m)
order_input=dict(number=prefix,date='2026-11-19',customer='Учебный заказчик',contactPerson='Иван',contactDetails='demo@example.test',dueDate='2026-12-01',lines=[line(part['id'],2,m='Purchase'),line(v1['productId'],10,a1,'Route',v1['configuredRevisionId']),line(v2['productId'],2,a2,'Route',v2['configuredRevisionId'])])
for bad in [line(base['id']),line(v1['productId'],1,a2,'Route',v1['configuredRevisionId']),line(v1['productId'],1,a1,'Route',v2['configuredRevisionId']),line(part['id'],0),line(part['id'],1,999999,'Route')]:
 req('POST','/bom/orders',{**order_input,'number':prefix+'bad','lines':[order_input['lines'][0],bad]},(400,))
assert not any(o['number']==prefix+'bad' for o in req('GET','/bom/orders'))
d=req('POST','/bom/orders',order_input);oid=d['order']['id']
assert len(d['lines'])==3 and d['lines'][1]['parameters']
req('PUT',f"/classnodes/{part['classNodeId']}/configuration",{'usesConfigurator':True},(400,))
assert req('GET',f"/products/{part['id']}")['kind']==0
command(d,'agree',(400,))
d=command(d,'calculate');routecost=req('GET',f'/routes/{a1}/calculate?quantity=10')
assert routecost['total']==4613 and d['lines'][1]['totalCost']==4613 and d['lines'][1]['minutes']==165
assert d['lines'][0]['totalCost']==24
assert d['lines'][1]['materialCost']==3040 # BOM materials were not added a second time.
frozen=copy.deepcopy(d)
# A price update does not rewrite a saved calculation.
req('PUT',f"/products/{part['id']}/price",{'purchasePrice':13})
assert req('GET',f'/bom/orders/{oid}')==d
req('PUT',f"/products/{part['id']}/price",{'purchasePrice':12})
d=command(d,'agree');assert d['order']['status']=='Agreed'
command(d,'calculate',(400,));save(d,(400,))
d=command(d,'reopen');assert d['order']['status']=='Draft'
# Two concurrent writers: exactly one succeeds, with no lost lines.
payload=body(d)
def concurrent(_):
 r=urllib.request.Request(BASE+f'/bom/orders/{oid}',method='PUT',data=json.dumps(payload).encode(),headers={'Content-Type':'application/json'})
 try:
  with urllib.request.urlopen(r) as f: return f.status
 except urllib.error.HTTPError as e:return e.code
with ThreadPoolExecutor(max_workers=2) as pool: statuses=list(pool.map(concurrent,range(2)))
assert sorted(statuses)==[200,409],statuses
d=req('GET',f'/bom/orders/{oid}');assert len(d['lines'])==3 and d['lines'][1]['totalCost']==4613
changed=copy.deepcopy(d);changed['lines'][1]['quantity']=3
d=save(changed);assert d['lines'][1]['totalCost'] is None and d['lines'][1]['calculatedAt'] is None
# Unknown price and absence of technology stay unknown, not zero.
req('PUT',f"/products/{part['id']}/price",{'purchasePrice':None})
d=command(d,'calculate');assert d['lines'][0]['totalCost'] is None
command(d,'agree',(400,));req('PUT',f"/products/{part['id']}/price",{'purchasePrice':12})
# A configurable product without any BOM and a plain product without a BOM.
cls=req('POST','/classnodes',dict(name=prefix+' no bom',shortName=prefix+'-nb',isTerminal=True,sortOrder=0,measureUnitId=1,usesConfigurator=True))['id']
definition=req('POST','/parameter-definitions',dict(name=prefix+' length',shortName=prefix+'-length',valueType=2,measureUnitId=6))['id']
req('POST',f'/classnodes/{cls}/parameters',dict(parameterDefinitionId=definition,isRequired=True,isConfiguration=True,sortOrder=0,minNumberValue=1,maxNumberValue=10))
p=req('POST','/products',dict(name=prefix+' base no bom',shortName=prefix+'-base',classNodeId=cls))['id']
assert req('GET',f'/bom/products/{p}/configuration')[0]['unitName']=='м'
nb=req('POST',f'/bom/products/{p}/variants',dict(values={f'p{definition}':4},name=prefix+' variant no bom'))
assert nb['configuredRevisionId'] is None
simple=next(x for x in products if x['id']==1)
nborder=req('POST','/bom/orders',dict(number=prefix+'-nb',date='2026-11-19',lines=[line(simple['id']),line(nb['productId'])]))
assert all(l['variantId'] is None for l in nborder['lines'])
length=next(x for x in nborder['lines'][1]['parameters'] if x['definitionId']==definition)
assert length['unitName']=='м' and length['default']==4
req('GET',f"/bom/orders/{nborder['order']['id']}/totals")
# Enum input uses the existing definition and value foreign keys.
e=req('POST','/enum-classes',dict(name=prefix+' enum',shortName=prefix+'-enum',valueType=1,sortOrder=0))['id']
ev=req('POST',f'/enum-classes/{e}/values',dict(stringValue='red',sortOrder=0))['id']
ed=req('POST','/parameter-definitions',dict(name=prefix+' enum parameter',shortName=prefix+'-enumpar',valueType=5,enumClassId=e))['id']
req('POST',f'/classnodes/{cls}/parameters',dict(parameterDefinitionId=ed,isRequired=True,isConfiguration=True,sortOrder=1))
for value in [999999,str(ev),None]:req('POST',f'/bom/products/{p}/variants',dict(values={f'p{definition}':4,f'p{ed}':value}),expect=(400,409))
valid=req('POST',f'/bom/products/{p}/variants',dict(values={f'p{definition}':4,f'p{ed}':ev}))
# Restore the demonstration order to the verified full-batch quantities.
d=req('GET',f'/bom/orders/{oid}');d['lines'][1]['quantity']=10;d=save(d);d=command(d,'calculate')
Path(os.environ['TASK7_RESULTS']).write_text(json.dumps({'checks':checks,'concurrent_statuses':statuses,'demo_order':oid,'no_bom_order':nborder['order']['id'],'variant_products':[v1['productId'],v2['productId']],'batch_10':d['lines'][1],'saved_order':d},ensure_ascii=False,indent=2))
print(f'Passed {checks} API checks; race {statuses}; demonstration order {oid}')
