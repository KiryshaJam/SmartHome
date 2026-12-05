import { useEffect, useState } from "react";
import { apiGet, apiPut } from "../api/client";
import type { ProductDto } from "../types/api";
import type { Choice, RouteRow } from "../types/routes";
import { useUnsavedChanges } from "./UnsavedChanges";
export function ProductRoutePrice({
  product,
  onSaved,
  onOpenRoute,
}: {
  product: ProductDto;
  onSaved: () => Promise<void>;
  onOpenRoute: () => void;
}) {
  const [price, setPrice] = useState(product.purchasePrice?.toString() ?? ""),
    [unit, setUnit] = useState("единицу"),
    [hasRoute, setHasRoute] = useState(false),
    [err, setErr] = useState(""),
    [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  useEffect(() => { setPrice(product.purchasePrice?.toString() ?? ""); }, [product.purchasePrice]);
  useUnsavedChanges(price !== (product.purchasePrice?.toString() ?? ""));
  useEffect(() => {
    let active = true;
    void Promise.all([
      apiGet<(Choice & { shortName: string })[]>("/api/measure-units"),
      apiGet<RouteRow[]>(`/api/routes?productId=${product.id}`),
    ])
      .then(([u, r]) => {
        if (active) {
          setUnit(
            u.find((x) => x.id === product.unitId)?.shortName ?? "единицу",
          );
          setHasRoute(r.length > 0);
        }
      })
      .catch((e) => {
        if (active) setErr(String(e));
      });
    return () => {
      active = false;
    };
  }, [product.id, product.unitId]);
  return (
    <section className="card">
      <label>
        Закупочная цена, ₽ за {unit}
        <input autoComplete="off"
          className="input"
          type="number"
          min="0"
          step="any"
          value={price}
          onChange={(e) => { setPrice(e.target.value); setErr(""); setNotice(""); }}
          placeholder="Не задана"
        />
      {price !== "" && Number(price) < 0 && <span className="field-error" role="alert">Цена должна быть не меньше нуля.</span>}
      </label>
      <p className="hint">
        Пустое поле — цена не задана. Нулевая цена учитывается как 0 ₽.
      </p>
      <div className="route-actions">
        <button
          className="btn-secondary"
          disabled={busy || (price !== "" && (!Number.isFinite(Number(price)) || Number(price) < 0))}
          onClick={() => {
            setBusy(true);
            setErr(""); setNotice("");
            void apiPut(`/api/products/${product.id}/price`, {
              purchasePrice: price === "" ? null : Number(price),
            })
              .then(async () => { await onSaved(); setNotice(price === "" ? "Цена очищена: закупочная цена не задана." : "Закупочная цена сохранена."); })
              .catch((e) => setErr(String(e)))
              .finally(() => setBusy(false));
          }}
        >
          Сохранить цену
        </button>
        <button className="btn-ghost" onClick={onOpenRoute}>
          {hasRoute ? "Открыть маршрут" : "Создать маршрут"}
        </button>
      </div>
      {notice && <p className="success-banner" role="status">{notice}</p>}
      {err && <div className="error-banner">{err}</div>}
    </section>
  );
}
