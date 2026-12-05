import { useUnsavedChanges } from "./UnsavedChanges";
import { useEffect, useState } from "react";
import { apiGet, apiPost } from "../api/client";
import { VariantFields, variantValues, configurationErrors, type SpecParam } from "./BomPanel";

export function ProductConfiguration({ productId, onCreated }: { productId: number; onCreated: () => Promise<void> }) {
  const [attempt, setAttempt] = useState(0);
  const [parameters, setParameters] = useState<SpecParam[]>([]);
  const [values, setValues] = useState<Record<string, string | number>>({});
  const [name, setName] = useState("");
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [busy, setBusy] = useState(false);
  const [submitted, setSubmitted] = useState(false);
  const [formVersion, setFormVersion] = useState(0);
  const [loadError, setLoadError] = useState(false);
  const [loading, setLoading] = useState(true);
  useUnsavedChanges(!!name || Object.keys(values).length > 0);
  useEffect(() => { let active = true; setLoading(true); void apiGet<SpecParam[]>(`/api/bom/products/${productId}/configuration`).then(p => { if (active) setParameters(p); }).catch(e => { if (active) { setError(e.message); setLoadError(true); } }).finally(() => { if (active) setLoading(false); }); return () => { active = false; }; }, [productId, attempt]);
  async function create() {
    setSubmitted(true); setError(""); setNotice("");
    if (Object.keys(configurationErrors(parameters, values)).length) return;
    try {
      // Validation may throw before a request is sent. Keep it inside try/finally.
      const supplied = variantValues(parameters, values);
      setBusy(true);
      await apiPost(`/api/bom/products/${productId}/variants`, { name: name.trim() || null, values: supplied });
      setValues({}); setName(""); setSubmitted(false); setFormVersion(v => v + 1);
      setNotice("Исполнение сохранено в каталоге.");
      await onCreated();
    } catch (e) { setError(e instanceof Error ? e.message : "Не удалось сохранить исполнение."); }
    finally { setBusy(false); }
  }
  return <details className="catalog-configuration"><summary>Создать исполнение в каталоге</summary>
    <p className="hint">Выбранные значения зафиксируются. Изменение параметров создаёт другое исполнение. BOM необязателен; при наличии используется текущая спецификация.</p>
    <fieldset className="configuration-form" disabled={busy || loading}><label>Название исполнения<input autoComplete="off" className="input" maxLength={230} value={name} onChange={e => { setName(e.target.value); setError(""); setNotice(""); }} /></label>
    <VariantFields key={formVersion} parameters={parameters} calculations={{}} values={values} showErrors={submitted} onChange={next => { setValues(next); setError(""); setNotice(""); }} />
    <button type="button" className="btn-primary" onClick={() => void create()}>{busy ? "Сохранение…" : loading ? "Загрузка параметров…" : "Создать исполнение"}</button></fieldset>
    <div className="action-feedback" aria-live="polite">
      {error && <div className="error-banner" role="alert">{error} {loadError && <button type="button" disabled={busy} onClick={() => { setError(""); setLoadError(false); setAttempt(x => x + 1); }}>Повторить загрузку</button>}</div>}
      {notice && <p className="success-banner" role="status">{notice}</p>}
    </div>
  </details>;
}
