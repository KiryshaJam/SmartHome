"""Run with ROUTES_API pointing to a disposable Task 7 database, never the manual demo."""
import json
import os
import urllib.error
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor

BASE = os.environ['ROUTES_API'].rstrip('/') + '/api'
PREFIX = 'delete-' + uuid.uuid4().hex[:8]
checks = []


def req(method, path, body=None, statuses=(200,)):
    request = urllib.request.Request(
        BASE + path, method=method,
        data=None if body is None else json.dumps(body).encode(),
        headers={'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            status, raw = response.status, response.read()
    except urllib.error.HTTPError as error:
        status, raw = error.code, error.read()
    assert status in statuses, (method, path, status, raw.decode())
    return status, json.loads(raw) if raw else None


def get(path):
    return req('GET', path)[1]


look = get('/routes/lookups')
product = next(p for p in look['products'] if p['unitId'] is not None)
original_routes = get('/routes')
original_docs = {r['id']: get(f"/routes/{r['id']}") for r in original_routes}
original_orders = {o['id']: get(f"/bom/orders/{o['id']}") for o in get('/bom/orders')}


def create(kind='standalone', source=None):
    step = dict(id=-1, kind='production', productId=product['id'],
                unitId=product['unitId'], resultName=PREFIX + ' operation', number=10,
                operationId=look['operations'][0]['id'],
                workCenterId=look['centers'][0]['id'],
                professionId=look['professions'][0]['id'],
                qualificationId=look['qualifications'][0]['id'],
                setupMinutes=1, unitMinutes=2, hourlyRate=600, tooling='')
    inputs = [] if source is None else [dict(stepId=-1, sourceId=source,
                                            amount=1, forQuantity=1, parameterId=None)]
    return req('POST', '/routes', dict(name=PREFIX, productId=product['id'],
               kind=kind, finalStepId=-1, steps=[step], inputs=inputs), (200, 201))[1]


def apply(template):
    return req('POST', f"/routes/{template['setting']['id']}/apply",
               dict(name=PREFIX + ' application', productId=product['id'],
                    revisionId=None, parameterValue=None), (200, 201))[1]


def delete(doc):
    rid = doc['setting']['id']
    req('DELETE', f'/routes/{rid}', statuses=(204,))
    assert all(r['id'] != rid for r in get('/routes'))
    req('DELETE', f'/routes/{rid}', statuses=(404,))


def blocked(doc, message):
    before = get('/routes')
    _, error = req('DELETE', f"/routes/{doc['setting']['id']}", statuses=(400,))
    assert message in error['message'], error
    assert get('/routes') == before
    assert get(f"/routes/{doc['setting']['id']}") == doc


standalone = create()
delete(standalone)
checks.append('Unused standalone deleted; repeated deletion returns 404')

template = create('template')
application = apply(template)
blocked(template, 'есть применения')
delete(application)
assert get(f"/routes/{template['setting']['id']}") == template
assert get(f"/routes/{template['setting']['id']}/calculate")['total'] == 30
delete(template)
checks.append('Template blocked by application; application deletion preserves template operations')

child = create()
parent = create(source=child['setting']['finalStepId'])
blocked(child, 'операции используются')
delete(parent)
assert get(f"/routes/{child['setting']['id']}") == child
assert get(f"/routes/{child['setting']['id']}/calculate")['total'] == 30
delete(child)
checks.append('Nested source protected; deleting parent preserves the nested route and its operations')

# A route used by either a draft or an agreed order cannot be deleted.
template = create('template')
application = apply(template)
rid = application['setting']['id']
order = req('POST', '/bom/orders', dict(number=PREFIX, date='2026-11-21',
            customer='Проверка удаления', contactPerson='Тест', contactDetails='demo@example.test',
            dueDate='2026-12-01',
            lines=[dict(productId=product['id'], quantity=1, variantId=None,
                        routeSettingId=rid, costMethod='Route')]), (200, 201))[1]
blocked(application, 'используется в заказах')
oid = order['order']['id']
assert get(f'/bom/orders/{oid}') == order
order = req('POST', f'/bom/orders/{oid}/calculate',
            dict(expectedUpdateToken=order['order']['updateToken']))[1]
order = req('POST', f'/bom/orders/{oid}/agree',
            dict(expectedUpdateToken=order['order']['updateToken']))[1]
blocked(application, 'используется в заказах')
assert get(f'/bom/orders/{oid}') == order
checks.append('Draft and agreed order links protected; rejected deletion preserves orders')
order = req('POST', f'/bom/orders/{oid}/reopen',
            dict(expectedUpdateToken=order['order']['updateToken']))[1]
header = order['order']
payload = {k: header[k] for k in ['number', 'date', 'customer', 'contactPerson', 'contactDetails', 'dueDate']}
payload.update(expectedUpdateToken=header['updateToken'],
               lines=[dict(productId=product['id'], quantity=1, variantId=None,
                           routeSettingId=None, costMethod='None')])
req('PUT', f'/bom/orders/{oid}', payload)
delete(application)
delete(template)
checks.append('Application can be deleted after removing the order link')

# A concurrent application and template deletion must never leave a broken application.
for _ in range(3):
    template = create('template')
    tid = template['setting']['id']
    with ThreadPoolExecutor(max_workers=2) as pool:
        applied = pool.submit(req, 'POST', f'/routes/{tid}/apply',
                              dict(name=PREFIX, productId=product['id'],
                                   revisionId=None, parameterValue=None), (200, 400))
        deleted = pool.submit(req, 'DELETE', f'/routes/{tid}', None, (204, 400))
        apply_status, doc = applied.result()
        delete_status, _ = deleted.result()
    assert (apply_status, delete_status) in [(200, 400), (400, 204)]
    if apply_status == 200:
        assert get(f'/routes/{tid}') == template
        delete(doc)
        delete(template)
checks.append('Concurrent template application/deletion serialized without broken links')

for rid, doc in original_docs.items():
    assert get(f'/routes/{rid}') == doc
for oid, doc in original_orders.items():
    assert get(f'/bom/orders/{oid}') == doc
checks.append('All preexisting route graphs and orders preserved')
print(json.dumps(dict(status='passed', checks=checks), ensure_ascii=False, indent=2))
