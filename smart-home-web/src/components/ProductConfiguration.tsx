import { useUnsavedChanges } from "./UnsavedChanges";
import { useEffect, useState } from "react";
import { apiGet, apiPost } from "../api/client";
import { VariantFields, variantValues, type SpecParam } from "./BomPanel";

export function ProductConfiguration({ productId, onCreated }: { productId: number; onCreated: () => Promise<void> }) {
  const [parameters, setParameters] = useState<SpecParam[]>([]);
  const [values, setValues] = useState<Record<string, string | number>>({});
  const [name, setName] = useState("");
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const [busy, setBusy] = useState(false);
  useUnsavedChanges(!!name || Object.keys(values).length > 0);
  useEffect(() => { let active = true; void apiGet<SpecParam[]>(`/api/bom/products/${productId}/configuration`).then(p => { if (active) setParameters(p); }).catch(e => { if (active) setError(e.message); }); return () => { active = false; }; }, [productId]);
  return <details><summary>Создать исполнение в каталоге</summary>
    {error && <div className="error-banner" role="alert">{error}</div>}
    {notice && <p role="status">{notice}</p>}
    <p className="hint">Выбранные значения зафиксируются. Изменение параметров создаёт другое исполнение. BOM необязателен; при наличии используется текущая спецификация.</p>
    <fieldset disabled={busy}><label>Название исполнения<input className="input" maxLength={230} value={name} onChange={e => setName(e.target.value)} /></label>
    <VariantFields parameters={parameters} calculations={{}} values={values} onChange={setValues} />
    <button className="btn-primary" onClick={() => { setBusy(true); setError(""); setNotice(""); void apiPost(`/api/bom/products/${productId}/variants`, { name: name.trim() || null, values: variantValues(parameters, values) }).then(onCreated).then(() => { setValues({}); setName(""); setNotice("Исполнение сохранено в каталоге."); }).catch(e => setError(e.message)).finally(() => setBusy(false)); }}>Создать исполнение</button></fieldset>
  </details>;
}
