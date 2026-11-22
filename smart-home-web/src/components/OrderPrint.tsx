import { createPortal } from "react-dom";
import { parameterValue } from "./BomEditors";
import type { SpecParam } from "./BomPanel";

export interface OrderHeader {
  id: number; number: string; date: string; updateToken: number;
  customer: string; contactPerson: string; contactDetails: string; dueDate: string | null;
  status: string;
}
export interface OrderPosition {
  productId: number; variantId: number | null; quantity: number;
  routeSettingId: number | null; costMethod: string;
  productName?: string; productShortName?: string; unitName?: string;
  materialCost?: number | null; laborCost?: number | null; totalCost?: number | null;
  minutes?: number | null; calculatedAt?: string | null; parameters?: SpecParam[];
}
export const costValue = (value: number | null | undefined) => value == null ? "Не рассчитано" : `${value.toLocaleString("ru-RU", { maximumFractionDigits: 2 })} ₽`;
export function PositionParameters({ parameters }: { parameters?: SpecParam[] }) {
  return <>{parameters?.filter(p => p.default != null).map(p => <div key={p.key}>{p.name}: {parameterValue(p, p.default)}</div>)}</>;
}
export function OrderPrint({ order, lines }: { order: OrderHeader; lines: OrderPosition[] }) {
  const complete = lines.every(l => l.totalCost != null);
  const subtotal = lines.reduce((sum, l) => sum + (l.totalCost ?? 0), 0);
  return createPortal(<section id="order-print">
    <h1>Заказ № {order.number} от {new Date(`${order.date}T00:00:00`).toLocaleDateString("ru-RU")}</h1>
    <p>{order.status === "Agreed" ? "Согласован" : "Черновик"}</p>
    <p>Заказчик: {order.customer || "—"}<br />Контактное лицо: {order.contactPerson || "—"}<br />Телефон / email: {order.contactDetails || "—"}<br />Срок изготовления: {order.dueDate ? new Date(`${order.dueDate}T00:00:00`).toLocaleDateString("ru-RU") : "—"}</p>
    <table className="data data-table"><thead><tr><th>№</th><th>Изделие / исполнение, параметры</th><th>Количество</th><th>Единица</th><th>Себестоимость</th></tr></thead><tbody>{lines.map((l, i) => <tr key={i}><td>{i + 1}</td><td>{l.productName}<br />{l.productShortName}<PositionParameters parameters={l.parameters} /></td><td>{l.quantity.toLocaleString("ru-RU")}</td><td>{l.unitName}</td><td>{costValue(l.totalCost)}</td></tr>)}</tbody></table>
    <p>{complete ? "Себестоимость заказа" : "Известный подытог (полный итог не определён)"}: {costValue(subtotal)}</p>
  </section>, document.body);
}
