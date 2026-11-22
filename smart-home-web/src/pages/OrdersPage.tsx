import { OrderPrint, PositionParameters, costValue, type OrderHeader, type OrderPosition } from "../components/OrderPrint";
import { humanizeBomError } from "../utils/bomExpressions";
import { useConfirmLeave, useUnsavedChanges } from "../components/UnsavedChanges";
import { useEffect, useRef, useState } from "react";
import { apiGet, apiPost, apiPut } from "../api/client";
import {
  TotalsTable,
  VariantFields,
  variantValues,
  type Spec,
  type Total,
  type Variant,
  type SpecParam,
} from "../components/BomPanel";
import type { ClassNodeDto, ProductDto } from "../types/api";
type Order = OrderHeader;
type Line = OrderPosition;
interface RouteChoice { id: number; name: string; productId: number; revisionId: number | null; kind: string; }
interface Detail {
  order: Order;
  lines: Line[];
}
interface Tree {
  path: string;
  depth: number;
  name: string;
  unit: string;
  required_quantity: number;
}
export function OrdersPage() {
  const confirmLeave = useConfirmLeave();
  const [calculating, setCalculating] = useState(false);
  const [totalsError, setTotalsError] = useState("");
  const [calculationAttempt, setCalculationAttempt] = useState(0);
  const [orders, setOrders] = useState<Order[]>([]),
    [, setVariants] = useState<Variant[]>([]),
    [classes, setClasses] = useState<ClassNodeDto[]>([]),
    [products, setProducts] = useState<ProductDto[]>([]);
  const [readyBoms, setReadyBoms] = useState<{ id: number; name: string; productId: number }[]>([]);
  const [routes, setRoutes] = useState<RouteChoice[]>([]);
  const [configParams, setConfigParams] = useState<SpecParam[]>([]);
  const [customer, setCustomer] = useState(""), [contactPerson, setContactPerson] = useState(""), [contactDetails, setContactDetails] = useState(""), [dueDate, setDueDate] = useState("");
  const [detail, setDetail] = useState<Detail | null>(null),
    [number, setNumber] = useState(""),
    [date, setDate] = useState(new Date().toLocaleDateString("en-CA")),
    [lines, setLines] = useState<Line[]>([]);
  const [error, setError] = useState(""),
    [notice, setNotice] = useState(""),
    [busy, setBusy] = useState(false),
    [savedLines, setSavedLines] = useState<Line[] | null>(null),
    [totals, setTotals] = useState<Total[] | null>(null),
    [tree, setTree] = useState<Tree[]>([]),
    [classId, setClassId] = useState("");
  const [productId, setProductId] = useState(0),
    [spec, setSpec] = useState<Spec | null>(null),
    [values, setValues] = useState<Record<string, string | number>>({}),
    [variantName, setVariantName] = useState("");
  const headerDirty = detail ? customer !== detail.order.customer || contactPerson !== detail.order.contactPerson || contactDetails !== detail.order.contactDetails || dueDate !== (detail.order.dueDate ?? "") : !!customer || !!contactPerson || !!contactDetails || !!dueDate;
  const dirty = headerDirty || (detail ? JSON.stringify(lines) !== JSON.stringify(savedLines) : !!number.trim() || lines.length > 0);
  const agreed = detail?.order.status === "Agreed";
  const completeCost = savedLines?.every(l => l.totalCost != null);
  const subtotal = savedLines?.reduce((sum, l) => sum + (l.totalCost ?? 0), 0) ?? 0;
  useUnsavedChanges(dirty || !!variantName || Object.keys(values).length > 0);
  const calculationGeneration = useRef(0);
  const openGeneration = useRef(0);
  const treeGeneration = useRef(0);
  useEffect(() => {
    calculationGeneration.current += 1;
    treeGeneration.current += 1;
    setTree([]);
    setTotals(null);
    return () => {
      calculationGeneration.current += 1;
      treeGeneration.current += 1;
    };
  }, [detail?.order.updateToken, detail?.order.id, classId, lines]);
  useEffect(() => {
    if (!detail || dirty) return;
    const generation = ++calculationGeneration.current;
    let active = true;
    setCalculating(true);
    setTotalsError("");
    void apiGet<Total[]>(`/api/bom/orders/${detail.order.id}/totals${classId ? `?classId=${classId}` : ""}`)
      .then(result => { if (active && generation === calculationGeneration.current) setTotals(result); })
      .catch(e => { if (active) setTotalsError(e instanceof Error ? e.message : "Не удалось рассчитать расход"); })
      .finally(() => { if (active) setCalculating(false); });
    return () => { active = false; };
  }, [detail, classId, dirty, lines, calculationAttempt]);
  useEffect(() => () => { openGeneration.current += 1; }, []);
  async function refresh() {
    const [o, v, p, c, r, b] = await Promise.all([
      apiGet<Order[]>("/api/bom/orders"),
      apiGet<Variant[]>("/api/bom/variants"),
      apiGet<ProductDto[]>("/api/products"),
      apiGet<ClassNodeDto[]>("/api/classnodes"),
      apiGet<RouteChoice[]>("/api/routes"),
      apiGet<{ id: number; name: string; productId: number }[]>("/api/bom/ready-boms"),
    ]);
    setReadyBoms(b);
    setRoutes(r);
    setOrders(o);
    setVariants(v);
    setProducts(p);
    setClasses(c);
  }
  async function run(f: () => Promise<void>) {
    setError("");
    setNotice("");
    setBusy(true);
    try {
      await f();
    } catch (e) {
      setError(e instanceof Error ? e.message : "Ошибка");
    } finally {
      setBusy(false);
    }
  }
  useEffect(() => {
    void run(refresh);
  }, []);
  useEffect(() => {
    let active = true;
    setSpec(null);
    setConfigParams([]);
    setValues({});
    if (productId) {
      void apiGet<Spec>(`/api/bom/products/${productId}`)
        .then((s) => {
          if (active) setSpec(s);
        })
        .catch((e) => {
          if (active) setError(e instanceof Error ? e.message : "Не удалось загрузить спецификацию");
        });
      if (products.find(p => p.id === productId)?.kind === 1)
        void apiGet<SpecParam[]>(`/api/bom/products/${productId}/configuration`).then(p => { if (active) setConfigParams(p); }).catch(e => { if (active) setError(e.message); });
    }
    return () => {
      active = false;
    };
  }, [productId]);
  async function open(id: number) {
    const generation = ++openGeneration.current;
    const d = await apiGet<Detail>(`/api/bom/orders/${id}`);
    if (generation !== openGeneration.current) return;
    setDetail(d);
    setCustomer(d.order.customer); setContactPerson(d.order.contactPerson); setContactDetails(d.order.contactDetails); setDueDate(d.order.dueDate ?? "");
    setNumber(d.order.number);
    setDate(d.order.date);
    setLines(d.lines);
    setVariantName("");
    setValues({});
    setSavedLines(d.lines);
    setTotals(null);
    setTree([]);
  }
  return (
    <div className="card bom-panel">
      <h1 className="page-title">Заказы</h1>
      <p className="hint">
        Заказ содержит обычные изделия и конкретные исполнения. Сохраните позиции, выберите способ калькуляции и рассчитайте себестоимость партии каждой строки.
      </p>
      {error && (
        <div className="error-banner" role="alert">
          {humanizeBomError(error, Object.fromEntries((spec?.parameters ?? []).map(p => [p.key, p.name])), Object.fromEntries(products.map(p => [String(p.id), p.name])))}
        </div>
      )}
      {notice && <p role="status">{notice}</p>}
      <div className="bom-grid">
        <label>
          Открыть заказ
          <select
            className="input"
            disabled={busy}
            value={detail?.order.id ?? ""}
            onChange={(e) => {
              if (e.target.value && confirmLeave()) void run(() => open(Number(e.target.value)));
            }}
          >
            <option value="">— выберите —</option>
            {orders.map((o) => (
              <option key={o.id} value={o.id}>
                {o.number} · {o.date}
              </option>
            ))}
          </select>
        </label>
        <button
          className="btn-secondary"
          disabled={busy}
          onClick={() => {
            if (!confirmLeave()) return;
            setError(""); setNotice("");
            openGeneration.current += 1;
            setDetail(null);
            setCustomer(""); setContactPerson(""); setContactDetails(""); setDueDate("");
            setDate(new Date().toLocaleDateString("en-CA"));
            setNumber("");
            setLines([]);
            setSavedLines(null);
            setTotals(null);
            setTree([]);
          }}
        >
          Новый заказ
        </button>
      </div>
      <div className="bom-grid">
        <label>
          Номер
          <input
            className="input"
            maxLength={128}
            disabled={busy || !!detail}
            value={number}
            onChange={(e) => setNumber(e.target.value)}
          />
        </label>
        <label>
          Дата
          <input
            className="input"
            type="date"
            disabled={busy || !!detail}
            value={date}
            onChange={(e) => setDate(e.target.value)}
          />
        </label>
      </div>
      <p className="hint">Статус: {agreed ? "Согласован" : "Черновик"}</p>
      <fieldset className="bom-grid" disabled={busy || agreed}>
        <label>Заказчик<input className="input" maxLength={256} value={customer} onChange={e => setCustomer(e.target.value)} /></label>
        <label>Контактное лицо<input className="input" maxLength={256} value={contactPerson} onChange={e => setContactPerson(e.target.value)} /></label>
        <label>Телефон / email<input className="input" maxLength={256} value={contactDetails} onChange={e => setContactDetails(e.target.value)} /></label>
        <label>Срок изготовления<input className="input" type="date" min={date} value={dueDate} onChange={e => setDueDate(e.target.value)} /></label>
      </fieldset>
      {dirty && <p className="warning-banner" role="status">Заказ не сохранён. Сохраните позиции, чтобы получить их состав и общий расход.</p>}
      <h3>Позиции заказа</h3>
      {lines.map((l, i) => (
        <fieldset className="bom-grid order-line" key={i} disabled={busy || agreed}>
          <legend>Позиция {i + 1}</legend>
          <label>
            Изделие / исполнение
            <select
              className="input"
              value={l.productId}
              onChange={(e) => {
                const id = Number(e.target.value);
                void run(async () => {
                  const p = products.find(p => p.id === id);
                  const parameters = id ? await apiGet<SpecParam[]>(`/api/bom/products/${id}/characteristics`) : [];
                  setLines(current => current.map((x, j) => i === j ? { ...x, productId: id, variantId: p?.configuredRevisionId ?? null,
                    routeSettingId: null, costMethod: "None", parameters, unitName: classes.find(c => c.id === p?.classNodeId)?.measureUnitShortName ?? "", totalCost: null, calculatedAt: null } : x));
                });
              }}
            >
              <option value="0">— выберите —</option>
              {products.filter(p => p.kind !== 1).map(p => <option key={p.id} value={p.id}>{p.name}{p.kind === 2 ? " · исполнение" : " · обычное"}</option>)}
            </select>
          </label>
          <label>
            Количество
            <input
              className="input"
              type="number"
              min="0.000000001"
              step="any"
              value={l.quantity}
              onChange={(e) =>
                setLines(
                  lines.map((x, j) =>
                    i === j ? { ...x, quantity: Number(e.target.value), totalCost: null, calculatedAt: null } : x,
                  ),
                )
              }
            />
          </label>
          {products.find(p => p.id === l.productId)?.kind === 0 && <label>Готовый BOM (необязательно)<select className="input" value={l.variantId ?? ""} onChange={e => setLines(lines.map((x, j) => i === j ? { ...x, variantId: e.target.value ? Number(e.target.value) : null, routeSettingId: null, totalCost: null, calculatedAt: null } : x))}><option value="">Без BOM</option>{readyBoms.filter(b => b.productId === l.productId).map(b => <option key={b.id} value={b.id}>{b.name}</option>)}</select></label>}
          <label>Способ калькуляции<select className="input" value={l.costMethod} onChange={e => setLines(lines.map((x, j) => i === j ? { ...x, costMethod: e.target.value, routeSettingId: null, totalCost: null, calculatedAt: null } : x))}><option value="None">Не выбран</option><option value="Purchase">Закупка по цене изделия</option><option value="Route">По маршруту</option></select></label>
          {l.costMethod === "Route" && <label>Маршрут<select className="input" value={l.routeSettingId ?? ""} onChange={e => setLines(lines.map((x, j) => i === j ? { ...x, routeSettingId: e.target.value ? Number(e.target.value) : null, totalCost: null, calculatedAt: null } : x))}><option value="">— выберите совместимую настройку —</option>{routes.filter(r => r.kind !== "template" && r.productId === (products.find(p => p.id === l.productId)?.baseProductId ?? l.productId) && r.revisionId === l.variantId).map(r => <option key={r.id} value={r.id}>{r.name}</option>)}</select></label>}
          {l.costMethod === "Route" && <p className="hint order-line-note">Если настройки нет, подготовьте её в разделе «Маршруты» для этого изделия и точного BOM. Параметр маршрута задаётся отдельно.</p>}
          <div className="hint order-line-note"><PositionParameters parameters={l.parameters} />{l.unitName} · {costValue(l.totalCost)}{!l.variantId && " · Без BOM: состав недоступен"}</div>
          <button
            className="btn-danger"
            onClick={() => setLines(lines.filter((_, j) => j !== i))}
          >
            Удалить позицию
          </button>
        </fieldset>
      ))}
      <button
        className="btn-secondary"
        disabled={busy || agreed}
        onClick={() => setLines([...lines, { productId: 0, variantId: null, quantity: 1, routeSettingId: null, costMethod: "None" }])}
      >
        Добавить позицию заказа
      </button>
      <details>
        <summary>Подобрать исполнение для заказа</summary>
        <label>
          Изделие / модификация
          <select
            className="input"
            disabled={busy || agreed}
            value={productId}
            onChange={(e) => setProductId(Number(e.target.value))}
          >
            <option value="0">— выберите —</option>
            {products.filter(p => p.kind === 1).map((p) => (
              <option key={p.id} value={p.id}>
                {p.name}
              </option>
            ))}
          </select>
        </label>
        {productId > 0 && spec ? (
          <>
            <label>
              Название исполнения (необязательно)
              <input
                className="input"
                value={variantName}
                onChange={(e) => setVariantName(e.target.value)}
              />
            </label>
            <VariantFields
              parameters={configParams}
              calculations={spec.effective?.calculations ?? {}}
              values={values}
              onChange={setValues}
            />
            <button
              className="btn-primary"
              disabled={busy || agreed}
              onClick={() =>
                void run(async () => {
                  const v = await apiPost<{ productId: number; configuredRevisionId: number | null }>(`/api/bom/products/${productId}/variants`, {
                    name: variantName.trim() || `${products.find(p => p.id === productId)?.name ?? "Изделие"} — исполнение для заказа`.slice(0, 256),
                    values: variantValues(configParams, values),
                  });
                  const parameters = await apiGet<SpecParam[]>(`/api/bom/products/${v.productId}/characteristics`);
                  await refresh();
                  setLines(current => [...current, { productId: v.productId, variantId: v.configuredRevisionId, quantity: 1, routeSettingId: null, costMethod: "None", parameters, unitName: classes.find(c => c.id === products.find(p => p.id === productId)?.classNodeId)?.measureUnitShortName ?? "" }]);
                  setVariantName("");
                  setValues({});
                  setNotice(
                    "Вариант проверен и добавлен к позициям формы заказа.",
                  );
                })
              }
            >
              Создать и добавить к заказу
            </button>
          </>
        ) : (
          productId > 0 && (
            <p className="hint">
              Выберите типовое изделие. Исполнение можно создать и без BOM.
            </p>
          )
        )}
      </details>
      <button
        className="btn-primary"
        disabled={busy || agreed || !number.trim() || !date || !lines.length || lines.some(l => !l.productId || !Number.isFinite(l.quantity) || l.quantity <= 0)}
        onClick={() =>
          void run(async () => {
            const body = {
              number,
              date,
              expectedUpdateToken: detail?.order.updateToken ?? null,
              lines, customer, contactPerson, contactDetails, dueDate: dueDate || null,
            };
            const r = detail
              ? await apiPut<{ order: Order }>(
                  `/api/bom/orders/${detail.order.id}`,
                  body,
                )
              : await apiPost<{ order: Order }>("/api/bom/orders", body);
            await refresh();
            await open(r.order.id);
            setNotice("Заказ сохранён. Расход рассчитывается по зафиксированным исполнениям.");
          })
        }
      >
        Сохранить заказ
      </button>
      {detail && !dirty && (
        <>
          <h3>Себестоимость заказа</h3>
          <p>{completeCost ? "Себестоимость заказа" : "Известный подытог; полный итог не определён"}: {costValue(subtotal)}</p>
          {savedLines?.some(l => l.totalCost == null) && <p className="hint">Не рассчитано: выберите способ и маршрут либо задайте известную закупочную цену. Неизвестные цены не заменяются нулём.</p>}
          <div className="bom-grid">
            <button className="btn-secondary" disabled={busy || agreed} onClick={() => void run(async () => { await apiPost(`/api/bom/orders/${detail.order.id}/calculate`, { expectedUpdateToken: detail.order.updateToken }); await refresh(); await open(detail.order.id); })}>Рассчитать себестоимость</button>
            <button className="btn-secondary" disabled={busy} onClick={() => void run(async () => { await apiPost(`/api/bom/orders/${detail.order.id}/${agreed ? "reopen" : "agree"}`, { expectedUpdateToken: detail.order.updateToken }); await refresh(); await open(detail.order.id); })}>{agreed ? "Вернуть в черновик" : "Согласовать заказ"}</button>
            <button className="btn-secondary" disabled={busy} onClick={() => window.print()}>Печатная форма / PDF</button>
          </div>
          <OrderPrint order={detail.order} lines={savedLines ?? []} />
          <h3>Сохранённый состав и расход</h3>
          {savedLines && savedLines.map((l, i) => (
              <div key={i}>
                {l.productName ?? products.find(p => p.id === l.productId)?.name} ×{" "}
                {l.quantity} {l.unitName} · {costValue(l.totalCost)}
                <PositionParameters parameters={l.parameters} />
                <button
                  className="btn-ghost"
                  disabled={busy || !l.variantId}
                  onClick={() =>
                    void run(async () => {
                      const generation = ++treeGeneration.current;
                      setTree([]);
                      const result = await apiGet<Tree[]>(
                        `/api/bom/variants/${l.variantId}/tree?quantity=${l.quantity}`,
                      );
                      if (generation === treeGeneration.current) setTree(result);
                    })
                  }
                >
                  Полный состав позиции {i + 1}
                </button>
              </div>
            ))}
          {tree.length > 0 && (
            <div className="table-scroll">
              <table className="data data-table">
                <thead>
                  <tr>
                    <th>Уровень</th>
                    <th>Изделие</th>
                    <th>Количество</th>
                    <th>Единица</th>
                  </tr>
                </thead>
                <tbody>
                  {tree.map((t) => (
                    <tr key={t.path}>
                      <td>{t.depth}</td>
                      <td style={{ paddingLeft: `${.8 + t.depth * 1.2}rem` }}>{t.depth > 0 ? "↳ " : ""}{t.name}</td>
                      <td>{t.required_quantity}</td>
                      <td>{t.unit}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
          <label>
            Класс материалов
            <select
              className="input"
              value={classId}
              onChange={(e) => setClassId(e.target.value)}
            >
              <option value="">Все конечные компоненты</option>
              {classes.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name} с подклассами
                </option>
              ))}
            </select>
          </label>
          {totalsError && <div className="error-banner" role="alert">{totalsError} <button disabled={calculating} onClick={() => setCalculationAttempt(x => x + 1)}>Повторить расчёт</button></div>}
          {calculating && <p role="status">Расчёт общего расхода…</p>}
          {savedLines?.some(l => !l.variantId) && <p className="hint">Расход показан только для строк с BOM. Для остальных строк состав отсутствует.</p>}
          <p className="hint">Расход рассчитывается автоматически по сохранённым позициям заказа. Выбор класса включает его подклассы.</p>
          {totals !== null && <TotalsTable rows={totals} />}
        </>
      )}
    </div>
  );
}
