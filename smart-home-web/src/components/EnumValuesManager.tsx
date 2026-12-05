import { ValidatedForm } from "./ValidatedForm";
import { useEffect, useState, type FormEvent } from "react";
import { ApiError, apiDelete, apiGet, apiPost, apiPut } from "../api/client";
import type { EnumClassDto, EnumValueDto } from "../types/api";

export function IconValue({ name }: { name: string | null }) {
  const icons: Record<string, string> = { lightbulb: "💡", thermostat: "🌡️", camera: "📷", plug: "🔌", lock: "🔒", home: "🏠" };
  return name ? <span title={name} aria-label={name}>{icons[name] ?? "◆"}</span> : null;
}

export function EnumValuesManager({ enumClass }: { enumClass: EnumClassDto }) {
  const [attempt, setAttempt] = useState(0);
  const [serverOrderError, setServerOrderError] = useState("");
  const [values, setValues] = useState<EnumValueDto[] | null>(null);
  const [value, setValue] = useState("");
  const [display, setDisplay] = useState("");
  const [order, setOrder] = useState(1);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const [error, setError] = useState("");
  const freeOrder = (items: EnumValueDto[]) => { let n = 1; while (items.some(v => v.sortOrder === n)) n++; return n; };
  const orderError = serverOrderError || (!Number.isInteger(order) ? "Введите целый номер порядка." : values?.some(v => v.sortOrder === order) ? "Этот номер порядка уже занят." : "");
  const path = `/api/enum-classes/${enumClass.id}/values`;
  useEffect(() => {
    let active = true;
    apiGet<EnumValueDto[]>(path).then(v => { if (active) { setValues(v); setOrder(freeOrder(v)); } }).catch(e => { if (active) setError(String(e.message)); });
    return () => { active = false; };
  }, [path, attempt]);
  async function run(action: () => Promise<unknown>, success = "") {
    setBusy(true); setError(""); setNotice("");
    try { await action(); const updated = await apiGet<EnumValueDto[]>(path); setValues(updated); setOrder(freeOrder(updated)); setNotice(success); }
    catch (e) { if (e instanceof ApiError && e.errors.sortOrder) setServerOrderError(e.errors.sortOrder.join(" ")); else setError(e instanceof Error ? e.message : "Ошибка сохранения"); }
    finally { setBusy(false); }
  }
  function add(e: FormEvent) {
    e.preventDefault();
    if (orderError || values === null) return;
    void run(async () => {
      await apiPost(path, { stringValue: enumClass.valueType === 1 ? value : null, numberValue: enumClass.valueType === 2 ? Number(value) : null, iconValue: enumClass.valueType === 3 ? value : null, displayName: display || value, sortOrder: order });
      setValue(""); setDisplay(""); setOrder(order + 1);
    }, "Значение перечисления добавлено.");
  }
  return <section className="card-nested">
    <h3>Значения: {enumClass.name}</h3>
    {error && <div className="error-banner" role="alert">{error} <button type="button" disabled={busy} onClick={() => { setError(""); setAttempt(x => x + 1); }}>Повторить загрузку</button></div>}
    {values === null ? <p>Загрузка…</p> : !values.length ? <p className="hint">Значений пока нет.</p> : values.map((v, i) => <div key={v.id} style={{ display: "flex", flexWrap: "wrap", alignItems: "center", gap: ".5rem", marginBottom: ".5rem" }}>
      <IconValue name={v.iconValue} /><span>{v.displayName ?? v.stringValue ?? v.numberValue ?? v.iconValue}</span>
      <span className="hint">Порядок: {v.sortOrder}</span>
      <button type="button" disabled={busy || i === 0} onClick={() => void run(() => apiPut(`${path}/${v.id}/sort-order`, { sortOrder: values[i - 1]!.sortOrder }))}>Выше</button>
      <button type="button" disabled={busy || i === values.length - 1} onClick={() => void run(() => apiPut(`${path}/${v.id}/sort-order`, { sortOrder: values[i + 1]!.sortOrder }))}>Ниже</button>
      <button type="button" className="btn-danger" disabled={busy} onClick={() => { if (confirm(`Удалить значение «${v.displayName ?? v.stringValue ?? v.numberValue ?? v.iconValue}» из перечисления «${enumClass.name}»?\nЭто действие нельзя отменить.`)) void run(() => apiDelete(`${path}/${v.id}`)); }}>Удалить</button>
    </div>)}
    <ValidatedForm onSubmit={add} onChange={() => { setError(""); setNotice(""); }} style={{ display: "grid", gap: ".5rem" }}>
      <label>Значение{enumClass.valueType === 3 && " (lightbulb, thermostat, camera, plug, lock, home)"}<input autoComplete="off" className="input" required maxLength={512} type={enumClass.valueType === 2 ? "number" : "text"} step="any" value={value} onChange={e => setValue(e.target.value)} /></label>
      <label>Подпись<input autoComplete="off" className="input" maxLength={512} value={display} onChange={e => setDisplay(e.target.value)} /></label>
      <label>Порядок<input autoComplete="off" data-validation="custom" aria-invalid={!!orderError} className="input" type="number" required value={order} onChange={e => { setServerOrderError(""); setOrder(Number(e.target.value)); }} />{orderError && <span className="field-error" role="alert">{orderError}</span>}</label>
      <button className="btn-primary" disabled={busy || values === null || !!orderError}>Добавить значение</button>
    </ValidatedForm>
    {notice && <p className="success-banner" role="status">{notice}</p>}
    <p className="hint">Используемые значения сохраняют смысл: для изменения добавьте новый вариант. Удаление используемого варианта запрещено.</p>
  </section>;
}
