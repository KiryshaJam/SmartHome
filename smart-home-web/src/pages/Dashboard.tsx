import { useEffect, useState } from "react";
import { apiGet } from "../api/client";
import type { ClassNodeDto, ProductDto } from "../types/api";
import type { AppView } from "../components/AppShell";

export function Dashboard({ onNavigate }: { onNavigate: (v: AppView) => void }) {
  const [attempt, setAttempt] = useState(0);
  const [products, setProducts] = useState<ProductDto[] | null>(null);
  const [classes, setClasses] = useState<ClassNodeDto[] | null>(null);
  const [orders, setOrders] = useState<number | null>(null);
  const [routes, setRoutes] = useState<number | null>(null);
  const [err, setErr] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      try {
        const [p, c, o, r] = await Promise.all([
          apiGet<ProductDto[]>("/api/products"),
          apiGet<ClassNodeDto[]>("/api/classnodes"),
          apiGet<{ id: number }[]>("/api/bom/orders"),
          apiGet<{ id: number }[]>("/api/routes"),
        ]);
        if (!cancelled) {
          setProducts(p);
          setClasses(c);
          setOrders(o.length);
          setRoutes(r.length);
        }
      } catch (e) {
        if (!cancelled) setErr(e instanceof Error ? e.message : "Ошибка загрузки");
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [attempt]);

  return (
    <div style={{ display: "flex", flexDirection: "column", gap: "1.25rem" }}>
      <header>
        <h1 className="page-title">Обзор</h1>
      </header>
      {err && <div className="error-banner" role="alert">{err} <button type="button" onClick={() => { setErr(null); setAttempt(x => x + 1); }}>Повторить запрос</button></div>}
      <div
        style={{
          display: "grid",
          gridTemplateColumns: "repeat(auto-fill, minmax(220px, 1fr))",
          gap: "1rem",
        }}
      >
        <div className="card">
          <div className="hint">Устройств в каталоге</div>
          <div className="stat-value">
            {products ? products.length : "—"}
          </div>
        </div>
        <div className="card">
          <div className="hint">Классов в иерархии</div>
          <div className="stat-value">
            {classes ? classes.length : "—"}
          </div>
        </div>
        <div className="card">
          <div className="hint">Заказов</div>
          <div className="stat-value">{orders ?? "—"}</div>
        </div>
        <div className="card">
          <div className="hint">Маршрутов</div>
          <div className="stat-value">{routes ?? "—"}</div>
        </div>
      </div>
      <div className="card">
        <div style={{ fontWeight: 600, marginBottom: "0.75rem" }}>Быстрые переходы</div>
        <div style={{ display: "flex", flexWrap: "wrap", gap: "0.5rem" }}>
          <button type="button" className="btn-ghost" onClick={() => onNavigate("classifier")}>
            Классификатор
          </button>
          <button type="button" className="btn-secondary" onClick={() => onNavigate("schema")}>
            Справочники параметров
          </button>
          <button type="button" className="btn-warm" onClick={() => onNavigate("devices")}>
            Каталог устройств
          </button>
          <button type="button" className="btn-secondary" onClick={() => onNavigate("orders")}>
            Заказы
          </button>
          <button type="button" className="btn-secondary" onClick={() => onNavigate("routes")}>
            Маршруты
          </button>
          <button type="button" className="btn-ghost" onClick={() => onNavigate("search")}>
            Поиск с фильтром
          </button>
        </div>
      </div>
    </div>
  );
}
